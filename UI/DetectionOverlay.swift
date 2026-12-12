import SwiftUI

/// Boxes and distance tags drawn over the camera feed.
struct DetectionOverlay: View {
    let objects: [TrackedObject]
    let range: Float
    let unit: DistanceUnit
    let showOutOfRange: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(visibleObjects) { object in
                    DetectionBox(object: object, range: range, unit: unit, canvas: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeOut(duration: 0.15), value: objects)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true) // spoken feedback covers this
    }

    private var visibleObjects: [TrackedObject] {
        showOutOfRange ? objects : objects.filter { ($0.distance ?? .infinity) <= range }
    }
}

private struct DetectionBox: View {
    let object: TrackedObject
    let range: Float
    let unit: DistanceUnit
    let canvas: CGSize

    private var inRange: Bool { (object.distance ?? .infinity) <= range }
    private var color: Color { Theme.proximityColor(object.distance, range: range) }

    private var rect: CGRect {
        CGRect(
            x: object.viewRect.minX * canvas.width,
            y: object.viewRect.minY * canvas.height,
            width: object.viewRect.width * canvas.width,
            height: object.viewRect.height * canvas.height
        )
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(color, style: StrokeStyle(lineWidth: inRange ? 3 : 1.5, dash: inRange ? [] : [6, 5]))
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(color.opacity(inRange ? 0.10 : 0))
                )
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)

            tag
                .fixedSize()
                .position(x: min(max(rect.midX, 70), canvas.width - 70), y: max(rect.minY - 18, 70))
        }
    }

    private var tag: some View {
        HStack(spacing: 6) {
            Text(object.label.capitalized)
                .font(Theme.rounded(.subheadline, .bold))
            if let d = object.distance {
                Text(Units.display(d, unit))
                    .font(Theme.rounded(.subheadline, .semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(color, in: Capsule())
                    .foregroundStyle(inRange ? .black : .white)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 10)
        .padding(.trailing, object.distance == nil ? 10 : 4)
        .padding(.vertical, 4)
        .background(.black.opacity(inRange ? 0.7 : 0.45), in: Capsule())
        .opacity(inRange ? 1 : 0.75)
    }
}

/// Crosshair at the center of the screen with a live rangefinder readout.
struct CenterReticle: View {
    let distance: Float?
    let range: Float
    let unit: DistanceUnit

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                .frame(width: 34, height: 34)
            Circle()
                .fill(Theme.proximityColor(distance, range: range))
                .frame(width: 8, height: 8)
            ForEach(0..<4) { i in
                Capsule()
                    .fill(.white.opacity(0.9))
                    .frame(width: 2, height: 9)
                    .offset(y: -24)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 4)
        .overlay(alignment: .bottom) {
            Text(distance.map { Units.display($0, unit) } ?? "—")
                .font(Theme.rounded(.headline, .bold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.black.opacity(0.55), in: Capsule())
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.15), value: distance)
                .fixedSize()
                .offset(y: 44)
        }
        // Centered on the full screen (same center as the camera image), not the safe area.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Five segments showing how close the nearest obstacle is to the left, ahead and to the right.
struct ObstacleBar: View {
    let sectors: [Float?]
    let range: Float

    var body: some View {
        HStack(spacing: 5) {
            ForEach(sectors.indices, id: \.self) { i in
                let d = sectors[i]
                Capsule()
                    .fill(d == nil ? Color.white.opacity(0.15) : Theme.proximityColor(d, range: range))
                    .frame(height: 8)
                    .scaleEffect(y: d.map { 1 + CGFloat(max(0, 1 - $0 / range)) * 0.8 } ?? 1)
            }
        }
        .animation(.easeOut(duration: 0.15), value: sectors.map { $0 ?? -1 })
        .accessibilityHidden(true)
    }
}
