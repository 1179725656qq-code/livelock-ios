import Foundation

enum QuickTimeMuxerError: LocalizedError {
    case invalidContainer(String)
    case missingRequiredBox(String)
    case chunkOffsetOverflow

    var errorDescription: String? {
        switch self {
        case .invalidContainer(let detail):
            return "视频容器格式无效：\(detail)"
        case .missingRequiredBox(let name):
            return "视频缺少必要容器块：\(name)"
        case .chunkOffsetOverflow:
            return "视频体积过大，超出 32 位偏移范围。"
        }
    }
}

/// Pure-Swift ISO-BMFF / QuickTime container muxer using only Foundation Data.
/// Rebuilds `ftyp + wide + mdat + moov`, relocates existing track `stco`/`co64` offsets,
/// injects Track 2 (`live-photo-info`, 60 x 144B), Track 3 (`still-image-time` + 3x3 identity matrix),
/// and `moov/meta` (`com.apple.quicktime.content.identifier`).
enum QuickTimeLivePhotoMuxer {
    private struct BoxSpan {
        let type: String
        let start: Int
        let headerSize: Int
        let totalSize: Int

        var payloadStart: Int { start + headerSize }
        var end: Int { start + totalSize }
        var payloadSize: Int { totalSize - headerSize }
    }

    private static let canonicalFtyp: [UInt8] = [
        0x00, 0x00, 0x00, 0x14, // size = 20
        0x66, 0x74, 0x79, 0x70, // 'ftyp'
        0x71, 0x74, 0x20, 0x20, // 'qt  '
        0x00, 0x00, 0x00, 0x00, // minor version 0
        0x71, 0x74, 0x20, 0x20  // compatible 'qt  '
    ]

    private static let canonicalWide: [UInt8] = [
        0x00, 0x00, 0x00, 0x08,
        0x77, 0x69, 0x64, 0x65  // 'wide'
    ]

    static func injectLockScreenMetadata(
        rawMovURL: URL,
        outputMovURL: URL,
        assetUUID: String
    ) throws {
        let inputData = try Data(contentsOf: rawMovURL)
        let outputData = try muxLockScreenData(inputData, assetUUID: assetUUID)
        if FileManager.default.fileExists(atPath: outputMovURL.path) {
            try? FileManager.default.removeItem(at: outputMovURL)
        }
        try outputData.write(to: outputMovURL, options: .atomic)
    }

    static func injectShareModeMetadata(
        rawMovURL: URL,
        outputMovURL: URL,
        assetUUID: String,
        stillTimeSeconds: Double,
        totalDurationSeconds: Double
    ) throws {
        let inputData = try Data(contentsOf: rawMovURL)
        let outputData = try muxShareData(
            inputData,
            assetUUID: assetUUID,
            stillTimeSeconds: stillTimeSeconds,
            totalDurationSeconds: totalDurationSeconds
        )
        if FileManager.default.fileExists(atPath: outputMovURL.path) {
            try? FileManager.default.removeItem(at: outputMovURL)
        }
        try outputData.write(to: outputMovURL, options: .atomic)
    }

    static func muxLockScreenData(_ inputData: Data, assetUUID: String) throws -> Data {
        let topBoxes = try parseBoxes(in: inputData, range: 0..<inputData.count)
        guard let mdat = topBoxes.first(where: { $0.type == "mdat" }) else {
            throw QuickTimeMuxerError.missingRequiredBox("mdat")
        }
        guard let moov = topBoxes.first(where: { $0.type == "moov" }) else {
            throw QuickTimeMuxerError.missingRequiredBox("moov")
        }

        let moovChildren = try parseBoxes(in: inputData, range: moov.payloadStart..<moov.end)
        let existingTraks = moovChildren.filter { $0.type == "trak" }
        guard let rawVideoTrak = existingTraks.first(where: { isVideoTrack(in: inputData, trak: $0) }) ?? existingTraks.first else {
            throw QuickTimeMuxerError.missingRequiredBox("trak(vide)")
        }

        let videoPayload = inputData.subdata(in: mdat.payloadStart..<mdat.end)
        let track2SamplesCount = AppConfig.lockScreenOutputFrameCount
        let track2Chunk0Size = 30 * LivePhotoBinaryTemplates.track2Sample.count
        let track2TotalSize = track2SamplesCount * LivePhotoBinaryTemplates.track2Sample.count
        let track3SampleSize = LivePhotoBinaryTemplates.track3Sample.count

        let newPayloadSize = videoPayload.count + track2TotalSize + track3SampleSize
        let needs64BitMdat = UInt64(8 + newPayloadSize) > UInt64(UInt32.max)
        let mdatHeaderLen = needs64BitMdat ? 16 : 8
        let newMdatPayloadStart = canonicalFtyp.count + canonicalWide.count + mdatHeaderLen
        let offsetDelta = Int64(newMdatPayloadStart) - Int64(mdat.payloadStart)

        let relocatedVideoTrak = try relocateAndNormalizeTrak(
            inputData.subdata(in: rawVideoTrak.start..<rawVideoTrak.end),
            offsetDelta: offsetDelta,
            newTrackID: 1
        )

        let track2Chunk0Offset = newMdatPayloadStart + videoPayload.count
        let track2Chunk1Offset = track2Chunk0Offset + track2Chunk0Size
        let track3SampleOffset = track2Chunk0Offset + track2TotalSize

        guard track3SampleOffset <= Int(UInt32.max) else {
            throw QuickTimeMuxerError.chunkOffsetOverflow
        }

        let mvhdBox = buildMvhd(timescale: 600, duration: 630, nextTrackID: 4)
        let trak2Box = buildTrack2LivePhotoInfo(
            chunk0Offset: UInt32(track2Chunk0Offset),
            chunk1Offset: UInt32(track2Chunk1Offset)
        )
        let trak3Box = buildTrack3StillImageTime(
            sampleOffset: UInt32(track3SampleOffset),
            emptyEditDuration: 300
        )
        let metaBox = buildMoovMeta(contentIdentifier: assetUUID)

        var moovPayload = Data()
        moovPayload.append(mvhdBox)
        moovPayload.append(relocatedVideoTrak)
        moovPayload.append(trak2Box)
        moovPayload.append(trak3Box)
        moovPayload.append(metaBox)
        let moovBox = wrapBox(type: "moov", payload: moovPayload)

        var out = Data(capacity: newMdatPayloadStart + newPayloadSize + moovBox.count)
        out.append(contentsOf: canonicalFtyp)
        out.append(contentsOf: canonicalWide)
        appendMdatHeader(to: &out, payloadLength: newPayloadSize, force64Bit: needs64BitMdat)
        out.append(videoPayload)
        for _ in 0..<track2SamplesCount {
            out.append(contentsOf: LivePhotoBinaryTemplates.track2Sample)
        }
        out.append(contentsOf: LivePhotoBinaryTemplates.track3Sample)
        out.append(moovBox)
        return out
    }

    static func muxShareData(
        _ inputData: Data,
        assetUUID: String,
        stillTimeSeconds: Double,
        totalDurationSeconds: Double
    ) throws -> Data {
        let topBoxes = try parseBoxes(in: inputData, range: 0..<inputData.count)
        guard let mdat = topBoxes.first(where: { $0.type == "mdat" }) else {
            throw QuickTimeMuxerError.missingRequiredBox("mdat")
        }
        guard let moov = topBoxes.first(where: { $0.type == "moov" }) else {
            throw QuickTimeMuxerError.missingRequiredBox("moov")
        }

        let moovChildren = try parseBoxes(in: inputData, range: moov.payloadStart..<moov.end)
        let existingTraks = moovChildren.filter { $0.type == "trak" }
        guard !existingTraks.isEmpty else {
            throw QuickTimeMuxerError.missingRequiredBox("trak")
        }

        let mediaPayload = inputData.subdata(in: mdat.payloadStart..<mdat.end)
        let track3SampleSize = LivePhotoBinaryTemplates.track3Sample.count
        let newPayloadSize = mediaPayload.count + track3SampleSize
        let needs64BitMdat = UInt64(8 + newPayloadSize) > UInt64(UInt32.max)
        let mdatHeaderLen = needs64BitMdat ? 16 : 8
        let newMdatPayloadStart = canonicalFtyp.count + canonicalWide.count + mdatHeaderLen
        let offsetDelta = Int64(newMdatPayloadStart) - Int64(mdat.payloadStart)

        var relocatedTraks: [Data] = []
        relocatedTraks.reserveCapacity(existingTraks.count)
        for (idx, trak) in existingTraks.enumerated() {
            let raw = inputData.subdata(in: trak.start..<trak.end)
            let updated = try relocateAndNormalizeTrak(
                raw,
                offsetDelta: offsetDelta,
                newTrackID: UInt32(idx + 1)
            )
            relocatedTraks.append(updated)
        }

        let stillOffset = newMdatPayloadStart + mediaPayload.count
        guard stillOffset <= Int(UInt32.max) else {
            throw QuickTimeMuxerError.chunkOffsetOverflow
        }

        let mvhdDuration = max(1, UInt32((totalDurationSeconds * 600.0).rounded()))
        let stillTicks = max(0, UInt32((stillTimeSeconds * 600.0).rounded()))
        let nextTrackID = UInt32(existingTraks.count + 2)

        let mvhdBox = buildMvhd(timescale: 600, duration: mvhdDuration, nextTrackID: nextTrackID)
        let stillTrak = buildTrack3StillImageTime(
            trackID: UInt32(existingTraks.count + 1),
            sampleOffset: UInt32(stillOffset),
            emptyEditDuration: stillTicks
        )
        let metaBox = buildMoovMeta(contentIdentifier: assetUUID)

        var moovPayload = Data()
        moovPayload.append(mvhdBox)
        for t in relocatedTraks {
            moovPayload.append(t)
        }
        moovPayload.append(stillTrak)
        moovPayload.append(metaBox)
        let moovBox = wrapBox(type: "moov", payload: moovPayload)

        var out = Data(capacity: newMdatPayloadStart + newPayloadSize + moovBox.count)
        out.append(contentsOf: canonicalFtyp)
        out.append(contentsOf: canonicalWide)
        appendMdatHeader(to: &out, payloadLength: newPayloadSize, force64Bit: needs64BitMdat)
        out.append(mediaPayload)
        out.append(contentsOf: LivePhotoBinaryTemplates.track3Sample)
        out.append(moovBox)
        return out
    }

    // MARK: - Box Parsing & Relocation

    private static let containerTypes: Set<String> = [
        "moov", "trak", "mdia", "minf", "stbl", "edts", "dinf", "udta"
    ]

    private static func parseBoxes(in data: Data, range: Range<Int>) throws -> [BoxSpan] {
        var result: [BoxSpan] = []
        var cursor = range.lowerBound
        while cursor + 8 <= range.upperBound {
            let size32 = Int(readUInt32BE(data, at: cursor))
            let typeData = data.subdata(in: (cursor + 4)..<(cursor + 8))
            let type = String(data: typeData, encoding: .ascii) ?? "????"
            var headerSize = 8
            var totalSize = size32
            if size32 == 1 {
                guard cursor + 16 <= range.upperBound else {
                    throw QuickTimeMuxerError.invalidContainer("Truncated 64-bit box header at \(cursor)")
                }
                let size64 = readUInt64BE(data, at: cursor + 8)
                guard size64 <= UInt64(Int.max) else {
                    throw QuickTimeMuxerError.invalidContainer("Box too large")
                }
                totalSize = Int(size64)
                headerSize = 16
            } else if size32 == 0 {
                totalSize = range.upperBound - cursor
            }
            guard totalSize >= headerSize, cursor + totalSize <= range.upperBound else {
                throw QuickTimeMuxerError.invalidContainer("Invalid box size for \(type) at \(cursor)")
            }
            result.append(BoxSpan(type: type, start: cursor, headerSize: headerSize, totalSize: totalSize))
            cursor += totalSize
        }
        return result
    }

    private static func isVideoTrack(in data: Data, trak: BoxSpan) -> Bool {
        guard let children = try? parseBoxes(in: data, range: trak.payloadStart..<trak.end),
              let mdia = children.first(where: { $0.type == "mdia" }),
              let mdiaChildren = try? parseBoxes(in: data, range: mdia.payloadStart..<mdia.end),
              let hdlr = mdiaChildren.first(where: { $0.type == "hdlr" }),
              hdlr.payloadSize >= 12 else {
            return false
        }
        let subtypeRange = (hdlr.payloadStart + 8)..<(hdlr.payloadStart + 12)
        return String(data: data.subdata(in: subtypeRange), encoding: .ascii) == "vide"
    }

    private static func relocateAndNormalizeTrak(
        _ trakData: Data,
        offsetDelta: Int64,
        newTrackID: UInt32
    ) throws -> Data {
        var mutable = trakData
        try patchTrakRecursive(&mutable, range: 0..<mutable.count, offsetDelta: offsetDelta, newTrackID: newTrackID)
        return mutable
    }

    private static func patchTrakRecursive(
        _ data: inout Data,
        range: Range<Int>,
        offsetDelta: Int64,
        newTrackID: UInt32
    ) throws {
        let boxes = try parseBoxes(in: data, range: range)
        for box in boxes {
            if box.type == "tkhd", box.payloadSize >= 16 {
                let version = data[box.payloadStart]
                let idOffset = box.payloadStart + (version == 1 ? 20 : 12)
                if idOffset + 4 <= box.end {
                    writeUInt32BE(newTrackID, to: &data, at: idOffset)
                }
            } else if box.type == "stco", box.payloadSize >= 8 {
                let count = Int(readUInt32BE(data, at: box.payloadStart + 4))
                for i in 0..<count {
                    let pos = box.payloadStart + 8 + i * 4
                    guard pos + 4 <= box.end else { break }
                    let oldVal = Int64(readUInt32BE(data, at: pos))
                    let newVal = oldVal + offsetDelta
                    guard newVal >= 0 && newVal <= Int64(UInt32.max) else {
                        throw QuickTimeMuxerError.chunkOffsetOverflow
                    }
                    writeUInt32BE(UInt32(newVal), to: &data, at: pos)
                }
            } else if box.type == "co64", box.payloadSize >= 8 {
                let count = Int(readUInt32BE(data, at: box.payloadStart + 4))
                for i in 0..<count {
                    let pos = box.payloadStart + 8 + i * 8
                    guard pos + 8 <= box.end else { break }
                    let oldVal = Int64(bitPattern: readUInt64BE(data, at: pos))
                    let newVal = oldVal + offsetDelta
                    guard newVal >= 0 else {
                        throw QuickTimeMuxerError.chunkOffsetOverflow
                    }
                    writeUInt64BE(UInt64(newVal), to: &data, at: pos)
                }
            } else if containerTypes.contains(box.type) {
                try patchTrakRecursive(&data, range: box.payloadStart..<box.end, offsetDelta: offsetDelta, newTrackID: newTrackID)
            }
        }
    }

    // MARK: - Canonical Box Builders

    private static func buildMvhd(timescale: UInt32, duration: UInt32, nextTrackID: UInt32) -> Data {
        var payload = Data(count: 100)
        // version=0, flags=0 (4B) -> 0
        // creation/modification time (8B) -> 0
        writeUInt32BE(timescale, to: &payload, at: 12)
        writeUInt32BE(duration, to: &payload, at: 16)
        writeUInt32BE(0x00010000, to: &payload, at: 20) // preferred rate 1.0
        writeUInt16BE(0x0100, to: &payload, at: 24)     // preferred volume 1.0
        // matrix: 3x3 identity (36 bytes starting at offset 36)
        writeIdentityMatrix(to: &payload, at: 36)
        writeUInt32BE(nextTrackID, to: &payload, at: 96)
        return wrapBox(type: "mvhd", payload: payload)
    }

    private static func buildTkhd(trackID: UInt32, duration: UInt32) -> Data {
        var payload = Data(count: 84)
        // version=0, flags=0x00000F (enabled, in movie, in preview, in poster)
        payload[3] = 0x0F
        writeUInt32BE(trackID, to: &payload, at: 12)
        writeUInt32BE(duration, to: &payload, at: 20)
        writeIdentityMatrix(to: &payload, at: 40)
        // width/height = 0x0 for metadata tracks
        return wrapBox(type: "tkhd", payload: payload)
    }

    private static func buildElst(entries: [(segDuration: UInt32, mediaTime: UInt32, mediaRate: UInt32)]) -> Data {
        var payload = Data(count: 8 + entries.count * 12)
        writeUInt32BE(UInt32(entries.count), to: &payload, at: 4)
        for (idx, entry) in entries.enumerated() {
            let off = 8 + idx * 12
            writeUInt32BE(entry.segDuration, to: &payload, at: off)
            writeUInt32BE(entry.mediaTime, to: &payload, at: off + 4)
            writeUInt32BE(entry.mediaRate, to: &payload, at: off + 8)
        }
        return wrapBox(type: "edts", payload: wrapBox(type: "elst", payload: payload))
    }

    private static func buildMdhd(timescale: UInt32, duration: UInt32) -> Data {
        var payload = Data(count: 24)
        writeUInt32BE(timescale, to: &payload, at: 12)
        writeUInt32BE(duration, to: &payload, at: 16)
        writeUInt16BE(0x55C4, to: &payload, at: 20) // 'und'
        return wrapBox(type: "mdhd", payload: payload)
    }

    private static func buildHdlr(componentType: String, subtype: String, name: String) -> Data {
        let nameBytes = Array(name.utf8) + [0x00]
        var payload = Data(count: 24 + nameBytes.count)
        writeFourCC(componentType, to: &payload, at: 4)
        writeFourCC(subtype, to: &payload, at: 8)
        payload.replaceSubrange(24..<(24 + nameBytes.count), with: nameBytes)
        return wrapBox(type: "hdlr", payload: payload)
    }

    private static func buildGmhdAndDinf() -> Data {
        // gmhd = 8B header + 24B gmin
        var gminPayload = Data(count: 16)
        writeUInt16BE(0x0040, to: &gminPayload, at: 4) // graphicsMode = ditherCopy (64)
        writeUInt16BE(0x8000, to: &gminPayload, at: 6) // opColor R
        writeUInt16BE(0x8000, to: &gminPayload, at: 8) // opColor G
        writeUInt16BE(0x8000, to: &gminPayload, at: 10) // opColor B
        let gmhd = wrapBox(type: "gmhd", payload: wrapBox(type: "gmin", payload: gminPayload))

        let dataHdlr = buildHdlr(componentType: "dhlr", subtype: "alis", name: "Core Media Data Handler")

        // dref -> alis (flags = 0x000001 self-contained)
        var alisPayload = Data(count: 4)
        alisPayload[3] = 0x01
        let alis = wrapBox(type: "alis", payload: alisPayload)
        var drefPayload = Data(count: 8)
        writeUInt32BE(1, to: &drefPayload, at: 4)
        drefPayload.append(alis)
        let dinf = wrapBox(type: "dinf", payload: wrapBox(type: "dref", payload: drefPayload))

        var out = Data()
        out.append(gmhd)
        out.append(dataHdlr)
        out.append(dinf)
        return out
    }

    private static func buildStts(count: UInt32, delta: UInt32) -> Data {
        var payload = Data(count: 16)
        writeUInt32BE(1, to: &payload, at: 4)
        writeUInt32BE(count, to: &payload, at: 8)
        writeUInt32BE(delta, to: &payload, at: 12)
        return wrapBox(type: "stts", payload: payload)
    }

    private static func buildStsc(firstChunk: UInt32, samplesPerChunk: UInt32, descIndex: UInt32) -> Data {
        var payload = Data(count: 20)
        writeUInt32BE(1, to: &payload, at: 4)
        writeUInt32BE(firstChunk, to: &payload, at: 8)
        writeUInt32BE(samplesPerChunk, to: &payload, at: 12)
        writeUInt32BE(descIndex, to: &payload, at: 16)
        return wrapBox(type: "stsc", payload: payload)
    }

    private static func buildConstantStsz(sampleSize: UInt32, sampleCount: UInt32) -> Data {
        var payload = Data(count: 12)
        writeUInt32BE(sampleSize, to: &payload, at: 4)
        writeUInt32BE(sampleCount, to: &payload, at: 8)
        return wrapBox(type: "stsz", payload: payload)
    }

    private static func buildStco(offsets: [UInt32]) -> Data {
        var payload = Data(count: 8 + offsets.count * 4)
        writeUInt32BE(UInt32(offsets.count), to: &payload, at: 4)
        for (idx, off) in offsets.enumerated() {
            writeUInt32BE(off, to: &payload, at: 8 + idx * 4)
        }
        return wrapBox(type: "stco", payload: payload)
    }

    private static func buildTrack2LivePhotoInfo(chunk0Offset: UInt32, chunk1Offset: UInt32) -> Data {
        var stblPayload = Data()
        stblPayload.append(contentsOf: LivePhotoBinaryTemplates.track2Stsd)
        stblPayload.append(buildStts(count: UInt32(AppConfig.lockScreenOutputFrameCount), delta: 1000))
        stblPayload.append(buildStsc(firstChunk: 1, samplesPerChunk: 30, descIndex: 1))
        stblPayload.append(buildConstantStsz(
            sampleSize: UInt32(LivePhotoBinaryTemplates.track2Sample.count),
            sampleCount: UInt32(AppConfig.lockScreenOutputFrameCount)
        ))
        stblPayload.append(buildStco(offsets: [chunk0Offset, chunk1Offset]))

        var minfPayload = buildGmhdAndDinf()
        minfPayload.append(wrapBox(type: "stbl", payload: stblPayload))

        var mdiaPayload = Data()
        mdiaPayload.append(buildMdhd(timescale: 60000, duration: 60000))
        mdiaPayload.append(buildHdlr(componentType: "mhlr", subtype: "meta", name: "Core Media Metadata"))
        mdiaPayload.append(wrapBox(type: "minf", payload: minfPayload))

        var trakPayload = Data()
        trakPayload.append(buildTkhd(trackID: 2, duration: 630))
        trakPayload.append(buildElst(entries: [
            (segDuration: 30, mediaTime: 0xFFFFFFFF, mediaRate: 0x00010000),
            (segDuration: 600, mediaTime: 0, mediaRate: 0x00010000)
        ]))
        trakPayload.append(wrapBox(type: "mdia", payload: mdiaPayload))
        return wrapBox(type: "trak", payload: trakPayload)
    }

    private static func buildTrack3StillImageTime(
        trackID: UInt32 = 3,
        sampleOffset: UInt32,
        emptyEditDuration: UInt32
    ) -> Data {
        var stblPayload = Data()
        stblPayload.append(contentsOf: LivePhotoBinaryTemplates.track3Stsd)
        stblPayload.append(buildStts(count: 1, delta: 1))
        stblPayload.append(buildStsc(firstChunk: 1, samplesPerChunk: 1, descIndex: 1))
        stblPayload.append(buildConstantStsz(
            sampleSize: UInt32(LivePhotoBinaryTemplates.track3Sample.count),
            sampleCount: 1
        ))
        stblPayload.append(buildStco(offsets: [sampleOffset]))

        var minfPayload = buildGmhdAndDinf()
        minfPayload.append(wrapBox(type: "stbl", payload: stblPayload))

        var mdiaPayload = Data()
        mdiaPayload.append(buildMdhd(timescale: 600, duration: 1))
        mdiaPayload.append(buildHdlr(componentType: "mhlr", subtype: "meta", name: "Core Media Metadata"))
        mdiaPayload.append(wrapBox(type: "minf", payload: minfPayload))

        var elstEntries: [(UInt32, UInt32, UInt32)] = []
        if emptyEditDuration > 0 {
            elstEntries.append((emptyEditDuration, 0xFFFFFFFF, 0x00010000))
        }
        elstEntries.append((1, 0, 0x00010000))

        var trakPayload = Data()
        trakPayload.append(buildTkhd(trackID: trackID, duration: emptyEditDuration + 1))
        trakPayload.append(buildElst(entries: elstEntries))
        trakPayload.append(wrapBox(type: "mdia", payload: mdiaPayload))
        return wrapBox(type: "trak", payload: trakPayload)
    }

    private static func buildMoovMeta(contentIdentifier: String) -> Data {
        // hdlr (no component type, subtype = 'mdta')
        var hdlrPayload = Data(count: 26)
        writeFourCC("mdta", to: &hdlrPayload, at: 8)
        let hdlr = wrapBox(type: "hdlr", payload: hdlrPayload)

        let keyName = Array("com.apple.quicktime.content.identifier".utf8)
        var keyEntry = Data(count: 8 + keyName.count)
        writeUInt32BE(UInt32(8 + keyName.count), to: &keyEntry, at: 0)
        writeFourCC("mdta", to: &keyEntry, at: 4)
        keyEntry.replaceSubrange(8..<(8 + keyName.count), with: keyName)

        var keysPayload = Data(count: 8)
        writeUInt32BE(1, to: &keysPayload, at: 4)
        keysPayload.append(keyEntry)
        let keys = wrapBox(type: "keys", payload: keysPayload)

        let uuidBytes = Array(contentIdentifier.utf8)
        var dataPayload = Data(count: 8 + uuidBytes.count)
        writeUInt32BE(1, to: &dataPayload, at: 0) // UTF-8 type indicator
        dataPayload.replaceSubrange(8..<(8 + uuidBytes.count), with: uuidBytes)
        let dataBox = wrapBox(type: "data", payload: dataPayload)

        var itemBox = Data(count: 8 + dataBox.count)
        writeUInt32BE(UInt32(8 + dataBox.count), to: &itemBox, at: 0)
        writeUInt32BE(1, to: &itemBox, at: 4)
        itemBox.replaceSubrange(8..<(8 + dataBox.count), with: dataBox)
        let ilst = wrapBox(type: "ilst", payload: itemBox)

        var metaPayload = Data()
        metaPayload.append(hdlr)
        metaPayload.append(keys)
        metaPayload.append(ilst)
        return wrapBox(type: "meta", payload: metaPayload)
    }

    // MARK: - Byte Utilities

    private static func wrapBox(type: String, payload: Data) -> Data {
        var box = Data(count: 8 + payload.count)
        writeUInt32BE(UInt32(8 + payload.count), to: &box, at: 0)
        writeFourCC(type, to: &box, at: 4)
        box.replaceSubrange(8..<(8 + payload.count), with: payload)
        return box
    }

    private static func appendMdatHeader(to data: inout Data, payloadLength: Int, force64Bit: Bool) {
        if force64Bit {
            var header = Data(count: 16)
            writeUInt32BE(1, to: &header, at: 0)
            writeFourCC("mdat", to: &header, at: 4)
            writeUInt64BE(UInt64(16 + payloadLength), to: &header, at: 8)
            data.append(header)
        } else {
            var header = Data(count: 8)
            writeUInt32BE(UInt32(8 + payloadLength), to: &header, at: 0)
            writeFourCC("mdat", to: &header, at: 4)
            data.append(header)
        }
    }

    private static func writeIdentityMatrix(to data: inout Data, at offset: Int) {
        writeUInt32BE(0x00010000, to: &data, at: offset)
        writeUInt32BE(0x00010000, to: &data, at: offset + 16)
        writeUInt32BE(0x40000000, to: &data, at: offset + 32)
    }

    private static func writeFourCC(_ code: String, to data: inout Data, at offset: Int) {
        let bytes = Array(code.utf8)
        for i in 0..<4 {
            data[offset + i] = i < bytes.count ? bytes[i] : 0x20
        }
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }

    private static func readUInt64BE(_ data: Data, at offset: Int) -> UInt64 {
        (UInt64(readUInt32BE(data, at: offset)) << 32)
            | UInt64(readUInt32BE(data, at: offset + 4))
    }

    private static func writeUInt16BE(_ value: UInt16, to data: inout Data, at offset: Int) {
        data[offset] = UInt8((value >> 8) & 0xFF)
        data[offset + 1] = UInt8(value & 0xFF)
    }

    private static func writeUInt32BE(_ value: UInt32, to: inout Data, at offset: Int) {
        to[offset] = UInt8((value >> 24) & 0xFF)
        to[offset + 1] = UInt8((value >> 16) & 0xFF)
        to[offset + 2] = UInt8((value >> 8) & 0xFF)
        to[offset + 3] = UInt8(value & 0xFF)
    }

    private static func writeUInt64BE(_ value: UInt64, to: inout Data, at offset: Int) {
        writeUInt32BE(UInt32((value >> 32) & 0xFFFFFFFF), to: &to, at: offset)
        writeUInt32BE(UInt32(value & 0xFFFFFFFF), to: &to, at: offset + 4)
    }
}
