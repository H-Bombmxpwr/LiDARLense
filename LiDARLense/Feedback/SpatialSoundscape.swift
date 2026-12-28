import AVFoundation
import QuartzCore
import simd

/// A repeating, positioned sound. The closer the thing, the faster and louder it repeats.
struct SoundCue {
    /// Stable identity so a cue keeps its rhythm between updates (e.g. "obstacle", "object-12").
    var key: String
    var earcon: Earcon
    /// Direction in listener space (x right, y up, -z ahead).
    var direction: SIMD3<Float>
    /// 0 = at the edge of the selected range, 1 = touching.
    var proximity: Float
    var interval: TimeInterval
}

/// Renders `SoundCue`s as head-related (HRTF) spatial audio, so with headphones each sound comes from
/// the direction of the thing it represents.
///
/// Uses a fixed pool of player voices wired into an `AVAudioEnvironmentNode` once, instead of
/// attaching/detaching nodes per sound (which glitches and leaks).
final class SpatialSoundscape {
    private let engine = AVAudioEngine()
    private let environment = AVAudioEnvironmentNode()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var buffers: [Earcon: AVAudioPCMBuffer] = [:]

    private let queue = DispatchQueue(label: "lidarlense.soundscape", qos: .userInteractive)
    private var timer: DispatchSourceTimer?

    // queue-only state
    private var cues: [String: SoundCue] = [:]
    private var lastFired: [String: TimeInterval] = [:]
    private var lastAnyFired: TimeInterval = 0
    /// Different cues never start closer together than this; they take turns instead of colliding.
    private let minimumSpacing: TimeInterval = 0.14
    private var volume: Float = 0.8
    private var duck: Float = 1
    private var directionBoost: Float = 1.8
    private var headphones = true
    private var running = false
    private var previewGeneration = 0

    init() {
        for earcon in Earcon.all {
            buffers[earcon] = earcon.makeBuffer()
        }
        engine.attach(environment)
        for _ in 0..<8 {
            let voice = AVAudioPlayerNode()
            engine.attach(voice)
            voices.append(voice)
        }
        connectGraph()

        // No distance attenuation from the engine: loudness is controlled explicitly from proximity.
        environment.distanceAttenuationParameters.distanceAttenuationModel = .linear
        environment.distanceAttenuationParameters.rolloffFactor = 0
        // A touch of room reverb helps sounds feel "outside the head" without smearing direction.
        environment.reverbParameters.enable = true
        environment.reverbParameters.loadFactoryReverbPreset(.smallRoom)
        environment.reverbParameters.level = -12

        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.async { self?.restartAfterConfigurationChange() }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            self?.queue.async { self?.restartAfterConfigurationChange() }
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Public API (any thread)

    func start() {
        queue.async { [self] in
            guard !running else { return }
            Self.configureSession()
            running = true
            startEngine()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(15), leeway: .milliseconds(4))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async { [self] in
            running = false
            timer?.cancel()
            timer = nil
            cues.removeAll()
            voices.forEach { $0.stop() }
            engine.stop()
        }
    }

    func update(cues newCues: [SoundCue], volume: Float, ducked: Bool, directionBoost: Float, headphones: Bool) {
        queue.async { [self] in
            self.volume = volume
            self.duck = ducked ? 0.3 : 1
            self.directionBoost = directionBoost
            if headphones != self.headphones {
                self.headphones = headphones
                applyRenderingMode()
            }
            var next: [String: SoundCue] = [:]
            for cue in newCues { next[cue.key] = cue }
            cues = next
            lastFired = lastFired.filter { next[$0.key] != nil }
        }
    }

    /// Plays one cue right now, regardless of its rhythm (e.g. a confirmation tap).
    /// Works when not scanning too (e.g. the sound guide in Settings): the engine is started just
    /// for the sample and shut down again shortly after.
    func playOnce(_ earcon: Earcon, direction: SIMD3<Float> = SIMD3(0, 0, -1), proximity: Float = 0.8, volume: Float? = nil) {
        queue.async { [self] in
            if let volume { self.volume = volume }
            if !engine.isRunning {
                Self.configureSession()
                engine.prepare()
                do { try engine.start() } catch {
                    print("LiDARLense: audio engine failed to start for preview: \(error)")
                    return
                }
            }
            play(SoundCue(key: "once", earcon: earcon, direction: direction, proximity: proximity, interval: 1))
            previewGeneration += 1
            let generation = previewGeneration
            queue.asyncAfter(deadline: .now() + 1.5) { [self] in
                // Only stop if scanning didn't start meanwhile and no newer preview is playing.
                guard !running, generation == previewGeneration else { return }
                voices.forEach { $0.stop() }
                engine.stop()
            }
        }
    }

    // MARK: - Engine

    static func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // Playback keeps working with the ringer switch on silent. Mixing lets VoiceOver and
            // other audio continue underneath the navigation sounds.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            print("LiDARLense: audio session error: \(error)")
        }
    }

    private func connectGraph() {
        let hardware = engine.outputNode.outputFormat(forBus: 0)
        let sampleRate = hardware.sampleRate > 0 ? hardware.sampleRate : Earcon.sampleRate
        let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
        engine.connect(environment, to: engine.mainMixerNode, format: stereo)
        for voice in voices {
            // Sources must be mono to be spatialized.
            engine.connect(voice, to: environment, format: Earcon.format)
        }
        applyRenderingMode()
    }

    private func applyRenderingMode() {
        environment.outputType = headphones ? .headphones : .builtInSpeakers
        for voice in voices {
            voice.renderingAlgorithm = headphones ? .HRTFHQ : .equalPowerPanning
            voice.reverbBlend = 0.12
        }
    }

    private func startEngine() {
        guard running, !engine.isRunning else { return }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            print("LiDARLense: audio engine failed to start: \(error)")
        }
    }

    private func restartAfterConfigurationChange() {
        guard running else { return }
        engine.stop()
        connectGraph()
        Self.configureSession()
        startEngine()
    }

    // MARK: - Scheduling (queue)

    private func tick() {
        guard running, engine.isRunning else { return }
        let now = CACurrentMediaTime()
        guard cues.count < 2 || now - lastAnyFired >= minimumSpacing else { return }
        // One cue per tick, the most overdue first.
        func overdue(_ cue: SoundCue) -> TimeInterval { now - (lastFired[cue.key] ?? 0) - cue.interval }
        guard let cue = cues.values.max(by: { overdue($0) < overdue($1) }), overdue(cue) >= 0 else { return }
        lastFired[cue.key] = now
        lastAnyFired = now
        play(cue)
    }

    private func play(_ cue: SoundCue) {
        guard engine.isRunning, let buffer = buffers[cue.earcon] else { return }
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count

        // Exaggerate left/right: the camera only sees about ±30°, which is a subtle difference in
        // the ears. Boosting it makes "slightly left" clearly audible.
        let d = cue.direction
        let azimuth = max(-1.45, min(1.45, atan2(d.x, -d.z) * directionBoost))
        let elevation = max(-0.6, min(0.6, atan2(d.y, (d.x * d.x + d.z * d.z).squareRoot()) * 0.6))
        let radius: Float = 1.5
        voice.position = AVAudio3DPoint(
            x: radius * sin(azimuth) * cos(elevation),
            y: radius * sin(elevation),
            z: -radius * cos(azimuth) * cos(elevation)
        )
        // Speech pushes everything into the background except the drop alarm.
        voice.volume = volume * (cue.earcon == .drop ? 1 : duck) * (0.35 + 0.65 * max(0, min(1, cue.proximity)))
        voice.stop()
        voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
        voice.play()
    }
}
