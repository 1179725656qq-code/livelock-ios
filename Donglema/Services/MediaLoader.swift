import AVFoundation
import Foundation
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum MediaLoaderError: LocalizedError {
    case unsupportedSelection
    case missingPairedVideo
    case invalidDuration
    case loadFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedSelection:
            return "无法读取所选内容，请选择视频或实况照片。"
        case .missingPairedVideo:
            return "该实况照片缺少动态视频轨道，请更换其他项目。"
        case .invalidDuration:
            return "视频时长过短，无法生成动态壁纸。"
        case .loadFailed(let msg):
            return "读取失败：\(msg)"
        }
    }
}

enum MediaLoader {
    static var workDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("donglema_work", isDirectory: true)
    }

    static func ensureWorkDirectory() throws -> URL {
        let dir = workDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func cleanupTemporaryFiles() {
        let dir = workDirectory
        if FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    static func loadFromPickerResult(_ result: PHPickerResult) async throws -> LoadedMediaItem {
        let provider = result.itemProvider
        let workDir = try ensureWorkDirectory()

        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            let copiedURL = try await copyMovieRepresentation(from: provider, into: workDir)
            return try await inspectVideo(at: copiedURL, isFromLivePhoto: false)
        }

        if provider.canLoadObject(ofClass: PHLivePhoto.self) {
            let livePhoto = try await loadLivePhotoObject(from: provider)
            let resources = PHAssetResource.assetResources(for: livePhoto)
            guard let videoResource = resources.first(where: { $0.type == .fullSizePairedVideo })
                    ?? resources.first(where: { $0.type == .pairedVideo }) else {
                throw MediaLoaderError.missingPairedVideo
            }
            let destURL = workDir.appendingPathComponent("source_\(UUID().uuidString).mov")
            try await writeAssetResource(videoResource, to: destURL)
            return try await inspectVideo(at: destURL, isFromLivePhoto: true)
        }

        throw MediaLoaderError.unsupportedSelection
    }

    static func inspectVideo(at url: URL, isFromLivePhoto: Bool) async throws -> LoadedMediaItem {
        let asset = AVURLAsset(url: url)
        let cmDuration = try await asset.load(.duration)
        let duration = CMTimeGetSeconds(cmDuration)
        guard duration.isFinite, duration >= 0.3 else {
            throw MediaLoaderError.invalidDuration
        }

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = videoTracks.first else {
            throw MediaLoaderError.loadFailed("未检测到视频轨道")
        }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let transformed = natural.applying(transform)
        let displaySize = CGSize(width: abs(transformed.width), height: abs(transformed.height))

        return LoadedMediaItem(
            videoURL: url,
            duration: duration,
            naturalSize: displaySize,
            isFromLivePhoto: isFromLivePhoto
        )
    }

    static func generateThumbnails(for url: URL, count: Int, maxHeight: CGFloat = 120) async -> [UIImage] {
        guard count > 0 else { return [] }
        let asset = AVURLAsset(url: url)
        guard let durationCM = try? await asset.load(.duration) else { return [] }
        let duration = CMTimeGetSeconds(durationCM)
        guard duration.isFinite, duration > 0 else { return [] }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxHeight * 2, height: maxHeight * 2)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)

        var images: [UIImage] = []
        images.reserveCapacity(count)

        for index in 0..<count {
            let ratio = count == 1 ? 0.0 : Double(index) / Double(count - 1)
            let seconds = min(max(0, ratio * max(0.01, duration - 0.02)), duration)
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            if let cgImage = try? await generator.image(at: time).image {
                images.append(UIImage(cgImage: cgImage))
            } else if let last = images.last {
                images.append(last)
            }
        }
        return images
    }

    private static func copyMovieRepresentation(from provider: NSItemProvider, into dir: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { tempURL, error in
                if let error {
                    continuation.resume(throwing: MediaLoaderError.loadFailed(error.localizedDescription))
                    return
                }
                guard let tempURL else {
                    continuation.resume(throwing: MediaLoaderError.unsupportedSelection)
                    return
                }
                let ext = tempURL.pathExtension.isEmpty ? "mov" : tempURL.pathExtension
                let destURL = dir.appendingPathComponent("source_\(UUID().uuidString).\(ext)")
                do {
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.copyItem(at: tempURL, to: destURL)
                    continuation.resume(returning: destURL)
                } catch {
                    continuation.resume(throwing: MediaLoaderError.loadFailed(error.localizedDescription))
                }
            }
        }
    }

    private static func loadLivePhotoObject(from provider: NSItemProvider) async throws -> PHLivePhoto {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadObject(ofClass: PHLivePhoto.self) { object, error in
                if let error {
                    continuation.resume(throwing: MediaLoaderError.loadFailed(error.localizedDescription))
                    return
                }
                guard let livePhoto = object as? PHLivePhoto else {
                    continuation.resume(throwing: MediaLoaderError.unsupportedSelection)
                    return
                }
                continuation.resume(returning: livePhoto)
            }
        }
    }

    private static func writeAssetResource(_ resource: PHAssetResource, to url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                if let error {
                    continuation.resume(throwing: MediaLoaderError.loadFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}

struct SystemMediaPicker: UIViewControllerRepresentable {
    let onPicked: (Result<PHPickerResult, Error>) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 1
        config.filter = .any(of: [.videos, .livePhotos])
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked, onCancel: onCancel)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onPicked: (Result<PHPickerResult, Error>) -> Void
        private let onCancel: () -> Void

        init(onPicked: @escaping (Result<PHPickerResult, Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onPicked = onPicked
            self.onCancel = onCancel
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let first = results.first else {
                onCancel()
                return
            }
            onPicked(.success(first))
        }
    }
}
