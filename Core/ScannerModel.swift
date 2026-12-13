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
    /// Scanning is paused because Settings is open; it resumes when Settings closes.
    private(set) var isPausedForSettings = false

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
    @ObservationIgnored private var torchBeforePause = false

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

    /// Find mode: the nearest visible object matching the target, at any distance.
    var findTarget: TrackedObject? {
        snapshot.objects.first { $0.label == settings.findTarget && $0.distance != nil }
    }

    /// Point mode: the recognized object under the crosshair, if any (smallest box wins).
    var pointedObject: TrackedObject? {
        let center = CGPoint(x: 0.5, y: 0.5)
        return snapshot.objects
            .filter { $0.viewRect.contains(center) }
            .min { $0.viewRect.width * $0.viewRect.height < $1.viewRect.width * $1.viewRect.height }
    }

    /// What the big readout at the bottom shows, depending on the mode.
    var readout: Readout {
        let unit = settings.unit
        switch settings.mode {
        case .walk, .explore:
            guard let s = nearestSummary else {
                return Readout(title: "Path clear", detail: "Nothing within \(Units.rangeLabel(settings.range, unit))", distance: nil, azimuth: nil, icon: "checkmark")
            }
            return Readout(title: s.title, detail: "\(Units.display(s.distance, unit)) · \(Direction.word(s.azimuth))", distance: s.distance, azimuth: s.azimuth, icon: "arrow.up")
        case .find:
            let label = settings.findTarget
            guard let t = findTarget, let d = t.distance else {
                return Readout(title: "Looking for \(label)", detail: "Turn slowly to scan the room", distance: nil, azimuth: nil, icon: "binoculars.fill")
            }
            return Readout(title: label.capitalized, detail: "\(Units.display(d, unit)) · \(Direction.word(t.azimuth))", distance: d, azimuth: t.azimuth, icon: "arrow.up")
        case .point:
            let d = pointedObject?.distance ?? snapshot.centerDistance
            let title = pointedObject.map { $0.label.capitalized } ?? (d == nil ? "Nothing measured" : "Surface")
            return Readout(title: title, detail: d.map { Units.display($0, unit) } ?? "Aim at something closer", distance: d, azimuth: d == nil ? nil : 0, icon: "scope")
        }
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

    /// Settings opened: freeze the camera, LiDAR and all sound so nothing talks over the menu.
    func pauseForSettings() {
        guard isRunning else { return }
        torchBeforePause = torchOn
        stop()
        isPausedForSettings = true
    }

    /// Settings closed: apply changes and pick up where we left off.
    func resumeAfterSettings() {
        settingsChanged()
        guard isPausedForSettings else { return }
        isPausedForSettings = false
        start()
        if torchBeforePause {
            // The AR session resets the torch while it starts up, so turn it back on a moment later.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.isRunning, !self.torchOn else { return }
                self.toggleTorch()
            }
        }
    }

    func setMode(_ mode: ScanMode) {
        guard mode != settings.mode else { return }
        settings.mode = mode
        modeChanged()
    }

    func setFindTarget(_ label: String) {
        settings.findTarget = label
        modeChanged()
    }

    private func modeChanged() {
        speech.reset()
        obstacleStreak = 0
        soundscape.update(cues: [], volume: settings.volume, ducked: false, directionBoost: settings.directionBoost, headphones: route.isHeadphones)
        guard isRunning, settings.speechEnabled, !settings.muted else { return }
        var line = "\(settings.mode.title) mode."
        if settings.mode == .find { line = "Finding \(settings.findTarget)." }
        speech.speak(line, interrupt: true)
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

    /// The Describe button. Always speaks, even when muted or with voice turned off, because the
    /// person explicitly asked.
    func describeScene() {
        guard isRunning else { return }
        speech.unit = settings.unit
        speech.rate = settings.speechRate
        switch settings.mode {
        case .walk, .explore:
            speech.describe(objects: snapshot.objects, centerDistance: snapshot.centerDistance,
                            obstacle: snapshot.nearestObstacle, range: settings.range)
        case .find:
            speech.describeTarget(findTarget, label: settings.findTarget)
        case .point:
            speech.describePoint(object: pointedObject, centerDistance: snapshot.centerDistance)
        }
    }

    func announceRange() {
        // VoiceOver already reads the new value of the adjustable range control.
        guard settings.speechEnabled, !UIAccessibility.isVoiceOverRunning else { return }
        speech.unit = settings.unit
        speech.speak("Range \(Units.spoken(settings.range, settings.unit)).", interrupt: true)
    }

    /// Plays a sample of a sound so people can learn what each one means.
    func previewSound(_ earcon: Earcon) {
        soundscape.playOnce(earcon, volume: settings.volume)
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
            let range = settings.mode == .find ? "Finding \(settings.findTarget)." : "Range \(Units.spoken(settings.range, settings.unit))."
            speech.speak("\(settings.mode.title) mode. \(range)", interrupt: false)
        }
    }

    private func handle(_ snapshot: PerceptionSnapshot) {
        guard isRunning else { return }
        self.snapshot = snapshot
        pushConfig()

        let range = settings.range
        let rawObstacle = snapshot.nearestObstacle.flatMap { $0.distance <= range ? $0 : nil }
        // Debounce: ignore obstacles that flicker in for a single update (LiDAR noise, the floor).
        obstacleStreak = rawObstacle == nil ? 0 : obstacleStreak + 1
        let obstacle = obstacleStreak >= 3 ? rawObstacle : nil

        speech.unit = settings.unit
        speech.rate = settings.speechRate
        let speak = settings.speechEnabled && !settings.muted
        let sound = settings.soundEnabled && !settings.muted

        let cues: [SoundCue]
        switch settings.mode {
        case .walk: cues = handleWalk(obstacle: obstacle, speak: speak, sound: sound)
        case .explore: cues = handleExplore(obstacle: obstacle, speak: speak, sound: sound)
        case .find: cues = handleFind(speak: speak, sound: sound)
        case .point: cues = handlePoint(sound: sound)
        }
        soundscape.update(cues: cues, volume: settings.volume, ducked: speech.isSpeaking,
                          directionBoost: settings.directionBoost, headphones: route.isHeadphones)

        // Haptics follow obstacles in the modes where you're moving around.
        let hapticObstacle = (settings.mode == .walk || settings.mode == .explore) ? obstacle : nil
        haptics.update(proximity: settings.hapticsEnabled ? hapticObstacle.map { proximity($0.distance, range) } : nil)
    }

    /// Walk: silence while the path is clear. Sonar tick only for what's in your path, spoken warnings
    /// when it's close, a hint about which side is clearer, and only people/animals/vehicles named.
    private func handleWalk(obstacle: Obstacle?, speak: Bool, sound: Bool) -> [SoundCue] {
        let range = settings.range
        if speak {
            let movers = objectsInRange.filter { [.person, .animal, .vehicle].contains($0.category) }
            speech.update(objects: movers, obstacle: obstacle, range: range, announceNew: settings.announceNewObjects)
            speech.suggestDetour(sectors: snapshot.sectors, range: range)
        }
        guard sound, let obstacle else { return [] }
        // Ignore the far half of the range: only speak up once something is worth reacting to.
        let p = proximity(obstacle.distance, range)
        guard p > 0.4 else { return [] }
        return [obstacleCue(obstacle, p)]
    }

    /// Explore: the original "tell me everything" behavior.
    private func handleExplore(obstacle: Obstacle?, speak: Bool, sound: Bool) -> [SoundCue] {
        let range = settings.range
        let inRange = objectsInRange
        if speak {
            speech.update(objects: inRange, obstacle: obstacle, range: range, announceNew: settings.announceNewObjects)
        }
        guard sound else { return [] }
        var cues: [SoundCue] = []
        // Only the single nearest recognized object gets a tone, to keep things calm.
        let nearestObject = inRange.first { $0.distance != nil }
        // Skip the sonar tick when it would just duplicate the nearest object's tone.
        let duplicatesObject = obstacle.map { o in
            nearestObject.map { abs(($0.distance ?? 99) - o.distance) < 0.35 && abs($0.azimuth - o.azimuth) < 0.3 } ?? false
        } ?? false
        if settings.soundMode.includesObstacles, let obstacle,
           !(duplicatesObject && settings.soundMode.includesObjects) {
            cues.append(obstacleCue(obstacle, proximity(obstacle.distance, range)))
        }
        if settings.soundMode.includesObjects, let object = nearestObject, let d = object.distance {
            let p = proximity(d, range)
            cues.append(SoundCue(
                key: "object-\(object.id)",
                earcon: .object(object.category),
                direction: object.direction,
                proximity: p,
                interval: 2.0 - 1.3 * Double(p)
            ))
        }
        return cues
    }

    /// Find: one homing beacon for the chosen kind of object, at any distance. Nothing else.
    private func handleFind(speak: Bool, sound: Bool) -> [SoundCue] {
        let target = findTarget
        if speak { speech.updateFind(target: target, label: settings.findTarget) }
        guard sound, let target, let d = target.distance else { return [] }
        // Scale over 5 m regardless of the range setting: you want to hear it from across the room.
        let p = max(0, min(1, 1 - d / 5))
        return [SoundCue(
            key: "find-\(target.id)",
            earcon: .object(target.category),
            direction: target.direction,
            proximity: max(0.5, p),
            interval: 1.1 - 0.85 * Double(p)
        )]
    }

    /// Point: a virtual cane. A tick straight ahead whose rate and pitch follow the crosshair distance.
    private func handlePoint(sound: Bool) -> [SoundCue] {
        guard sound, let d = snapshot.centerDistance, d <= settings.range else { return [] }
        let p = proximity(d, settings.range)
        return [SoundCue(
            key: "point",
            earcon: .obstacle(level: min(3, Int(p * 4))),
            direction: SIMD3(0, 0, -1),
            proximity: 0.4 + 0.6 * p,
            interval: 0.8 - 0.65 * Double(p)
        )]
    }

    private func obstacleCue(_ obstacle: Obstacle, _ p: Float) -> SoundCue {
        SoundCue(
            key: "obstacle",
            earcon: .obstacle(level: min(3, Int(p * 4))),
            direction: obstacle.direction,
            proximity: p,
            interval: 1.2 - 1.0 * Double(pow(p, 1.3)) // 1.2 s far … 0.2 s touching
        )
    }

    private func proximity(_ distance: Float, _ range: Float) -> Float {
        max(0, min(1, 1 - distance / max(range, 0.1)))
    }
}

/// The main on-screen readout: one line of what matters most in the current mode.
struct Readout {
    var title: String
    var detail: String
    var distance: Float?
    var azimuth: Float?
    var icon: String
}
