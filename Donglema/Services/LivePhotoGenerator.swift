import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import Photos
import UIKit

enum LivePhotoGeneratorError: LocalizedError {
    case writerSetupFailed(String)
    case exportFailed(String)
    case frameExtractionFailed

    var errorDescription: String? {
        switch self {
        case .writerSetupFailed(let msg):
            return "视频编码器初始化失败：\(msg)"
        case .exportFailed(let msg):
            return "生成实况视频失败：\(msg)"
        case .frameExtractionFailed:
            return "无法从原视频提取画面帧。"
        }
    }
}

enum LivePhotoGenerator {
    /// Lock Screen pipeline:
    /// 1. Samples exactly 60 frames along `trim` using Gentle (linear) or Crisp (ease-out) pacing.
    /// 2. Renders 1080x1920 Aspect-Fill frames with user pan offset into All-I HEVC @ 60fps (1.0000s, silent).
    /// 3. Uses the final frame (index 59) as the still cover image with Apple MakerNote UUID.
    /// 4. Remuxes `.mov` via `QuickTimeLivePhotoMuxer.injectLockScreenMetadata` with Track 2 & Track 3.
    static func generateLockScreen(
        from media: LoadedMediaItem,
        trim: ClipTrimSelection,
        rhythm: RhythmMode
    ) async throws -> GeneratedLivePhotoOutput {
        let workDir = try MediaLoader.ensureWorkDirectory()
        let jobID = UUID().uuidString
        let rawMovURL = workDir.appendingPathComponent("raw_lock_\(jobID).mov")
        let finalMovURL = workDir.appendingPathComponent("lock_\(jobID).mov")
        let coverBaseURL = workDir.appendingPathComponent("lock_\(jobID).heic")
        let assetUUID = UUID().uuidString

        let asset = AVURLAsset(url: media.videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 1920, height: 1920)

        let outW = AppConfig.lockScreenOutputWidth
        let outH = AppConfig.lockScreenOutputHeight
        let frameCount = AppConfig.lockScreenOutputFrameCount

        let writer = try AVAssetWriter(outputURL: rawMovURL, fileType: .mov)
        writer.movieTimeScale = 600
        writer.shouldOptimizeForNetworkUse = false

        let compressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: 22_000_000,
            AVVideoMaxKeyFrameIntervalKey: 1,
            AVVideoAllowFrameReorderingKey: false
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: compressionProps
        ]

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: outW,
            kCVPixelBufferHeightKey as String: outH,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: pixelAttrs
        )

        guard writer.canAdd(writerInput) else {
            throw LivePhotoGeneratorError.writerSetupFailed("无法添加 HEVC 视频输入轨")
        }
        writer.add(writerInput)

        guard writer.startWriting() else {
            throw LivePhotoGeneratorError.writerSetupFailed(writer.error?.localizedDescription ?? "未知错误")
        }
        writer.startSession(atSourceTime: .zero)

        let startSec = max(0, trim.startTime)
        let clipSpan = max(AppConfig.minimumClipDuration, trim.endTime - startSec)
        var lastGoodImage: CGImage?
        var coverCGImage: CGImage?

        for i in 0..<frameCount {
            try Task.checkCancellation()

            let paced = rhythm.normalizedProgress(at: i, totalSteps: frameCount)
            let sampleSec = min(media.duration - 0.005, max(0, startSec + paced * clipSpan))
            let sampleTime = CMTime(seconds: sampleSec, preferredTimescale: 600)

            let cgFrame: CGImage
            if let extracted = try? await generator.image(at: sampleTime).image {
                cgFrame = extracted
                lastGoodImage = extracted
            } else if let fallback = lastGoodImage {
                cgFrame = fallback
            } else {
                throw LivePhotoGeneratorError.frameExtractionFailed
            }

            if i == frameCount - 1 {
                coverCGImage = renderAspectFillCGImage(
                    cgFrame,
                    targetSize: CGSize(width: outW, height: outH),
                    normalizedPan: trim.normalizedPan
                )
            }

            guard let pool = adaptor.pixelBufferPool else {
                throw LivePhotoGeneratorError.writerSetupFailed("PixelBufferPool 未就绪")
            }
            var bufferOut: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &bufferOut)
            guard let pixelBuffer = bufferOut else {
                throw LivePhotoGeneratorError.writerSetupFailed("无法分配帧缓冲区")
            }

            drawAspectFill(
                cgFrame,
                into: pixelBuffer,
                width: outW,
                height: outH,
                normalizedPan: trim.normalizedPan
            )

            while !writerInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }

            let pts = CMTime(value: Int64(i) * 10, timescale: 600)
            if !adaptor.append(pixelBuffer, withPresentationTime: pts) {
                throw LivePhotoGeneratorError.exportFailed(writer.error?.localizedDescription ?? "帧写入中断")
            }
        }

        writerInput.markAsFinished()
        await finishWriting(writer)
        try? FileManager.default.removeItem(atPath: finalMovURL.path)

        try QuickTimeLivePhotoMuxer.injectLockScreenMetadata(
            rawMovURL: rawMovURL,
            outputMovURL: finalMovURL,
            assetUUID: assetUUID
        )
        try? FileManager.default.removeItem(at: rawMovURL)

        guard let finalCover = coverCGImage else {
            throw LivePhotoGeneratorError.frameExtractionFailed
        }
        let imageURL = try StillImageMakerNoteWriter.writeCoverImage(
            finalCover,
            to: coverBaseURL,
            assetUUID: assetUUID
        )

        let previewImage = UIImage(cgImage: finalCover)
        let livePhoto = await requestPreviewLivePhoto(
            imageURL: imageURL,
            movURL: finalMovURL,
            placeholder: previewImage,
            targetSize: CGSize(width: outW, height: outH)
        )

        return GeneratedLivePhotoOutput(
            imageURL: imageURL,
            movURL: finalMovURL,
            assetUUID: assetUUID,
            livePhoto: livePhoto,
            previewImage: previewImage,
            trimSelection: trim,
            rhythm: rhythm
        )
    }

    /// Share Mode pipeline:
    /// Preserves original playback speed (1.0x), preserves audio track if present,
    /// crops & pans to selected `ShareAspectRatio`, and attaches `still-image-time` + UUID metadata.
    static func generateShareLivePhoto(
        from media: LoadedMediaItem,
        trim: ClipTrimSelection,
        aspectRatio: ShareAspectRatio
    ) async throws -> GeneratedLivePhotoOutput {
        let workDir = try MediaLoader.ensureWorkDirectory()
        let jobID = UUID().uuidString
        let rawMovURL = workDir.appendingPathComponent("raw_share_\(jobID).mov")
        let finalMovURL = workDir.appendingPathComponent("share_\(jobID).mov")
        let coverBaseURL = workDir.appendingPathComponent("share_\(jobID).heic")
        let assetUUID = UUID().uuidString

        let asset = AVURLAsset(url: media.videoURL)
        let startTime = CMTime(seconds: max(0, trim.startTime), preferredTimescale: 600)
        let clipDurationSeconds = max(AppConfig.minimumClipDuration, min(AppConfig.maximumClipDuration, trim.duration))
        let durationTime = CMTime(seconds: clipDurationSeconds, preferredTimescale: 600)
        let timeRange = CMTimeRange(start: startTime, duration: durationTime)

        let composition = AVMutableComposition()
        guard let srcVideoTrack = try await asset.loadTracks(withMediaType: .video).first,
              let dstVideoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw LivePhotoGeneratorError.frameExtractionFailed
        }
        try dstVideoTrack.insertTimeRange(timeRange, of: srcVideoTrack, at: .zero)

        if let srcAudioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
           let dstAudioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? dstAudioTrack.insertTimeRange(timeRange, of: srcAudioTrack, at: .zero)
        }

        let naturalSize = try await srcVideoTrack.load(.naturalSize)
        let preferredTransform = try await srcVideoTrack.load(.preferredTransform)
        let orientedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let displaySize = CGSize(width: abs(orientedRect.width), height: abs(orientedRect.height))
        let renderSize = aspectRatio.outputSize(for: displaySize)

        let scaleX = renderSize.width / max(1, displaySize.width)
        let scaleY = renderSize.height / max(1, displaySize.height)
        let fillScale = max(scaleX, scaleY)
        let scaledW = displaySize.width * fillScale
        let scaledH = displaySize.height * fillScale

        let maxShiftX = max(0, (scaledW - renderSize.width) * 0.5)
        let maxShiftY = max(0, (scaledH - renderSize.height) * 0.5)
        let originX = (renderSize.width - scaledW) * 0.5 + trim.normalizedPan.width * maxShiftX
        let originY = (renderSize.height - scaledH) * 0.5 + trim.normalizedPan.height * maxShiftY

        let normalizeOrigin = CGAffineTransform(translationX: -orientedRect.origin.x, y: -orientedRect.origin.y)
        let finalTransform = preferredTransform
            .concatenating(normalizeOrigin)
            .concatenating(CGAffineTransform(scaleX: fillScale, y: fillScale))
            .concatenating(CGAffineTransform(translationX: originX, y: originY))

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: dstVideoTrack)
        layerInstruction.setTransform(finalTransform, at: .zero)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: durationTime)
        instruction.layerInstructions = [layerInstruction]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        videoComposition.instructions = [instruction]

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHEVCHighestQuality)
                ?? AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw LivePhotoGeneratorError.writerSetupFailed("无法创建导出会话")
        }
        exporter.outputURL = rawMovURL
        exporter.outputFileType = .mov
        exporter.videoComposition = videoComposition
        exporter.shouldOptimizeForNetworkUse = false

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            exporter.exportAsynchronously {
                continuation.resume()
            }
        }
        if let err = exporter.error {
            throw LivePhotoGeneratorError.exportFailed(err.localizedDescription)
        }
        guard exporter.status == .completed else {
            throw LivePhotoGeneratorError.exportFailed("导出未完成")
        }

        let exportedAsset = AVURLAsset(url: rawMovURL)
        let imgGen = AVAssetImageGenerator(asset: exportedAsset)
        imgGen.appliesPreferredTrackTransform = true
        imgGen.requestedTimeToleranceBefore = .zero
        imgGen.requestedTimeToleranceAfter = .zero

        let stillSeconds = clipDurationSeconds * 0.5
        let coverCG = try await imgGen.image(at: CMTime(seconds: stillSeconds, preferredTimescale: 600)).image

        try QuickTimeLivePhotoMuxer.injectShareModeMetadata(
            rawMovURL: rawMovURL,
            outputMovURL: finalMovURL,
            assetUUID: assetUUID,
            stillTimeSeconds: stillSeconds,
            totalDurationSeconds: clipDurationSeconds
        )
        try? FileManager.default.removeItem(at: rawMovURL)

        let imageURL = try StillImageMakerNoteWriter.writeCoverImage(
            coverCG,
            to: coverBaseURL,
            assetUUID: assetUUID
        )
        let previewImage = UIImage(cgImage: coverCG)
        let livePhoto = await requestPreviewLivePhoto(
            imageURL: imageURL,
            movURL: finalMovURL,
            placeholder: previewImage,
            targetSize: renderSize
        )

        return GeneratedLivePhotoOutput(
            imageURL: imageURL,
            movURL: finalMovURL,
            assetUUID: assetUUID,
            livePhoto: livePhoto,
            previewImage: previewImage,
            trimSelection: trim,
            rhythm: nil
        )
    }

    // MARK: - Helpers

    private static func finishWriting(_ writer: AVAssetWriter) async {
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }
    }

    private static func requestPreviewLivePhoto(
        imageURL: URL,
        movURL: URL,
        placeholder: UIImage,
        targetSize: CGSize
    ) async -> PHLivePhoto? {
        await withCheckedContinuation { continuation in
            var resumed = false
            PHLivePhoto.request(
                withResourceFileURLs: [movURL, imageURL],
                placeholderImage: placeholder,
                targetSize: targetSize,
                contentMode: .aspectFill
            ) { livePhoto, info in
                let isDegraded = (info[PHLivePhotoInfoIsDegradedKey] as? Bool) ?? false
                if !isDegraded && !resumed {
                    resumed = true
                    continuation.resume(returning: livePhoto)
                }
            }
        }
    }

    private static func drawAspectFill(
        _ cgImage: CGImage,
        into pixelBuffer: CVPixelBuffer,
        width: Int,
        height: Int,
        normalizedPan: CGSize
    ) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return }

        ctx.interpolationQuality = .high
        let targetRect = aspectFillRect(
            sourceSize: CGSize(width: cgImage.width, height: cgImage.height),
            canvasSize: CGSize(width: width, height: height),
            normalizedPan: normalizedPan
        )
        ctx.draw(cgImage, in: targetRect)
    }

    private static func renderAspectFillCGImage(
        _ cgImage: CGImage,
        targetSize: CGSize,
        normalizedPan: CGSize
    ) -> CGImage? {
        let w = Int(targetSize.width)
        let h = Int(targetSize.height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        ctx.interpolationQuality = .high
        let drawRect = aspectFillRect(
            sourceSize: CGSize(width: cgImage.width, height: cgImage.height),
            canvasSize: targetSize,
            normalizedPan: normalizedPan
        )
        ctx.draw(cgImage, in: drawRect)
        return ctx.makeImage()
    }

    private static func aspectFillRect(
        sourceSize: CGSize,
        canvasSize: CGSize,
        normalizedPan: CGSize
    ) -> CGRect {
        let srcW = max(1, sourceSize.width)
        let srcH = max(1, sourceSize.height)
        let scale = max(canvasSize.width / srcW, canvasSize.height / srcH)
        let drawW = srcW * scale
        let drawH = srcH * scale
        let maxShiftX = max(0, (drawW - canvasSize.width) * 0.5)
        let maxShiftY = max(0, (drawH - canvasSize.height) * 0.5)
        let x = (canvasSize.width - drawW) * 0.5 + normalizedPan.width * maxShiftX
        // Core Graphics Y-axis goes bottom-to-top, so invert pan Y
        let y = (canvasSize.height - drawH) * 0.5 - normalizedPan.height * maxShiftY
        return CGRect(x: x, y: y, width: drawW, height: drawH)
    }
}
