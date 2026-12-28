import AVFoundation

/// Short synthesized sounds. Each object family gets its own timbre so you can tell a person from a
/// chair without speech; obstacles get a soft tap that rises in pitch as they get closer.
enum Earcon: Hashable {
    /// 0 = far … 3 = very close
    case obstacle(level: Int)
    case object(ObjectCategory)
    /// Walk mode: "the way through is over here". Soft, airy, clearly not a warning.
    case gap
    /// The floor drops away ahead (stairs down, curb, ledge). Falling two-tone alarm.
    case drop

    static let sampleRate: Double = 44_100
    static let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!

    static var all: [Earcon] {
        (0...3).map { .obstacle(level: $0) } + ObjectCategory.allCases.map { .object($0) } + [.gap, .drop]
    }

    /// Everything is tuned to one C major pentatonic scale with soft mallet and bell voices, so sounds
    /// that overlap blend. The drop alarm is deliberately outside the scale and harsher.
    func makeBuffer() -> AVAudioPCMBuffer? {
        switch self {
        case .gap:
            // Airy open fifth with a slow attack: "this way".
            return Self.synthesize(duration: 0.6, gain: 0.32) { t in
                let env = min(1, t / 0.05) * exp(-t * 6)
                return env * (Self.sine(Note.g5, t) + 0.6 * Self.sine(Note.d6, t) + 0.15 * Self.sine(Note.g5 * 2, t))
            }

        case .drop:
            // Falling tritone with hard edges: unmistakable.
            return Self.synthesize(duration: 0.4, gain: 0.6) { t in
                let second = t >= 0.18
                let local = second ? t - 0.18 : t
                let f: Double = second ? 622 : 880
                let env = min(1, local / 0.004) * exp(-local * 9)
                return env * (Self.sine(f, local) + 0.4 * Self.sine(3 * f, local) + 0.25 * Self.sine(5 * f, local))
            }

        case .obstacle(let level):
            // Woodblock-like tap climbing the scale as things get closer.
            let pitch = [Note.c5, Note.e5, Note.g5, Note.c6][max(0, min(3, level))]
            return Self.synthesize(duration: 0.16, gain: 0.42) { t in Self.mallet(pitch, t, decay: 30) }

        case .object(let category):
            switch category {
            case .person:
                // Two rising bells, like a friendly "hel-lo".
                return Self.synthesize(duration: 0.5, gain: 0.4) { t in
                    Self.bell(Note.g4, t, decay: 12) + (t >= 0.13 ? Self.bell(Note.c5, t - 0.13, decay: 9) : 0)
                }
            case .seating:
                return Self.synthesize(duration: 0.35, gain: 0.42) { t in Self.mallet(Note.e4, t, decay: 12) }
            case .table:
                return Self.synthesize(duration: 0.4, gain: 0.45) { t in Self.mallet(Note.c4, t, decay: 10) }
            case .vehicle:
                // Two low, reedy pulses. Rich in overtones so small speakers can still play it.
                return Self.synthesize(duration: 0.42, gain: 0.45) { t in
                    let local = t < 0.2 ? t : t - 0.2
                    let env = min(1, local / 0.012) * exp(-local * 11)
                    return env * (1...5).reduce(0) { $0 + Self.sine(Note.c3 * Double($1), local) / Double($1) }
                }
            case .animal:
                // Two quick high notes, like a chirp.
                return Self.synthesize(duration: 0.26, gain: 0.34) { t in
                    Self.mallet(Note.a5, t, decay: 28) + (t >= 0.08 ? Self.mallet(Note.c6, t - 0.08, decay: 22) : 0)
                }
            case .largeItem:
                return Self.synthesize(duration: 0.45, gain: 0.38) { t in Self.bell(Note.a4, t, decay: 9) }
            case .smallItem:
                return Self.synthesize(duration: 0.22, gain: 0.28) { t in Self.bell(Note.e6, t, decay: 20) }
            }
        }
    }

    // MARK: - Synthesis helpers

    private enum Note {
        static let c3 = 130.81, c4 = 261.63, e4 = 329.63, g4 = 392.0, a4 = 440.0
        static let c5 = 523.25, e5 = 659.26, g5 = 783.99, a5 = 880.0
        static let c6 = 1046.5, d6 = 1174.66, e6 = 1318.51
    }

    private static func sine(_ f: Double, _ t: Double) -> Double { sin(2 * .pi * f * t) }

    /// Warm bell: nearly harmonic partials, the upper ones fading first.
    private static func bell(_ f: Double, _ t: Double, decay: Double) -> Double {
        min(1, t / 0.006) * exp(-t * decay)
            * (sine(f, t) + 0.35 * sine(2 * f, t) * exp(-t * 10) + 0.12 * sine(3 * f, t) * exp(-t * 25))
    }

    /// Marimba-like strike. The brief high partial is what lets the ear place it left or right.
    private static func mallet(_ f: Double, _ t: Double, decay: Double) -> Double {
        min(1, t / 0.002) * exp(-t * decay)
            * (sine(f, t) + 0.3 * sine(4 * f, t) * exp(-t * 45) + 0.12 * sine(9.2 * f, t) * exp(-t * 120))
    }

    /// Renders a sound and scales its peak to `gain`, so no sound is accidentally louder than intended.
    private static func synthesize(duration: Double, gain: Float, _ sample: (Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let fadeOut = 0.03
        var peak: Float = 0.0001
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let tail = min(1, (duration - t) / fadeOut) // avoid clicks at the end
            data[i] = Float(sample(t) * tail)
            peak = max(peak, abs(data[i]))
        }
        for i in 0..<Int(frames) { data[i] *= gain / peak }
        return buffer
    }
}
