import AVFoundation
import AVKit
import Observation
import SwiftUI

/// Watches where audio is going. Spatial audio only works properly through headphones.
@Observable
final class AudioRouteMonitor {
    private(set) var outputName = "iPhone Speaker"
    private(set) var isHeadphones = false

    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        refresh()
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refresh() {
        let headphoneTypes: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        isHeadphones = outputs.contains { headphoneTypes.contains($0.portType) }
        outputName = outputs.first?.portName ?? "iPhone Speaker"
    }
}

/// The system audio output picker (AirPods, Bluetooth, speaker…) as a SwiftUI view.
struct RoutePickerButton: UIViewRepresentable {
    var tint: UIColor = .white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = tint
        picker.activeTintColor = tint
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        picker.tintColor = tint
        picker.activeTintColor = tint
    }
}
