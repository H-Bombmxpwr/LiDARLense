import AVFoundation

/// Short synthesized sounds. Each object family gets its own timbre so you can tell a person from a
/// chair without speech; obstacles get a sonar-style tick that rises in pitch as they get closer.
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

    func makeBuffer() -> AVAudioPCMBuffer? {
        switch self {
        case .gap:
            // Two soft sine partials a fifth apart, gentle attack: a "this way" chime.
            return Self.synthesize(duration: 0.35) { t in
                let env = min(1, t / 0.03) * exp(-t * 9)
                return 0.8 * env * (sin(2 * .pi * 1_047 * t) + 0.6 * sin(2 * .pi * 1_568 * t))
            }

        case .drop:
            // Falling two-note square-ish alarm: high then low, unmistakable.
            return Self.synthesize(duration: 0.36) { t in
                let f: Double = t < 0.16 ? 880 : 440
                let local = t < 0.16 ? t : t - 0.18
                guard local >= 0 else { return 0 }
                let env = min(1, local / 0.005) * exp(-local * 10)
                let w = 2 * .pi * f * local
                return env * (sin(w) + 0.33 * sin(3 * w) + 0.2 * sin(5 * w))
            }

        case .obstacle(let level):
            let pitches: [Double] = [520, 700, 940, 1250]
            return Self.synthesize(duration: 0.07) { t in
                let f = pitches[max(0, min(3, level))]
                let env = exp(-t * 55)
                // Hollow "tok": fundamental plus a soft octave and a click transient.
                return env * (sin(2 * .pi * f * t) + 0.35 * sin(4 * .pi * f * t)) + (t < 0.002 ? 0.4 : 0)
            }

        case .object(let category):
            switch category {
            case .person:
                // Two-note rising chime.
                return Self.synthesize(duration: 0.28) { t in
                    let f: Double = t < 0.12 ? 523 : 784
                    let local = t < 0.12 ? t : t - 0.12
                    return Self.bell(f, local, decay: 14)
                }
            case .seating:
                return Self.synthesize(duration: 0.22) { t in Self.marimba(392, t) }
            case .table:
                return Self.synthesize(duration: 0.25) { t in Self.marimba(294, t) }
            case .vehicle:
                // Low buzzy pulse — deliberately different from everything else.
                return Self.synthesize(duration: 0.3) { t in
                    let env = min(1, t / 0.01) * exp(-t * 8)
                    let f = 165.0
                    return env * 0.6 * (sin(2 * .pi * f * t) + 0.5 * sin(4 * .pi * f * t) + 0.33 * sin(6 * .pi * f * t))
                }
            case .animal:
                // Upward chirp.
                return Self.synthesize(duration: 0.14) { t in
                    let f = 900 + 2_400 * t
                    return exp(-t * 18) * sin(2 * .pi * f * t)
                }
            case .largeItem:
                return Self.synthesize(duration: 0.24) { t in Self.bell(440, t, decay: 12) }
            case .smallItem:
                return Self.synthesize(duration: 0.12) { t in 0.7 * Self.bell(1_175, t, decay: 30) }
            }
        }
    }

    // MARK: - Synthesis helpers

    private static func bell(_ f: Double, _ t: Double, decay: Double) -> Double {
        let env = min(1, t / 0.004) * exp(-t * decay)
        return env * (sin(2 * .pi * f * t) + 0.4 * sin(2 * .pi * f * 2.76 * t) * exp(-t * 20))
    }

    private static func marimba(_ f: Double, _ t: Double) -> Double {
        let env = min(1, t / 0.003) * exp(-t * 16)
        return env * (sin(2 * .pi * f * t) + 0.25 * sin(2 * .pi * f * 4 * t) * exp(-t * 40))
    }

    private static func synthesize(duration: Double, _ sample: (Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let fadeOut = 0.008
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let tail = min(1, (duration - t) / fadeOut) // avoid clicks at the end
            data[i] = Float(sample(t) * tail * 0.45)
        }
        return buffer
    }
}
