import UIKit

/// Taps that speed up as the nearest obstacle gets closer, like a car's parking sensor.
/// Useful without headphones or in noisy places. Main thread only.
final class ProximityHaptics {
    private let generator = UIImpactFeedbackGenerator(style: .rigid)
    private var timer: Timer?
    private var proximity: Float?
    private var lastTap: TimeInterval = 0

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
        let interval = Double(1.0 - 0.8 * p) // slower when farther, faster when touching
        guard now - lastTap >= interval else { return }
        lastTap = now
        generator.impactOccurred(intensity: CGFloat(0.35 + 0.65 * p))
        generator.prepare()
    }
}
