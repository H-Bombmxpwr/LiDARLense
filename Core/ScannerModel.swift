import Foundation
import Observation
import UIKit

/// Glue between perception and feedback. Owns the engines, holds the latest snapshot for the UI,
/// and turns each snapshot into sounds, speech and haptics according to the user's settings.
@Observable
final class ScannerModel {
    let settings = AppSettings()
    let route = AudioRouteMonitor()

    private(set) var snapshot = PerceptionSnapshot()
    private(set) var tracking: TrackingStatus = .starting
    private(set) var modelStatus: ModelStatus = .loading
    private(set) var torchOn = false
    private(set) var isRunning = false

    var hasLiDAR: Bool { engine.hasLiDAR }

    @ObservationIgnored let engine = PerceptionEngine()
    @ObservationIgnored private let soundscape = SpatialSoundscape()
    @ObservationIgnored private let speech = SpeechGuide()
    @ObservationIgnored private let haptics = ProximityHaptics()
    @ObservationIgnored private var hasAnnouncedReady = false
    @ObservationIgnored private var viewportSize = CGSize(width: 390, height: 844)
    /// Consecutive updates an obstacle has been seen; it must persist before it makes noise.
    @ObservationIgnored private var obstacleStreak = 0
    @ObservationIgnored private var resumeWhenActive = false

    init() {
        engine.onSnapshot = { [weak self] in self?.handle($0) }
        engine.onTrackingStatus = { [weak self] status in self?.handleTracking(status) }
        engine.onModelStatus = { [weak self] in self?.modelStatus = $0 }
    }

    // MARK: - Derived state for the UI

    /// Objects within the selected range, nearest first.
    var objectsInRange: [TrackedObject] {
        snapshot.objects.filter { ($0.distance ?? .infinity) <= settings.range }
    }

    /// The single most important thing to tell the user about right now.
    var nearestSummary: (title: String, distance: Float, azimuth: Float)? {
        let object = objectsInRange.first
        let obstacle = snapshot.nearestObstacle
        if let object, let d = object.distance, d <= (obstacle?.distance ?? .infinity) + 0.3 {
            return (object.label.capitalized, d, object.azimuth)
        }
        if let obstacle {
            return ("Obstacle", obstacle.distance, obstacle.azimuth)
        }
        return nil
    }

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        hasAnnouncedReady = false
        obstacleStreak = 0
        UIApplication.shared.isIdleTimerDisabled = true
        engine.start()
        soundscape.start()
        if settings.hapticsEnabled { haptics.start() }
        if torchOn { engine.setTorch(true) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        UIApplication.shared.isIdleTimerDisabled = false
        engine.pause()
        soundscape.stop()
        haptics.stop()
        speech.stop()
        speech.reset()
        snapshot = PerceptionSnapshot()
        tracking = .starting
        if torchOn { torchOn = false }
    }

    func toggleRunning() {
        if isRunning {
            stop()
            if !settings.muted { speech.speak("Stopped.", interrupt: true) }
        } else {
            start()
        }
    }

    /// Called when the app goes to the background / comes back.
    func appDidEnterBackground() {
        resumeWhenActive = isRunning
        stop()
    }

    func appDidBecomeActive() {
        if resumeWhenActive { start() }
        resumeWhenActive = false
    }

    func toggleMute() {
        settings.muted.toggle()
        if settings.muted {
            speech.stop()
            soundscape.update(cues: [], volume: 0, ducked: false, directionBoost: settings.directionBoost, headphones: route.isHeadphones)
        } else {
            speech.speak("Sound on.", interrupt: true)
        }
    }

    func setViewportSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        viewportSize = size
        pushConfig()
    }

    // MARK: - Actions

    func toggleTorch() {
        let wanted = !torchOn
        if engine.setTorch(wanted) {
            torchOn = wanted
        } else {
            speech.speak("Light isn't available.", interrupt: true)
        }
    }

    func describeScene() {
        guard isRunning else { return }
        speech.unit = settings.unit
        speech.rate = settings.speechRate
        speech.describe(objects: snapshot.objects, centerDistance: snapshot.centerDistance,
                        obstacle: snapshot.nearestObstacle, range: settings.range)
    }

    func announceRange() {
        // VoiceOver already reads the new value of the adjustable range control.
        guard settings.speechEnabled, !UIAccessibility.isVoiceOverRunning else { return }
        speech.unit = settings.unit
        speech.speak("Range \(Units.spoken(settings.range, settings.unit)).", interrupt: true)
    }

    /// Plays a sample of a sound so people can learn what each one means.
    func previewSound(_ earcon: Earcon) {
        soundscape.playOnce(earcon)
    }

    func settingsChanged() {
        pushConfig()
        if settings.hapticsEnabled, isRunning { haptics.start() } else { haptics.stop() }
        if !settings.speechEnabled { speech.stop() }
    }

    // MARK: - Snapshot handling

    private func pushConfig() {
        engine.config = PerceptionConfig(range: settings.range, minConfidence: settings.minConfidence, viewportSize: viewportSize)
    }

    private func handleTracking(_ status: TrackingStatus) {
        tracking = status
        if status == .normal, isRunning, !hasAnnouncedReady, settings.speechEnabled, !settings.muted {
            hasAnnouncedReady = true
            speech.unit = settings.unit
            speech.speak("Ready. Range \(Units.spoken(settings.range, settings.unit)).", interrupt: false)
        }
    }

    private func handle(_ snapshot: PerceptionSnapshot) {
        guard isRunning else { return }
        self.snapshot = snapshot
        pushConfig()

        let range = settings.range
        let inRange = objectsInRange
        let rawObstacle = snapshot.nearestObstacle.flatMap { $0.distance <= range ? $0 : nil }
        // Debounce: ignore obstacles that flicker in for a single update (LiDAR noise, the floor).
        obstacleStreak = rawObstacle == nil ? 0 : obstacleStreak + 1
        let obstacle = obstacleStreak >= 3 ? rawObstacle : nil
        let audible = !settings.muted

        // Speech
        if settings.speechEnabled, audible {
            speech.unit = settings.unit
            speech.rate = settings.speechRate
            speech.update(objects: inRange, obstacle: obstacle, range: range, announceNew: settings.announceNewObjects)
        }

        // Spatial sound
        var cues: [SoundCue] = []
        // Only the single nearest recognized object gets a tone, to keep things calm.
        let nearestObject = inRange.first { $0.distance != nil }
        if settings.soundEnabled, audible {
            // Skip the sonar tick when it would just duplicate the nearest object's tone.
            let duplicatesObject = obstacle.map { o in
                nearestObject.map { abs(($0.distance ?? 99) - o.distance) < 0.35 && abs($0.azimuth - o.azimuth) < 0.3 } ?? false
            } ?? false
            if settings.soundMode.includesObstacles, let obstacle,
               !(duplicatesObject && settings.soundMode.includesObjects) {
                let p = proximity(obstacle.distance, range)
                cues.append(SoundCue(
                    key: "obstacle",
                    earcon: .obstacle(level: min(3, Int(p * 4))),
                    direction: obstacle.direction,
                    proximity: p,
                    interval: 1.2 - 1.0 * Double(pow(p, 1.3)) // 1.2 s far … 0.2 s touching
                ))
            }
            if settings.soundMode.includesObjects {
                if let object = nearestObject, let d = object.distance {
                    let p = proximity(d, range)
                    cues.append(SoundCue(
                        key: "object-\(object.id)",
                        earcon: .object(object.category),
                        direction: object.direction,
                        proximity: p,
                        interval: 2.0 - 1.3 * Double(p)
                    ))
                }
            }
        }
        soundscape.update(cues: cues, volume: settings.volume, ducked: speech.isSpeaking,
                          directionBoost: settings.directionBoost, headphones: route.isHeadphones)

        // Haptics
        haptics.update(proximity: settings.hapticsEnabled ? obstacle.map { proximity($0.distance, range) } : nil)
    }

    private func proximity(_ distance: Float, _ range: Float) -> Float {
        max(0, min(1, 1 - distance / max(range, 0.1)))
    }
}
