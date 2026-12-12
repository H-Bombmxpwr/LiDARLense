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
    private var lastAnnouncement: TimeInterval = 0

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
    }

    /// Called for every perception update with objects already filtered to the selected range.
    func update(objects: [TrackedObject], obstacle: Obstacle?, range: Float, announceNew: Bool) {
        let now = CACurrentMediaTime()
        let presentIDs = Set(objects.map(\.id))
        announced = announced.filter { presentIDs.contains($0.key) }
        recentLabels = recentLabels.filter { now - $0.value < 15 }

        // 1. Urgent: something is about to be walked into.
        let dangerDistance = max(0.5, min(0.8, range * 0.3))
        if let obstacle, obstacle.distance < dangerDistance, now - lastWarning > 5 {
            lastWarning = now
            let what = objects.first { abs(($0.distance ?? 99) - obstacle.distance) < 0.3 && abs($0.azimuth - obstacle.azimuth) < 0.25 }
            let name = what.map { $0.label.capitalized } ?? "Obstacle"
            speak("\(name) very close, \(Direction.word(obstacle.azimuth)). \(Units.spoken(obstacle.distance, unit)).", interrupt: true)
            return
        }

        guard announceNew, !synthesizer.isSpeaking, now - lastAnnouncement > 2.5 else { return }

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
        if interrupt, synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .word)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * rate)
        // Respect the user's VoiceOver voice and rate when VoiceOver is on.
        utterance.prefersAssistiveTechnologySettings = true
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        isSpeaking = true
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        isSpeaking = synthesizer.isSpeaking
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        isSpeaking = synthesizer.isSpeaking
    }
}
