import CoreGraphics
import Foundation
import Photos
import UIKit

enum WorkflowMode: String, Identifiable {
    case lockScreen
    case share

    var id: String { rawValue }
}

enum RhythmMode: String, CaseIterable, Identifiable {
    case gentle
    case crisp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gentle: return "柔和"
        case .crisp: return "利落"
        }
    }

    var subtitle: String {
        switch self {
        case .gentle: return "匀速播完，更舒展"
        case .crisp: return "先快后慢，收尾干脆"
        }
    }

    func normalizedProgress(at stepIndex: Int, totalSteps: Int) -> Double {
        guard totalSteps > 1 else { return 1.0 }
        let t = Double(stepIndex) / Double(totalSteps - 1)
        switch self {
        case .gentle:
            return t
        case .crisp:
            return 1.0 - pow(1.0 - t, 1.85)
        }
    }
}

enum ShareAspectRatio: String, CaseIterable, Identifiable {
    case original
    case ratio3x4
    case ratio9x16
    case ratio1x1
    case ratio4x3

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原比例"
        case .ratio3x4: return "3:4"
        case .ratio9x16: return "9:16"
        case .ratio1x1: return "1:1"
        case .ratio4x3: return "4:3"
        }
    }

    func aspectRatio(naturalSize: CGSize) -> CGFloat {
        switch self {
        case .original:
            guard naturalSize.height > 0 else { return 9.0 / 16.0 }
            return naturalSize.width / naturalSize.height
        case .ratio3x4:
            return 3.0 / 4.0
        case .ratio9x16:
            return 9.0 / 16.0
        case .ratio1x1:
            return 1.0
        case .ratio4x3:
            return 4.0 / 3.0
        }
    }

    func outputSize(for naturalSize: CGSize, maxEdge: CGFloat = 1440) -> CGSize {
        let ratio = aspectRatio(naturalSize: naturalSize)
        var width: CGFloat
        var height: CGFloat
        if ratio <= 1.0 {
            height = min(maxEdge, max(naturalSize.height, 1080))
            width = height * ratio
        } else {
            width = min(maxEdge, max(naturalSize.width, 1080))
            height = width / ratio
        }
        // HEVC encoders require even dimensions
        let evenW = max(2, Int((width / 2.0).rounded()) * 2)
        let evenH = max(2, Int((height / 2.0).rounded()) * 2)
        return CGSize(width: evenW, height: evenH)
    }
}

struct LoadedMediaItem: Identifiable, Equatable {
    let id = UUID()
    let videoURL: URL
    let duration: Double
    let naturalSize: CGSize
    let isFromLivePhoto: Bool
}

struct ClipTrimSelection: Equatable {
    var startTime: Double
    var endTime: Double
    /// Normalized pan offset in [-1, 1] along X and Y axes inside the crop frame.
    var normalizedPan: CGSize = .zero

    var duration: Double {
        max(0, endTime - startTime)
    }

    var isOverRecommendedDuration: Bool {
        duration > AppConfig.recommendedLockScreenMaxDuration + 0.05
    }
}

struct GeneratedLivePhotoOutput: Identifiable {
    let id = UUID()
    let imageURL: URL
    let movURL: URL
    let assetUUID: String
    let livePhoto: PHLivePhoto?
    let previewImage: UIImage?
    let trimSelection: ClipTrimSelection
    let rhythm: RhythmMode?
}
