// Port of audio/AudioDevice.kt + audio/AudioOutputDetector.kt (ViPER4Android).
// Android AudioDeviceCallback → AVAudioSession route-change notifications.

import AVFoundation

struct AudioDevice: Equatable {
    static let idSpeaker = "speaker"
    static let idWired = "wired_headphone"
    static let idCarPlay = "carplay"

    static let defaultSpeaker = AudioDevice(id: idSpeaker, name: "Speaker", type: "", isHeadphone: false)

    let id: String
    let name: String
    let type: String
    let isHeadphone: Bool
}

final class AudioOutputDetector {
    // iOS 12 build: no Combine; onChange is called on the main queue.
    private(set) var activeDevice: AudioDevice {
        didSet { if activeDevice != oldValue { onChange?(activeDevice) } }
    }
    var onChange: ((AudioDevice) -> Void)?

    private var observer: NSObjectProtocol?

    private static let headphoneTypes: Set<AVAudioSession.Port> =
        [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]

    private static let btTypes: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
    private static let autoTypes: Set<AVAudioSession.Port> = [.carAudio]

    init() {
        let initial = Self.detectActiveDevice()
        activeDevice = initial
        FileLogger.i(
            "AudioOutput",
            "Output init: headphone=\(initial.isHeadphone ? "connected" : "disconnected") device=\(initial.name)"
        )
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            guard reason == .newDeviceAvailable || reason == .oldDeviceUnavailable || reason == .override
                || reason == .routeConfigurationChange || reason == .categoryChange else { return }
            let device = Self.detectActiveDevice()
            let added = reason == .newDeviceAvailable
            FileLogger.i(
                "AudioOutput",
                "Output device \(added ? "added" : "removed"): headphone=\(device.isHeadphone ? "connected" : "disconnected") device=\(device.name)"
            )
            if self?.activeDevice != device { self?.activeDevice = device }
        }
    }

    func stop() {
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
    }

    deinit { stop() }

    private static func detectActiveDevice() -> AudioDevice {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        for dev in outputs {
            FileLogger.d(
                "AudioOutput",
                "  output: type=\(dev.portType.rawValue) name=\(dev.portName) uid=\(dev.uid)"
            )
        }

        if let car = outputs.first(where: { autoTypes.contains($0.portType) }) {
            return AudioDevice(id: AudioDevice.idCarPlay, name: "CarPlay", type: car.portType.rawValue, isHeadphone: false)
        }

        if let headphone = outputs.first(where: { headphoneTypes.contains($0.portType) }) {
            let productName = headphone.portName.trimmingCharacters(in: .whitespaces).isEmpty
                ? nil : headphone.portName
            if btTypes.contains(headphone.portType) {
                let address = headphone.uid.isEmpty ? "bt_\(headphone.portName)" : headphone.uid
                return AudioDevice(id: address, name: productName ?? getTypeName(headphone.portType),
                                   type: headphone.portType.rawValue, isHeadphone: true)
            } else if headphone.portType == .usbAudio {
                let address = headphone.uid.isEmpty ? "usb_\(headphone.portName)" : headphone.uid
                return AudioDevice(id: address, name: productName ?? "USB Audio",
                                   type: headphone.portType.rawValue, isHeadphone: true)
            } else {
                return AudioDevice(id: AudioDevice.idWired, name: productName ?? "Wired Headphone",
                                   type: headphone.portType.rawValue, isHeadphone: true)
            }
        }
        return .defaultSpeaker
    }

    private static func getTypeName(_ type: AVAudioSession.Port) -> String {
        switch type {
        case .bluetoothA2DP: return "Bluetooth A2DP"
        case .bluetoothHFP: return "Bluetooth HFP"
        case .bluetoothLE: return "BLE Headset"
        default: return "Bluetooth"
        }
    }
}
