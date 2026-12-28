import UIKit

/// Taps that speed up as the nearest obstacle gets closer, like a car's parking sensor.
/// Useful without headphones or in noisy places. Main thread only.
final class ProximityHaptics {
    private let generator = UIImpactFeedbackGenerator(style: .rigid)
    private var timer: Timer?
    private var proximity: Float?
    private var lastTap: TimeInterval = 0

    /// Seconds between obstacle taps, shared by sound and vibration so they keep the same pace:
    /// 1.2 s at the edge of range, 0.2 s touching.
    static func interval(_ proximity: Float) -> TimeInterval {
        1.2 - 1.0 * Double(pow(max(0, min(1, proximity)), 1.3))
    }

    func start() {
        guard timer == nil else { return }
        generator.prepare()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        proximity = nil
    }

    /// 0 = at the edge of range, 1 = touching; nil = nothing in range.
    func update(proximity: Float?) {
        self.proximity = proximity
    }

    private func tick() {
        guard let p = proximity, p > 0.35 else { return }
        let now = CACurrentMediaTime()
        let interval = Self.interval(p)
        guard now - lastTap >= interval else { return }
        lastTap = now
        generator.impactOccurred(intensity: CGFloat(0.35 + 0.65 * p))
        generator.prepare()
    }
}
