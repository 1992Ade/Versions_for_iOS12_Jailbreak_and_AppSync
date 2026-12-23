// Port of service/ViperService.kt + the transport of viper/ViperTransport.kt
// (ViPER4Android).
//
// Android drives the driver through AudioEffect sessions; here the driver is
// the in-process ViPERDSP fed by ViperAudioTap, so "sessions", global mode,
// excluded apps and the foreground notification have no equivalent. Device
// profiles, full-state pushes and the DDC / convolver side channels are kept.

import Foundation

enum BulkKind {
    case convolver
    case ddc
}

struct DriverStatus: Equatable {
    let enabled: Bool
    let sampleRate: Int
    let processedFrames: Int64
    let kernelId: Int
    let versionCode: Int
    let versionName: String
    let arch: String
}

final class ViperService {
    static let shared = ViperService()

    let repository = ViperRepository.shared
    private let bridge = viper_bridge_shared()
    private var audioOutputDetector: AudioOutputDetector?
    private var stateProvider: (() -> EffectState)?
    private var lastUiState: EffectState?
    private var bootMasterEnabled = false
    private var currentServiceDeviceId = ""
    private var bulkKeys = [BulkKind: String]()
    private var deviceObservers: [(AudioDevice) -> Void] = []

    private struct DecodedKernel {
        let samples: [Float]
        let totalFloats: Int
        let channelCount: Int
        let crc: Int32
    }

    private var decodedKernelCache = [String: DecodedKernel]()
    private var decodedKernelOrder = [String]()

    static var kernelDirectory: URL { ViperService.dataDirectory("Kernel") }
    static var ddcDirectory: URL { ViperService.dataDirectory("DDC") }

    private static func dataDirectory(_ name: String) -> URL {
        let fm = FileManager.default
        let dir = ViperPlatform.appSupport.appendingPathComponent("ViPER/\(name)", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var masterEnabled: Bool {
        stateProvider?().masterEnable ?? lastUiState?.masterEnable ?? bootMasterEnabled
    }

    private init() {}

    // MARK: Pre-amp / system-wide mode (iOS additions)

    static let prefPreGainDb = "pregain_db"
    static let prefSystemMode = "system_mode"
    static let defaultPreGainDb: Float = -6.0

    /// Input gain before ViPER, giving its effects the headroom Android gets
    /// from applying the stream volume first.
    private(set) var preGainDb: Float = ViperService.defaultPreGainDb
    /// When on, the in-app tap is bypassed and the jailbreak tweak processes
    /// the whole system mix in mediaserverd instead.
    private(set) var systemMode = false

    /// Commands captured instead of being sent to the local bridge.
    private var recording: [(Int32, [UInt8])]?
    private var publishWork: DispatchWorkItem?
    private var linkGeneration = UInt32(UInt32(Date().timeIntervalSince1970) & 0xFFFFFF)
    private let linkQueue = DispatchQueue(label: "viper.link")

    static var linkDirectory: URL { ViperPlatform.linkDirectory }

    func setPreGain(_ db: Float) {
        preGainDb = db
        repository.setFloatPreference(Self.prefPreGainDb, db)
        if masterEnabled { setParam(Int(VIPER_PARAM_PREGAIN_DB), .float(db)) }
    }

    func setSystemMode(_ on: Bool) {
        // iOS 12 build: no system-wide tweak, the in-app engine always runs.
        guard on != systemMode, !ViperPlatform.isStandalone, !on else { return }
        systemMode = on
        repository.setBooleanPreference(Self.prefSystemMode, on)
        FileLogger.i("Service", "System-wide mode \(on ? "on" : "off")")
        bulkKeys.removeAll()
        if on {
            viper_bridge_set_enabled(bridge, false)
            publishNow()
        } else {
            publishNow() // tells the tweak to stand down
            applyState(currentDeviceState(), masterEnabled)
        }
    }

    /// Asks the tweak to write its audio-unit report, then refreshes the link.
    func requestProbe() {
        viper_link_post_changed(true)
    }

    private var publishAllPending = false

    private func schedulePublish(allDevices: Bool = false) {
        publishWork?.cancel()
        publishAllPending = publishAllPending || allDevices
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let all = self.publishAllPending
            self.publishAllPending = false
            self.publishNow(allDevices: all)
        }
        publishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func record(_ body: () -> Void) -> [(Int32, [UInt8])] {
        recording = []
        body()
        let out = recording ?? []
        recording = nil
        return out
    }

    /// Commands the tweak replays for one device's settings.
    private func linkCommands(for state: EffectState, on: Bool) -> (cmds: [(Int32, [UInt8])], kernel: String) {
        let saved = bulkKeys
        defer { bulkKeys = saved }
        let kernel = on && state.convolver.enable ? state.convolver.kernelFile : ""
        let cmds = record {
            setParam(Int(VIPER_PARAM_ENABLE), .bool(on))
            guard on else { return }
            // Pre-amp is for the in-app engine only: the tweak processes
            // before the system volume, like Android, so it needs no headroom.
            setParam(Int(VIPER_PARAM_PREGAIN_DB), .float(0))
            setParam(Int(VIPER_LINK_TARGET_MODE),
                     .int(repository.getIntPreference(ViperRepository.prefSystemTarget, Int(VIPER_TARGET_AUTO))))
            setParam(ViperParams.paramSetFullParams, .bytes(ViperParamsSerializer.toByteArray(state)))
            if state.ddc.enable && !state.ddc.device.isEmpty { applyDdcDevice(state.ddc.device, force: true) }
            setParam(Int(VIPER_LINK_KERNEL), .bytes(Array(Self.kernelFileName(kernel).utf8)))
        }
        return (cmds, kernel)
    }

    /// Same naming as the SpringBoard relay (Tweak.mm): hex of the UTF-8 id.
    static func hexName(_ s: String) -> String { s.utf8.map { String(format: "%02x", $0) }.joined() }
    static func deviceFileName(_ id: String) -> String { "d_" + hexName(id) + ".cmd" }
    static func kernelFileName(_ kernel: String) -> String { kernel.isEmpty ? "" : "k_" + hexName(kernel) + ".cmd" }

    /// Writes the command files the tweak uses: one per known output device
    /// (so it can follow headphone/speaker changes while the app is closed),
    /// a default for unknown devices, and one per convolver kernel in use.
    private func publishNow(allDevices: Bool = true) {
        publishWork?.cancel()
        publishWork = nil
        let on = systemMode && masterEnabled
        let base = loadEffectStateFromPrefs(repository)
        var files: [(String, [(Int32, [UInt8])])] = []
        var kernels = Set<String>()

        let current = linkCommands(for: currentDeviceState(), on: on)
        files.append((Self.deviceFileName(currentDevice.id), current.cmds))
        kernels.insert(current.kernel)
        if allDevices {
            let def = linkCommands(for: base, on: on)
            files.append((Self.deviceFileName(""), def.cmds))
            kernels.insert(def.kernel)
            for dev in repository.getAllDeviceSettings() where dev.deviceId != currentDevice.id {
                let st = deserializeEffectPrefs(parseJsonObject(dev.settingsJson), base)
                let c = linkCommands(for: st, on: on)
                files.append((Self.deviceFileName(dev.deviceId), c.cmds))
                kernels.insert(c.kernel)
            }
        }
        kernels.remove("")
        let dir = Self.linkDirectory
        var kernelFiles: [(String, [(Int32, [UInt8])], UInt32)] = []
        for k in kernels where !FileManager.default.fileExists(atPath: dir.appendingPathComponent(Self.kernelFileName(k)).path) {
            let saved = bulkKeys
            let cmds = record { applyConvolverKernel(k, force: true) }
            bulkKeys = saved
            kernelFiles.append((Self.kernelFileName(k), cmds, Self.stableGeneration(k)))
        }
        linkGeneration = (linkGeneration + 1) & 0xFFFFFF
        let gen = linkGeneration
        let snapshot = SettingsSync.makeSnapshot(service: self, liveState: currentDeviceState(),
                                                 deviceId: currentDevice.id)
        linkQueue.async {
            do {
                if let snapshot = snapshot {
                    try snapshot.write(to: dir.appendingPathComponent(SettingsSync.ownFile), options: .atomic)
                }
                for (name, cmds, kgen) in kernelFiles {
                    try Self.encodeCommands(cmds, kgen).write(to: dir.appendingPathComponent(name), options: .atomic)
                }
                for (name, cmds) in files {
                    try Self.encodeCommands(cmds, gen).write(to: dir.appendingPathComponent(name), options: .atomic)
                }
                viper_link_post_changed(false)
            } catch {
                FileLogger.e("Service", "System link write failed", error)
            }
        }
    }

    /// Kernel files keep a generation derived from their name, so the tweak
    /// only re-streams a kernel when the selected one changes.
    private static func stableGeneration(_ s: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for b in s.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return (h & 0xFFFFFF) | 1
    }

    private static func encodeCommands(_ cmds: [(Int32, [UInt8])], _ generation: UInt32) -> Data {
        var out = [UInt8]()
        out.appendLE(UInt32(VIPER_CMD_MAGIC))
        out.appendLE(generation)
        for (param, payload) in cmds {
            out.appendLE(param)
            out.appendLE(UInt32(payload.count))
            out.append(contentsOf: payload)
        }
        return Data(out)
    }

    private var lastTweakCounter = -1
    private var lastTweakTick = Date()

    /// Generation numbers the tweak reports as loaded (nil: tweak not running).
    func readTweakStatus() -> TweakStatus? {
        var alive: UInt64 = 0
        guard viper_link_read_alive(&alive), alive >> 48 != 0 else { return nil }
        var status: UInt64 = 0
        _ = viper_link_read_status(&status)
        // The tweak bumps a counter 4x per second: if it stops moving, the
        // state is a leftover from a tweak that is no longer running.
        let counter = Int((status >> 16) & 0xFF)
        let now = Date()
        if counter != lastTweakCounter { lastTweakCounter = counter; lastTweakTick = now }
        if now.timeIntervalSince(lastTweakTick) > 2 { return nil }
        var provider: UInt64 = 0
        _ = viper_link_read_provider(&provider)
        return TweakStatus(
            provider: Int(provider),
            version: Int(alive >> 48),
            loadedGeneration: UInt32((alive >> 24) & 0xFFFFFF),
            expectedGeneration: linkGeneration,
            sampleRate: Int(status >> 32),
            flags: Int((status >> 24) & 0xFF),
            counter: Int((status >> 16) & 0xFF),
            peakInDb: Self.peak(UInt8((status >> 8) & 0xFF)),
            peakOutDb: Self.peak(UInt8(status & 0xFF))
        )
    }

    private static func peak(_ code: UInt8) -> Float? { code == 255 ? nil : -Float(code) / 2 }

    func readProbeReport() -> String {
        (try? String(contentsOf: Self.linkDirectory.appendingPathComponent("probe.txt"), encoding: .utf8)) ?? ""
    }

    /// onCreate + ACTION_START
    func start() {
        guard audioOutputDetector == nil else { return }
        FileLogger.i("Service", "Service created")
        bootMasterEnabled = repository.getBooleanPreference(ViperRepository.prefMasterEnable)
        preGainDb = repository.getFloatPreference(Self.prefPreGainDb, Self.defaultPreGainDb)
        // iOS 12 build: in-app engine only, no system-wide tweak.
        systemMode = false
        startAudioOutputMonitor()
    }

    func setStateProvider(_ provider: @escaping () -> EffectState) {
        stateProvider = provider
    }

    // MARK: Transport

    func setParam(_ param: Int, _ value: ParamValue) {
        let payload = ViperParamPayload.encode(value)
        if recording != nil {
            recording?.append((Int32(truncatingIfNeeded: param), payload))
            return
        }
        if systemMode {
            schedulePublish()
            return
        }
        let rc = payload.withUnsafeBufferPointer {
            viper_bridge_set_param(bridge, Int32(param), $0.baseAddress, $0.count)
        }
        if rc != 0 { FileLogger.w("Transport", "set param \(param) failed: \(rc)") }
    }

    private func pushFullState(_ state: EffectState, forceBulk: Bool = false) {
        setParam(Int(VIPER_PARAM_PREGAIN_DB), .float(preGainDb))
        setParam(ViperParams.paramSetFullParams, .bytes(ViperParamsSerializer.toByteArray(state)))
        let hasDdc = state.ddc.enable && !state.ddc.device.isEmpty
        let hasKernel = state.convolver.enable && !state.convolver.kernelFile.isEmpty
        if hasDdc { applyDdcDevice(state.ddc.device, force: forceBulk) }
        if hasKernel { applyConvolverKernel(state.convolver.kernelFile, force: forceBulk) }
    }

    private func shouldStream(_ kind: BulkKind, _ key: String, _ force: Bool) -> Bool {
        force || bulkKeys[kind] != key
    }

    private func markStreamed(_ kind: BulkKind, _ key: String) {
        bulkKeys[kind] = key
    }

    // MARK: State

    private func applyState(_ state: EffectState, _ masterOn: Bool) {
        if systemMode {
            viper_bridge_set_enabled(bridge, false)
            schedulePublish(allDevices: true)
            return
        }
        if !masterOn {
            viper_bridge_set_enabled(bridge, false)
            return
        }
        let wasEnabled = viper_bridge_is_enabled(bridge)
        viper_bridge_set_enabled(bridge, true)
        pushFullState(state, forceBulk: !wasEnabled)
    }

    private func startAudioOutputMonitor() {
        let detector = AudioOutputDetector()
        audioOutputDetector = detector
        let handle: (AudioDevice) -> Void = { [weak self] device in
            guard let self = self else { return }
            if device.id != self.currentServiceDeviceId {
                FileLogger.i(
                    "Service",
                    "Device changed: \(self.currentServiceDeviceId) -> \(device.id) (\(device.name))"
                )
                self.currentServiceDeviceId = device.id
                self.lastUiState = nil
                self.reapplyForDevice(device)
            }
            self.deviceObservers.forEach { $0(device) }
        }
        detector.onChange = handle
        // Combine delivered the current value on the next main-queue turn.
        DispatchQueue.main.async { handle(detector.activeDevice) }
    }

    /// Called on the main queue with the current output device, then on every
    /// change (replaces the Combine publisher).
    func observeActiveDevice(_ block: @escaping (AudioDevice) -> Void) {
        deviceObservers.append(block)
        DispatchQueue.main.async { [weak self] in block(self?.currentDevice ?? .defaultSpeaker) }
    }

    var currentDevice: AudioDevice { audioOutputDetector?.activeDevice ?? .defaultSpeaker }

    private func reapplyForDevice(_ device: AudioDevice) {
        let state: EffectState
        if let saved = repository.getDeviceSettings(device.id) {
            FileLogger.i("Service", "Loading device settings from DB for \(device.id)")
            let baseState = loadEffectStateFromPrefs(repository)
            state = deserializeEffectPrefs(parseJsonObject(saved.settingsJson), baseState)
            repository.updateDeviceLastConnected(device.id)
        } else {
            FileLogger.i("Service", "No DB entry for \(device.id), using DataStore defaults")
            let s = loadEffectStateFromPrefs(repository)
            repository.saveDeviceSettings(DeviceSettings(
                deviceId: device.id,
                deviceName: device.name,
                isHeadphone: device.isHeadphone,
                settingsJson: jsonString(serializeEffectPrefs(s))
            ))
            state = s
        }
        lastUiState = state
        applyState(state, masterEnabled)
    }

    private func currentDeviceState() -> EffectState {
        if let state = stateProvider?(), state.activeDeviceId == currentServiceDeviceId { return state }
        if let s = lastUiState { return s }
        let device = currentDevice
        let baseState = loadEffectStateFromPrefs(repository)
        guard let saved = repository.getDeviceSettings(device.id) else { return baseState }
        return deserializeEffectPrefs(parseJsonObject(saved.settingsJson), baseState)
    }

    /// ACTION_TOGGLE_MASTER
    func toggleMaster(_ enabled: Bool) {
        bootMasterEnabled = enabled
        let state = currentDeviceState()
        stateProvider = nil
        lastUiState = state
        applyState(state, enabled)
    }

    func dispatchFullState(_ state: EffectState) {
        lastUiState = state
        applyState(state, masterEnabled)
    }

    // MARK: DDC / Convolver

    func parseVdc(_ file: URL) -> ([[Float]], [[Float]])? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            FileLogger.e("Service", "Failed to parse DDC: \(file.lastPathComponent)")
            return nil
        }
        var coeffs44100: [Float]?
        var coeffs48000: [Float]?
        func parse(_ s: Substring) -> [Float]? {
            var out = [Float]()
            for part in s.split(separator: ",") {
                guard let v = Float(part.trimmingCharacters(in: .whitespaces)) else { return nil }
                out.append(v)
            }
            return out
        }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("SR_44100:") {
                coeffs44100 = parse(trimmed.dropFirst("SR_44100:".count))
            } else if trimmed.hasPrefix("SR_48000:") {
                coeffs48000 = parse(trimmed.dropFirst("SR_48000:".count))
            }
        }
        guard let a = coeffs44100, let b = coeffs48000, !a.isEmpty, a.count == b.count, a.count % 5 == 0 else {
            FileLogger.w(
                "Service",
                "DDC coefficient parse failure: \(file.lastPathComponent) 44100=\(coeffs44100?.count ?? -1) 48000=\(coeffs48000?.count ?? -1)"
            )
            return nil
        }
        let chunk: ([Float]) -> [[Float]] = { arr in
            stride(from: 0, to: arr.count, by: 5).map { Array(arr[$0..<$0 + 5]) }
        }
        return (chunk(a), chunk(b))
    }

    func applyConvolverKernel(_ fileName: String, force: Bool = false) {
        guard shouldStream(.convolver, fileName, force) else { return }
        if fileName.isEmpty {
            setParam(ViperParams.paramConvolverPrepareBuffer, .ints([0, 0, 1]))
            return
        }
        let src = Self.kernelDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: src.path) else {
            FileLogger.w("Service", "Kernel file missing: \(fileName)")
            return
        }
        do {
            let decoded: DecodedKernel
            if let cached = decodedKernelCache[src.path] {
                decoded = cached
                decodedKernelOrder.removeAll { $0 == src.path }
                decodedKernelOrder.append(src.path)
            } else {
                let d = try WavDecoder.decode(Data(contentsOf: src))
                FileLogger.i("Service", "Kernel decoded: \(fileName) samples=\(d.samples.count) ch=\(d.channels)")
                var raw = [UInt8]()
                raw.reserveCapacity(d.samples.count * 4)
                for f in d.samples { raw.appendLE(f.bitPattern) }
                let crc = crc32(raw)
                decoded = DecodedKernel(samples: d.samples, totalFloats: d.samples.count,
                                        channelCount: d.channels, crc: Int32(bitPattern: crc))
                decodedKernelCache[src.path] = decoded
                decodedKernelOrder.append(src.path)
                while decodedKernelOrder.count > 3 {
                    decodedKernelCache.removeValue(forKey: decodedKernelOrder.removeFirst())
                }
            }
            setParam(ViperParams.paramConvolverPrepareBuffer,
                     .ints([decoded.totalFloats, decoded.channelCount, 0]))
            let maxFloatsPerChunk = 2046
            var offset = 0
            var chunkIndex = 0
            while offset < decoded.totalFloats {
                let n = min(decoded.totalFloats - offset, maxFloatsPerChunk)
                setParam(ViperParams.paramConvolverSetBuffer, .floats(Array(decoded.samples[offset..<offset + n])))
                offset += n
                chunkIndex += 1
            }
            let kernelId = javaStringHashCode(fileName)
            setParam(ViperParams.paramConvolverCommitBuffer,
                     .ints([decoded.totalFloats, Int(decoded.crc), kernelId]))
            FileLogger.i(
                "Service",
                "Kernel streamed: \(fileName) chunks=\(chunkIndex) crc=0x\(String(UInt32(bitPattern: decoded.crc), radix: 16))"
            )
            markStreamed(.convolver, fileName)
        } catch {
            FileLogger.e("Service", "Failed to stream kernel: \(fileName)", error)
        }
    }

    func applyDdcDevice(_ name: String, force: Bool = false) {
        guard shouldStream(.ddc, name, force) else { return }
        if name.isEmpty {
            setParam(ViperParams.paramDdcCoefficients, .floats([]))
            return
        }
        let file = Self.ddcDirectory.appendingPathComponent("\(name).vdc")
        guard FileManager.default.fileExists(atPath: file.path) else {
            FileLogger.w("Service", "DDC file missing: \(name)")
            return
        }
        guard let (sec44100, sec48000) = parseVdc(file) else { return }
        let coeffs = sec44100.flatMap { $0 } + sec48000.flatMap { $0 }
        setParam(ViperParams.paramDdcCoefficients, .floats(coeffs))
        markStreamed(.ddc, name)
    }

    // MARK: Status

    func probeDriverStatus() -> DriverStatus? {
        func getInt32(_ p: Int32) -> Int32 {
            var v: Int32 = 0
            _ = viper_bridge_get_param(bridge, p, &v, MemoryLayout<Int32>.size)
            return v
        }
        var frames: UInt64 = 0
        _ = viper_bridge_get_param(bridge, Int32(VIPER_GET_PROCESSED_FRAMES), &frames, 8)
        var sr: UInt32 = 0
        _ = viper_bridge_get_param(bridge, Int32(VIPER_GET_SAMPLING_RATE), &sr, 4)
        var kernel: UInt32 = 0
        _ = viper_bridge_get_param(bridge, Int32(VIPER_GET_CONVOLUTION_KERNEL_ID), &kernel, 4)
        func getString(_ p: Int32) -> String {
            var buf = [UInt8](repeating: 0, count: 64)
            let n = viper_bridge_get_param(bridge, p, &buf, buf.count)
            return n > 0 ? String(decoding: buf[0..<Int(n)], as: UTF8.self) : ""
        }
        return DriverStatus(
            enabled: getInt32(Int32(VIPER_GET_ENABLED)) != 0,
            sampleRate: Int(sr),
            processedFrames: Int64(frames),
            kernelId: Int(Int32(bitPattern: kernel)),
            versionCode: Int(getInt32(Int32(VIPER_GET_DRIVER_VERSION_CODE))),
            versionName: getString(Int32(VIPER_GET_DRIVER_VERSION_NAME)),
            arch: getString(Int32(VIPER_GET_ARCHITECTURE))
        )
    }
}

// MARK: - Settings sync between ViPER Player and ViPER4iOS
//
// Each app writes a snapshot of its settings (sync.json) next to its command
// files on every change; the SpringBoard relay copies each app's snapshot to
// the other as peer.json and gives mediaserverd the most recent one. When an
// app starts or comes back to the foreground it takes the peer's settings if
// they are newer than its own, so both apps show what the tweak is playing.

enum SettingsSync {
    static let ownFile = "sync.json"
    static let peerFile = "peer.json"
    static let prefLastSync = "sync_last_saved_at"

    static func makeSnapshot(service: ViperService, liveState: EffectState, deviceId: String) -> Data? {
        let repo = service.repository
        let now = currentTimeMillis()
        repo.setLongPreference(prefLastSync, now)
        var devices: [[String: Any]] = []
        for d in repo.getAllDeviceSettings() {
            let json = d.deviceId == deviceId ? jsonString(serializeEffectPrefs(liveState)) : d.settingsJson
            devices.append(["id": d.deviceId, "name": d.deviceName, "headphone": d.isHeadphone, "settings": json])
        }
        let obj: [String: Any] = [
            "savedAt": now,
            "master": repo.getBooleanPreference(ViperRepository.prefMasterEnable),
            "target": repo.getIntPreference(ViperRepository.prefSystemTarget, Int(VIPER_TARGET_AUTO)),
            "base": serializeEffectPrefs(liveState),
            "devices": devices,
        ]
        return try? JSONSerialization.data(withJSONObject: obj)
    }

    /// Imports the other app's settings if they are newer. Returns true when
    /// something was imported.
    @discardableResult
    static func importPeerIfNewer(_ repo: ViperRepository) -> Bool {
        let url = ViperPlatform.linkDirectory.appendingPathComponent(peerFile)
        guard let data = try? Data(contentsOf: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let savedAt = (obj["savedAt"] as? NSNumber)?.int64Value,
              savedAt > repo.getLongPreference(prefLastSync, 0) else { return false }
        if let base = obj["base"] as? [String: Any] {
            saveEffectPrefs(repo, deserializeEffectPrefs(base, loadEffectStateFromPrefs(repo)))
        }
        for d in (obj["devices"] as? [[String: Any]]) ?? [] {
            guard let id = d["id"] as? String, let json = d["settings"] as? String else { continue }
            let existing = repo.getDeviceSettings(id)
            repo.saveDeviceSettings(DeviceSettings(
                deviceId: id,
                deviceName: existing?.deviceName ?? (d["name"] as? String ?? id),
                isHeadphone: d["headphone"] as? Bool ?? existing?.isHeadphone ?? false,
                settingsJson: json
            ))
        }
        if let master = obj["master"] as? Bool { repo.setBooleanPreference(ViperRepository.prefMasterEnable, master) }
        if let target = (obj["target"] as? NSNumber)?.intValue {
            repo.setIntPreference(ViperRepository.prefSystemTarget, target)
        }
        repo.setLongPreference(prefLastSync, savedAt)
        FileLogger.i("Sync", "Imported settings from the other ViPER app (\(savedAt))")
        return true
    }
}

struct TweakStatus {
    let provider: Int
    let version: Int
    let loadedGeneration: UInt32
    let expectedGeneration: UInt32
    let sampleRate: Int
    let flags: Int
    let counter: Int
    let peakInDb: Float?
    let peakOutDb: Float?

    var processing: Bool { flags & Int(VIPER_STATUS_PROCESSING) != 0 }
    var hooked: Bool { flags & Int(VIPER_STATUS_HOOKED) != 0 }
    var unsupported: Bool { flags & Int(VIPER_STATUS_UNSUPPORTED) != 0 }
    var settingsReceived: Bool { loadedGeneration == expectedGeneration }
}

// MARK: - Helpers shared with the view model

/// java.util.zip.CRC32
private let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
    var c = UInt32(i)
    for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
    return c
}

func crc32(_ bytes: [UInt8]) -> UInt32 {
    var crc: UInt32 = 0xFFFFFFFF
    for b in bytes { crc = crcTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
    return crc ^ 0xFFFFFFFF
}

/// java.lang.String.hashCode()
func javaStringHashCode(_ s: String) -> Int {
    var h: Int32 = 0
    for unit in s.utf16 { h = h &* 31 &+ Int32(unit) }
    return Int(h)
}

func parseJsonObject(_ s: String) -> [String: Any] {
    guard let data = s.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return obj
}

func jsonString(_ obj: [String: Any], pretty: Bool = false) -> String {
    let opts: JSONSerialization.WritingOptions = pretty ? [.prettyPrinted, .sortedKeys] : []
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: opts) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
}
