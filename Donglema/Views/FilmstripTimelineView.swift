import SwiftUI
import UIKit

struct FilmstripTimelineView: View {
    let duration: Double
    let overviewThumbnails: [UIImage]
    let detailThumbnails: [UIImage]
    @Binding var startTime: Double
    @Binding var endTime: Double

    @State private var windowStart: Double = 0
    @State private var dragBaseStart: Double?
    @State private var dragBaseEnd: Double?
    @State private var dragBaseWindow: Double?

    private let minClip = AppConfig.minimumClipDuration
    private let maxClip = AppConfig.maximumClipDuration
    private let zoomWindowSpan: Double = 8.0

    private var effectiveWindowSpan: Double {
        min(duration, max(zoomWindowSpan, maxClip))
    }

    var body: some View {
        VStack(spacing: 8) {
            overviewStrip
            detailTrimStrip
        }
        .onAppear {
            clampWindowToSelection()
        }
        .onChange(of: duration) { _, _ in
            windowStart = 0
            clampWindowToSelection()
        }
    }

    private var overviewStrip: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let safeDur = max(0.5, duration)
            let selLeft = CGFloat(startTime / safeDur) * width
            let selWidth = max(12, CGFloat((endTime - startTime) / safeDur) * width)

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if overviewThumbnails.isEmpty {
                        Rectangle().fill(Color.black.opacity(0.08))
                    } else {
                        ForEach(Array(overviewThumbnails.enumerated()), id: \.offset) { _, img in
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: width / CGFloat(overviewThumbnails.count), height: 32)
                                .clipped()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.28))
                )

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(AppTheme.accent, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.18)))
                    .frame(width: min(width, selWidth), height: 32)
                    .offset(x: min(max(0, selLeft), max(0, width - min(width, selWidth))))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let span = endTime - startTime
                        let ratio = min(max(0, value.location.x / width), 1)
                        var targetCenter = Double(ratio) * safeDur
                        let half = span * 0.5
                        targetCenter = min(max(half, targetCenter), safeDur - half)
                        startTime = max(0, targetCenter - half)
                        endTime = min(safeDur, startTime + span)
                        clampWindowToSelection()
                    }
            )
        }
        .frame(height: 32)
    }

    private var detailTrimStrip: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let handleWidth: CGFloat = 20
            let innerWidth = max(40, width - handleWidth * 2)
            let winSpan = max(0.5, effectiveWindowSpan)

            let normStart = CGFloat((startTime - windowStart) / winSpan)
            let normEnd = CGFloat((endTime - windowStart) / winSpan)
            let boxLeft = handleWidth + min(max(0, normStart), 1) * innerWidth
            let boxRight = handleWidth + min(max(0, normEnd), 1) * innerWidth
            let activeWidth = max(16, boxRight - boxLeft)

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if detailThumbnails.isEmpty {
                        Rectangle().fill(Color.black.opacity(0.08))
                    } else {
                        ForEach(Array(detailThumbnails.enumerated()), id: \.offset) { _, img in
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: width / CGFloat(detailThumbnails.count), height: 58)
                                .clipped()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if dragBaseStart == nil {
                                dragBaseStart = startTime
                                dragBaseEnd = endTime
                                dragBaseWindow = windowStart
                            }
                            guard let bStart = dragBaseStart,
                                  let bEnd = dragBaseEnd,
                                  let bWin = dragBaseWindow else { return }

                            let deltaSec = -Double(value.translation.width / innerWidth) * winSpan
                            let clipLen = bEnd - bStart
                            if duration > winSpan {
                                let maxWinStart = max(0, duration - winSpan)
                                let nextWin = min(max(0, bWin + deltaSec), maxWinStart)
                                windowStart = nextWin
                                let shiftedStart = min(max(0, bStart + deltaSec), max(0, duration - clipLen))
                                startTime = shiftedStart
                                endTime = min(duration, shiftedStart + clipLen)
                            } else {
                                let shiftedStart = min(max(0, bStart - deltaSec), max(0, duration - clipLen))
                                startTime = shiftedStart
                                endTime = min(duration, shiftedStart + clipLen)
                            }
                        }
                        .onEnded { _ in
                            dragBaseStart = nil
                            dragBaseEnd = nil
                            dragBaseWindow = nil
                        }
                )

                // Left & Right dimmed masks
                HStack(spacing: 0) {
                    Color.black.opacity(0.45)
                        .frame(width: max(0, boxLeft - handleWidth))
                    Spacer(minLength: 0)
                    Color.black.opacity(0.45)
                        .frame(width: max(0, width - (boxRight + handleWidth)))
                }
                .allowsHitTesting(false)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Pink Selection Box with < and > handles
                HStack(spacing: 0) {
                    handleView(symbol: "chevron.left")
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    if dragBaseStart == nil { dragBaseStart = startTime }
                                    guard let base = dragBaseStart else { return }
                                    let deltaSec = Double(value.translation.width / innerWidth) * winSpan
                                    let minAllowed = max(windowStart, endTime - min(maxClip, duration))
                                    let maxAllowed = endTime - min(minClip, duration)
                                    startTime = min(max(minAllowed, base + deltaSec), maxAllowed)
                                }
                                .onEnded { _ in dragBaseStart = nil }
                        )

                    Rectangle()
                        .fill(Color.clear)
                        .frame(width: activeWidth, height: 58)
                        .overlay(
                            VStack {
                                Rectangle().fill(AppTheme.accent).frame(height: 3)
                                Spacer()
                                Rectangle().fill(AppTheme.accent).frame(height: 3)
                            }
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    if dragBaseStart == nil {
                                        dragBaseStart = startTime
                                        dragBaseEnd = endTime
                                    }
                                    guard let bStart = dragBaseStart, let bEnd = dragBaseEnd else { return }
                                    let span = bEnd - bStart
                                    let deltaSec = Double(value.translation.width / innerWidth) * winSpan
                                    let minStart = max(0, windowStart)
                                    let maxStart = min(duration - span, windowStart + winSpan - span)
                                    let nextStart = min(max(minStart, bStart + deltaSec), max(minStart, maxStart))
                                    startTime = nextStart
                                    endTime = min(duration, nextStart + span)
                                }
                                .onEnded { _ in
                                    dragBaseStart = nil
                                    dragBaseEnd = nil
                                }
                        )

                    handleView(symbol: "chevron.right")
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    if dragBaseEnd == nil { dragBaseEnd = endTime }
                                    guard let base = dragBaseEnd else { return }
                                    let deltaSec = Double(value.translation.width / innerWidth) * winSpan
                                    let minAllowed = startTime + min(minClip, duration)
                                    let maxAllowed = min(min(duration, windowStart + winSpan), startTime + min(maxClip, duration))
                                    endTime = min(max(minAllowed, base + deltaSec), maxAllowed)
                                }
                                .onEnded { _ in dragBaseEnd = nil }
                        )
                }
                .offset(x: boxLeft - handleWidth)
            }
        }
        .frame(height: 58)
    }

    private func handleView(symbol: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppTheme.accent)
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 20, height: 58)
        .contentShape(Rectangle())
    }

    private func clampWindowToSelection() {
        let winSpan = effectiveWindowSpan
        if startTime < windowStart {
            windowStart = max(0, startTime)
        } else if endTime > windowStart + winSpan {
            windowStart = max(0, min(duration - winSpan, endTime - winSpan))
        }
    }
}
