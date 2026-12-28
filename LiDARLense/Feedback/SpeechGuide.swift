import AVFoundation
import UIKit

/// Spoken announcements: new objects as they come into range, urgent "very close" warnings, and an
/// on-demand description of everything in view. Main thread only.
final class SpeechGuide: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private(set) var isSpeaking = false

    /// Track IDs we have announced, and the distance band they were in at the time.
    private var announced: [Int: Int] = [:]
    /// Recently announced labels, so a flickering track doesn't get re-announced under a new ID.
    private var recentLabels: [String: TimeInterval] = [:]
    private var lastWarning: TimeInterval = 0
    /// How close the obstacle was when last warned about; nil once it's no longer close.
    private var warnedDistance: Float?
    private var lastAnnouncement: TimeInterval = 0
    private var lastDetour: TimeInterval = 0
    private var lastDrop: TimeInterval = 0
    /// Find mode: whether the target is currently in view, and whether "within reach" was said.
    private var targetVisible = false
    private var targetReached = false
    private var targetLostAt: TimeInterval?
    private var pending: AVSpeechUtterance?

    var rate: Float = 1
    var unit: DistanceUnit = .meters

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    func reset() {
        announced.removeAll()
        recentLabels.removeAll()
        warnedDistance = nil
        targetVisible = false
        targetReached = false
        targetLostAt = nil
    }

    /// Called for every perception update with objects already filtered to the selected range.
    func update(objects: [TrackedObject], obstacle: Obstacle?, range: Float, announceNew: Bool) {
        let now = CACurrentMediaTime()
        let presentIDs = Set(objects.map(\.id))
        announced = announced.filter { presentIDs.contains($0.key) }
        recentLabels = recentLabels.filter { now - $0.value < 15 }

        // 1. Urgent: something is about to be walked into.
        let dangerDistance = max(0.5, min(0.8, range * 0.3))
        // Said once on approach, again if it gets clearly closer; standing next to a wall doesn't nag.
        if (obstacle?.distance ?? .infinity) > dangerDistance + 0.3 { warnedDistance = nil }
        let gotCloser = (obstacle?.distance ?? .infinity) < (warnedDistance ?? .infinity) - 0.25
        if let obstacle, obstacle.distance < dangerDistance,
           (gotCloser && now - lastWarning > 2.5) || now - lastWarning > 15 {
            lastWarning = now
            warnedDistance = obstacle.distance
            let what = objects.first { abs(($0.distance ?? 99) - obstacle.distance) < 0.3 && abs($0.azimuth - obstacle.azimuth) < 0.25 }
            let name = what.map { $0.label.capitalized } ?? "Obstacle"
            speak("\(name) very close, \(Direction.word(obstacle.azimuth)). \(Units.spoken(obstacle.distance, unit)).", interrupt: true)
            return
        }

        guard announceNew, !synthesizer.isSpeaking, now - lastAnnouncement > 3.5 else { return }

        // 2. New object in range, or a known one that just moved into the "close" band.
        func band(_ d: Float) -> Int { d < range * 0.35 ? 0 : 1 }
        let candidate = objects.first { object in
            guard let d = object.distance else { return false }
            if let previous = announced[object.id] {
                return band(d) < previous
            }
            return recentLabels[object.label] == nil
        }
        guard let object = candidate, let distance = object.distance else { return }

        announced[object.id] = band(distance)
        recentLabels[object.label] = now
        lastAnnouncement = now
        speak("\(object.label.capitalized), \(Units.spoken(distance, unit)), \(Direction.word(object.azimuth)).", interrupt: false)
    }

    /// Walk mode: when the path straight ahead is blocked but a side is open, say which side.
    /// `sectors` are nearest distances left → right (nil = clear).
    func suggestDetour(sectors: [Float?], range: Float) {
        let now = CACurrentMediaTime()
        guard sectors.count == 5, now - lastDetour > 6, now - lastWarning > 2, !synthesizer.isSpeaking else { return }
        let blockedAt = range * 0.5
        func open(_ d: Float?) -> Bool { (d ?? .infinity) > range * 0.85 }
        guard let ahead = sectors[2], ahead < blockedAt else { return }
        let leftOpen = open(sectors[0]) && open(sectors[1])
        let rightOpen = open(sectors[3]) && open(sectors[4])
        let advice: String
        switch (leftOpen, rightOpen) {
        case (true, true): advice = "Blocked ahead. Open on both sides."
        case (true, false): advice = "Blocked ahead. Clearer to the left."
        case (false, true): advice = "Blocked ahead. Clearer to the right."
        case (false, false): return
        }
        lastDetour = now
        speak(advice, interrupt: false)
    }

    /// Find mode: announces when the target comes into view, when it's within reach, and when it's lost.
    func updateFind(target: TrackedObject?, label: String, memoryHint: () -> String?) {
        let now = CACurrentMediaTime()
        guard let target, let d = target.distance else {
            if targetVisible {
                if let lost = targetLostAt {
                    if now - lost > 2.5 {
                        targetVisible = false
                        targetReached = false
                        targetLostAt = nil
                        speak(["Lost the \(label).", memoryHint()].compactMap { $0 }.joined(separator: " "), interrupt: false)
                    }
                } else {
                    targetLostAt = now
                }
            }
            return
        }
        targetLostAt = nil
        if !targetVisible {
            targetVisible = true
            speak("\(label.capitalized), \(Units.spoken(d, unit)), \(Direction.word(target.azimuth)).", interrupt: true)
        } else if !targetReached, d < 0.7 {
            targetReached = true
            speak("\(label.capitalized) within reach, \(Direction.word(target.azimuth)).", interrupt: true)
        } else if targetReached, d > 1.2 {
            targetReached = false
        }
    }

    /// Find mode Describe: where the target is, or that it isn't in view.
    func describeTarget(_ target: TrackedObject?, label: String, memoryHint: String?) {
        if let target, let d = target.distance {
            speak("\(label.capitalized), \(Units.spoken(d, unit)), \(Direction.word(target.azimuth)).", interrupt: true)
        } else if let memoryHint {
            speak("No \(label) in view. \(memoryHint)", interrupt: true)
        } else {
            speak("No \(label) seen yet. Turn slowly.", interrupt: true)
        }
    }

    /// Walk/Explore: the floor drops away ahead. Throttled; interrupts anything else.
    func warnDrop(distance: Float) {
        let now = CACurrentMediaTime()
        guard now - lastDrop > 6 else { return }
        lastDrop = now
        lastWarning = now
        speak("Drop ahead, \(Units.spoken(distance, unit)).", interrupt: true)
    }

    /// Point mode Describe: what the crosshair is on (if recognized) and how far.
    func describePoint(name: String?, distance: Float?) {
        if let d = distance {
            speak([name?.capitalized, "\(Units.spoken(d, unit))."].compactMap { $0 }.joined(separator: ", "), interrupt: true)
        } else {
            speak("Nothing measured. Try pointing at something closer.", interrupt: true)
        }
    }

    /// Reads out the whole scene, nearest first.
    func describe(objects: [TrackedObject], centerDistance: Float?, obstacle: Obstacle?, range: Float) {
        var parts: [String] = []
        if let center = centerDistance {
            parts.append("Straight ahead, \(Units.spoken(center, unit)).")
        }
        let inRange = objects.filter { ($0.distance ?? .infinity) <= range }
        if inRange.isEmpty {
            if let obstacle {
                parts.append("Nearest obstacle \(Units.spoken(obstacle.distance, unit)), \(Direction.word(obstacle.azimuth)).")
            } else {
                parts.append("Nothing within \(Units.spoken(range, unit)).")
            }
        } else {
            for object in inRange.prefix(5) {
                guard let d = object.distance else { continue }
                parts.append("\(object.label.capitalized), \(Units.spoken(d, unit)), \(Direction.word(object.azimuth)).")
                announced[object.id] = 1
            }
            let farther = objects.count - inRange.count
            if farther > 0 {
                parts.append("\(farther) more beyond \(Units.spoken(range, unit)).")
            }
        }
        speak(parts.joined(separator: " "), interrupt: true)
    }

    func speak(_ text: String, interrupt: Bool) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * rate)
        // Respect the user's VoiceOver voice and rate when VoiceOver is on.
        utterance.prefersAssistiveTechnologySettings = true

        // Stopping is asynchronous: an utterance queued right after `stopSpeaking` can be thrown away
        // with the one being cancelled (this is what made Describe silently do nothing while another
        // announcement was playing). So hold it until the cancel has actually happened.
        if interrupt, synthesizer.isSpeaking || pending != nil {
            pending = utterance
            if !synthesizer.stopSpeaking(at: .immediate) { flushPending() }
            return
        }
        if pending != nil {
            // An interrupting line is waiting; don't sneak in ahead of it.
            return
        }
        synthesizer.speak(utterance)
    }

    func stop() {
        pending = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func flushPending() {
        guard let next = pending else { return }
        pending = nil
        synthesizer.speak(next)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        isSpeaking = true
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        isSpeaking = synthesizer.isSpeaking
        DispatchQueue.main.async { [weak self] in self?.flushPending() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        // Let the synthesizer finish tearing down its queue before handing it the next line.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSpeaking = self.synthesizer.isSpeaking
            self.flushPending()
        }
    }
}
