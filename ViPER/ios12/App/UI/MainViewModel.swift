// Port of ui/screens/main/MainViewModel.kt (ViPER4Android).
//
// Dropped (no iOS equivalent): service binding, update checker / APK install,
// excluded apps, global mode, AIDL mode, auto start, progress notifications.
// File imports come from UIDocumentPicker URLs instead of SAF Uris.
//
// iOS 12 build: no Combine (iOS 13). The former @Published properties call
// MainViewModel.changed(), which asks the UIKit screen to redraw (once per
// run loop); repository and output-device changes arrive through observers.
// No system-wide tweak: system mode stays off.

import Foundation

struct DriverStatusUi: Equatable {
    var installed = false
    var versionCode = -1
    var versionName = ""
    var architecture = ""
    var streaming = false
    var samplingRate = 0
}

final class MainViewModel {
    static let shared = MainViewModel()

    private static let persistDebounce: TimeInterval = 0.3

    var uiState = EffectState() { didSet { Self.changed() } }
    var presetList: [Preset] { repository.presets }
    var deviceSettingsList: [DeviceSettings] { repository.deviceSettings }
    private(set) var driverStatus = DriverStatusUi() { didSet { Self.changed() } }
    private(set) var vdcFileList: [String] = [] { didSet { Self.changed() } }
    private(set) var kernelFileList: [String] = [] { didSet { Self.changed() } }
    private(set) var debugModeEnabled = false { didSet { Self.changed() } }
    private(set) var preGainDb: Float = ViperService.defaultPreGainDb { didSet { Self.changed() } }
    private(set) var systemMode = false { didSet { Self.changed() } }
    private(set) var systemTarget = 0 { didSet { Self.changed() } }
    private(set) var tweakStatus: TweakStatus? { didSet { Self.changed() } }
    private(set) var probeReport = "" { didSet { Self.changed() } }

    // MARK: Change notification (replaces ObservableObject)

    /// Set by the screen: called once per run loop after any change.
    static var onChange: (() -> Void)?
    private static var changePending = false

    static func changed() {
        guard !changePending else { return }
        changePending = true
        DispatchQueue.main.async {
            changePending = false
            onChange?()
        }
    }

    private let repository = ViperRepository.shared
    private let service = ViperService.shared
    private var eqPresetsBandCount = 10
    private var lastMasterPref: Bool?
    private var persistWork = [String: DispatchWorkItem]()
    private var lastDriverFrames: Int64 = -1

    private init() {
        SettingsSync.importPeerIfNewer(ViperRepository.shared)
        service.start()
        DispatchQueue.main.async { [weak self] in self?.checkTweakPresence() }
        refreshFileLists()
        observeExternalMasterChanges()

        let initialDevice = service.currentDevice
        debugModeEnabled = repository.getBooleanPreference(ViperRepository.prefDebugMode)
        preGainDb = service.preGainDb
        systemMode = service.systemMode
        systemTarget = repository.getIntPreference(ViperRepository.prefSystemTarget, Int(VIPER_TARGET_AUTO))
        uiState = loadEffectStateFromPrefs(repository, uiState)
        let dbName = repository.getDeviceSettings(initialDevice.id)?.deviceName ?? initialDevice.name
        uiState.activeDeviceName = dbName
        uiState.activeDeviceId = initialDevice.id
        loadEqPresetsForBandCount(uiState.eq.bandCount)
        loadDsPresets()
        loadDeviceSettings(initialDevice)
        ensureDeviceEntry(initialDevice)
        service.setStateProvider { [weak self] in self?.uiState ?? EffectState() }
        queryDriverStatus()

        service.observeActiveDevice { [weak self] device in
            guard let self = self else { return }
            if device.id != self.uiState.activeDeviceId {
                let dbName2 = self.repository.getDeviceSettings(device.id)?.deviceName ?? device.name
                self.uiState.activeDeviceName = dbName2
                self.uiState.activeDeviceId = device.id
                self.loadDeviceSettings(device)
            }
            self.ensureDeviceEntry(device)
        }
    }

    /// Repository changes: master switch written elsewhere (removeDuplicates
    /// on the preference, as before), EQ and Dynamic system preset lists, and
    /// the preset / device lists shown by the dialogs.
    private func observeExternalMasterChanges() {
        lastMasterPref = repository.getBooleanPreference(ViperRepository.prefMasterEnable)
        ViperRepository.observe { [weak self] in
            guard let self = self else { return }
            let enabled = self.repository.getBooleanPreference(ViperRepository.prefMasterEnable)
            if enabled != self.lastMasterPref {
                self.lastMasterPref = enabled
                if self.uiState.masterEnable != enabled { self.uiState.masterEnable = enabled }
            }
            let eq = self.repository.eqPresetsAll.filter { $0.bandCount == self.eqPresetsBandCount }
            if eq != self.uiState.eq.presets { self.uiState.eq.presets = eq }
            if self.repository.dsPresets != self.uiState.dynamicSystem.presets {
                self.uiState.dynamicSystem.presets = self.repository.dsPresets
            }
            Self.changed()
        }
    }

    // MARK: - applyPref

    private func dispatch(_ pref: EffectPref, _ value: () -> ParamValue) {
        if pref.paramId != -1 && uiState.masterEnable && shouldDispatch(pref) {
            service.setParam(pref.paramId, value())
        }
    }

    private func schedulePersist(_ pref: EffectPref, _ write: @escaping () -> Void) {
        persistWork[pref.prefKey]?.cancel()
        let work = DispatchWorkItem(block: write)
        persistWork[pref.prefKey] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.persistDebounce, execute: work)
    }

    func applyPref(_ pref: BoolPref, _ value: Bool) {
        uiState = pref.set(uiState, value)
        dispatch(pref) { .bool(value) }
        schedulePersist(pref) { [repository] in repository.setBooleanPreference(pref.prefKey, value) }
    }

    func applyPref(_ pref: IntPref, _ value: Int) {
        uiState = pref.set(uiState, value)
        dispatch(pref) { .int(value) }
        schedulePersist(pref) { [repository] in repository.setIntPreference(pref.prefKey, value) }
    }

    func applyPref(_ pref: FloatPref, _ value: Float) {
        uiState = pref.set(uiState, value)
        dispatch(pref) { .float(value) }
        schedulePersist(pref) { [repository] in repository.setFloatPreference(pref.prefKey, value) }
    }

    func applyPref(_ pref: StringPref, _ value: String) {
        uiState = pref.set(uiState, value)
        schedulePersist(pref) { [repository] in repository.setStringPreference(pref.prefKey, value) }
    }

    func applyPref(_ pref: NullableLongPref, _ value: Int64?) {
        uiState = pref.set(uiState, value)
        schedulePersist(pref) { [repository] in
            repository.setIntPreference(pref.prefKey, value.map { Int($0) } ?? -1)
        }
    }

    func applyPref(_ pref: IntListPref, _ value: [Int]) {
        uiState = pref.set(uiState, value)
        schedulePersist(pref) { [repository] in
            repository.setStringPreference(pref.prefKey, value.map(String.init).joined(separator: ";"))
        }
    }

    func applyPref(_ pref: FloatListPref, _ value: [Float]) {
        uiState = pref.set(uiState, value)
        schedulePersist(pref) { [repository] in
            repository.setStringPreference(pref.prefKey, value.map { usFormat("%.4f", Double($0)) }.joined(separator: ";"))
        }
    }

    func applyPref(_ pref: BoolListPref, _ value: [Bool]) {
        uiState = pref.set(uiState, value)
        schedulePersist(pref) { [repository] in
            repository.setStringPreference(pref.prefKey, value.map { $0 ? "1" : "0" }.joined(separator: ";"))
        }
    }

    func applyPref(_ pref: DoubleListPref, _ value: [Double]) {
        uiState = pref.set(uiState, value)
        dispatch(pref) { .floats(pref.toFloatArray(value)) }
        schedulePersist(pref) { [repository] in
            repository.setStringPreference(pref.prefKey, value.map { usFormat("%.1f", $0) }.joined(separator: ";"))
        }
    }

    private func replaceAt<E>(_ list: [E], _ index: Int, _ value: E, _ pad: E, _ count: Int = 5) -> [E] {
        var mutable = list
        while mutable.count <= index { mutable.append(pad) }
        mutable[index] = value
        return mutable.count > count ? Array(mutable.prefix(count)) : mutable
    }

    func applyBandPref(_ pref: BoolListPref, _ band: Int, _ value: Bool, _ count: Int = 5) {
        applyPref(pref, replaceAt(pref.get(uiState), band, value, pref.padValue, count))
        ifMasterOn { service.setParam(pref.paramId, .bool(value, index: band)) }
    }

    func applyBandPref(_ pref: IntListPref, _ band: Int, _ value: Int, _ count: Int = 5) {
        applyPref(pref, replaceAt(pref.get(uiState), band, value, pref.padValue, count))
        ifMasterOn { service.setParam(pref.paramId, .int(value, index: band)) }
    }

    func applyBandPref(_ pref: FloatListPref, _ band: Int, _ value: Float, _ count: Int = 5) {
        applyPref(pref, replaceAt(pref.get(uiState), band, value, pref.padValue, count))
        ifMasterOn { service.setParam(pref.paramId, .float(value, index: band)) }
    }

    private func shouldDispatch(_ pref: EffectPref) -> Bool {
        guard let enablePref = ENABLE_PREF_BY_EFFECT_KEY[pref.effectKey] else { return true }
        if pref === enablePref { return true }
        return enablePref.get(uiState)
    }

    private func ifMasterOn(_ block: () -> Void) {
        if uiState.masterEnable { block() }
    }

    // MARK: - Presets lists

    private func loadEqPresetsForBandCount(_ bandCount: Int) {
        eqPresetsBandCount = bandCount
        uiState.eq.presets = repository.eqPresetsAll.filter { $0.bandCount == bandCount }
    }

    private func loadDsPresets() {
        uiState.dynamicSystem.presets = repository.dsPresets
    }

    func dispatchFullState() {
        service.dispatchFullState(uiState)
    }

    /// Takes the other ViPER app's settings when they are newer (ViPER Player
    /// and ViPER4iOS share the tweak), then reloads the screen from them.
    /// ViPER Player only: if system mode is on but the tweak is gone (package
    /// removed), go back to the player's own engine instead of staying silent.
    func checkTweakPresence() {
        guard !ViperPlatform.isStandalone, systemMode else { return }
        _ = service.readTweakStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self, self.systemMode, self.service.readTweakStatus() == nil else { return }
            FileLogger.w("ViewModel", "Tweak not running: system mode off, player engine back on")
            self.setSystemMode(false)
        }
    }

    func syncFromPeer() {
        guard SettingsSync.importPeerIfNewer(repository) else { return }
        var state = loadEffectStateFromPrefs(repository, EffectState())
        state.activeDeviceId = uiState.activeDeviceId
        state.activeDeviceName = uiState.activeDeviceName
        state.masterEnable = repository.getBooleanPreference(ViperRepository.prefMasterEnable)
        if let saved = repository.getDeviceSettings(state.activeDeviceId) {
            state = deserializeEffectPrefs(parseJsonObject(saved.settingsJson), state)
        }
        uiState = state
        systemTarget = repository.getIntPreference(ViperRepository.prefSystemTarget, Int(VIPER_TARGET_AUTO))
        loadEqPresetsForBandCount(uiState.eq.bandCount)
        dispatchFullState()
    }

    func setMasterEnabled(_ enabled: Bool) {
        FileLogger.i("ViewModel", "Master: \(enabled ? "ON" : "OFF")")
        applyPref(Effects.masterEnable, enabled)
        repository.setBooleanPreference(ViperRepository.prefMasterEnable, enabled)
        dispatchFullState()
    }

    // MARK: - DDC / Convolver

    func setConvolverKernel(_ fileName: String) {
        FileLogger.i("ViewModel", "Convolver kernel: \(fileName)")
        applyPref(Effects.convolver.kernelFile, fileName)
        if !uiState.convolver.enable { return }
        applyConvolverKernel(fileName)
    }

    private func applyConvolverKernel(_ fileName: String) {
        if !uiState.convolver.enable { return }
        ifMasterOn { service.applyConvolverKernel(fileName, force: true) }
    }

    func setDdcDevice(_ name: String) {
        FileLogger.i("ViewModel", "DDC device: \(name)")
        applyPref(Effects.ddc.device, name)
        if !uiState.ddc.enable { return }
        applyDdcDevice(name)
    }

    private func applyDdcDevice(_ name: String) {
        if !uiState.ddc.enable { return }
        ifMasterOn { service.applyDdcDevice(name, force: true) }
    }

    // MARK: - Equalizer

    private func parseBands(_ s: String) -> [Double] {
        s.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.compactMap { Double($0) }
    }

    func setEqPreset(_ presetId: Int64) {
        guard let preset = repository.getEqPresetById(presetId) else { return }
        let bands = parseBands(preset.bands)
        applyPref(Effects.equalizer.presetId, presetId)
        applyPref(Effects.equalizer.bands, bands)
        uiState.eq.bandsMap[uiState.eq.bandCount] = bands
    }

    func setEqBands(_ bands: [Double]) {
        applyPref(Effects.equalizer.presetId, nil)
        applyPref(Effects.equalizer.bands, bands)
        uiState.eq.bandsMap[uiState.eq.bandCount] = bands
    }

    func setEqBandCount(_ count: Int) {
        let state = uiState
        let oldCount = state.eq.bandCount
        FileLogger.d("ViewModel", "EQ band count: \(oldCount) -> \(count)")
        var updatedMap = state.eq.bandsMap
        updatedMap[oldCount] = state.eq.bands
        let bands = updatedMap[count] ?? Array(repeating: 0.0, count: count)
        uiState.eq.bandCount = count
        uiState.eq.bands = bands
        uiState.eq.presetId = nil
        uiState.eq.bandsMap = updatedMap
        let joinDoubles: ([Double]) -> String = { $0.map { usFormat("%.1f", $0) }.joined(separator: ";") }
        repository.setStringPreference("eq_bands_\(oldCount)", joinDoubles(state.eq.bands))
        repository.setStringPreference("eq_bands_\(count)", joinDoubles(bands))
        repository.setIntPreference(Effects.equalizer.presetId.prefKey, -1)
        applyPref(Effects.equalizer.bandCount, count)
        applyPref(Effects.equalizer.bands, bands)
        loadEqPresetsForBandCount(count)
    }

    func addEqPreset(_ name: String) {
        let state = uiState
        let bandsStr = state.eq.bands.map { usFormat("%.1f", $0) }.joined(separator: ";")
        let id = repository.saveEqPreset(EqPreset(name: name, bandCount: state.eq.bandCount, bands: bandsStr))
        applyPref(Effects.equalizer.presetId, id)
    }

    func deleteEqPreset(_ presetId: Int64) {
        repository.deleteEqPresetById(presetId)
        if uiState.eq.presetId == presetId { applyPref(Effects.equalizer.presetId, nil) }
    }

    func resetEqBands() {
        setEqBands(Array(repeating: 0.0, count: uiState.eq.bandCount))
        applyPref(Effects.equalizer.presetId, nil)
    }

    // MARK: - Dynamic system

    func setDynamicSystemXLow(_ value: Int) {
        applyPref(Effects.dynamicSystem.presetId, nil)
        applyPref(Effects.dynamicSystem.xLow, value)
    }

    func setDynamicSystemXHigh(_ value: Int) {
        applyPref(Effects.dynamicSystem.presetId, nil)
        applyPref(Effects.dynamicSystem.xHigh, value)
    }

    func setDynamicSystemYLow(_ value: Int) {
        applyPref(Effects.dynamicSystem.presetId, nil)
        applyPref(Effects.dynamicSystem.yLow, value)
    }

    func setDynamicSystemYHigh(_ value: Int) {
        applyPref(Effects.dynamicSystem.presetId, nil)
        applyPref(Effects.dynamicSystem.yHigh, value)
    }

    func setDynamicSystemSideGainLow(_ value: Float) {
        applyPref(Effects.dynamicSystem.presetId, nil)
        applyPref(Effects.dynamicSystem.sideGainLow, value)
    }

    func setDynamicSystemSideGainHigh(_ value: Float) {
        applyPref(Effects.dynamicSystem.presetId, nil)
        applyPref(Effects.dynamicSystem.sideGainHigh, value)
    }

    func setDynamicSystemPreset(_ presetId: Int64) {
        guard let preset = repository.getDsPresetById(presetId) else { return }
        applyPref(Effects.dynamicSystem.presetId, presetId)
        applyPref(Effects.dynamicSystem.xLow, preset.xLow)
        applyPref(Effects.dynamicSystem.xHigh, preset.xHigh)
        applyPref(Effects.dynamicSystem.yLow, preset.yLow)
        applyPref(Effects.dynamicSystem.yHigh, preset.yHigh)
        applyPref(Effects.dynamicSystem.sideGainLow, preset.sideGainLow)
        applyPref(Effects.dynamicSystem.sideGainHigh, preset.sideGainHigh)
    }

    func addDynamicSystemPreset(_ name: String) {
        let v = uiState.dynamicSystem
        let id = repository.saveDsPreset(DsPreset(
            name: name, xLow: v.xLow, xHigh: v.xHigh, yLow: v.yLow, yHigh: v.yHigh,
            sideGainLow: v.sideGainLow, sideGainHigh: v.sideGainHigh
        ))
        applyPref(Effects.dynamicSystem.presetId, id)
    }

    func deleteDynamicSystemPreset(_ presetId: Int64) {
        repository.deleteDsPresetById(presetId)
        if uiState.dynamicSystem.presetId == presetId { applyPref(Effects.dynamicSystem.presetId, nil) }
    }

    func resetDynamicSystemCoefficients() {
        let ds = Effects.dynamicSystem
        applyPref(ds.presetId, nil)
        applyPref(ds.xLow, ds.xLow.defaultValue)
        applyPref(ds.xHigh, ds.xHigh.defaultValue)
        applyPref(ds.yLow, ds.yLow.defaultValue)
        applyPref(ds.yHigh, ds.yHigh.defaultValue)
        applyPref(ds.sideGainLow, ds.sideGainLow.defaultValue)
        applyPref(ds.sideGainHigh, ds.sideGainHigh.defaultValue)
    }

    // MARK: - Dynamic EQ

    func addDynamicEqBand() {
        let cur = uiState.dynamicEq
        if cur.bandCount >= 10 { return }
        let newCount = cur.bandCount + 1
        func resized<T>(_ list: [T], _ fill: T) -> [T] {
            (0..<newCount).map { $0 < list.count ? list[$0] : fill }
        }
        let newFreq = cur.bandCount == 0
            ? 1000
            : min((cur.freqs.indices.contains(cur.bandCount - 1) ? cur.freqs[cur.bandCount - 1] : 1000) * 2, 20000)
        let d = Effects.dynamicEq
        applyPref(d.freqs, resized(cur.freqs, newFreq))
        applyPref(d.qs, resized(cur.qs, 1.5))
        applyPref(d.gains, resized(cur.gains, 0.0))
        applyPref(d.thresholds, resized(cur.thresholds, -30.0))
        applyPref(d.attacks, resized(cur.attacks, 10.0))
        applyPref(d.releases, resized(cur.releases, 100.0))
        applyPref(d.filterTypes, resized(cur.filterTypes, 0))
        applyPref(d.bandCount, newCount)
    }

    func removeDynamicEqBand(_ index: Int) {
        let cur = uiState.dynamicEq
        if cur.bandCount <= 1 { return }
        if !(0..<cur.bandCount).contains(index) { return }
        let newCount = cur.bandCount - 1
        func removeBand<T>(_ list: [T]) -> [T] {
            Array(list.prefix(cur.bandCount)).enumerated().filter { $0.offset != index }.map { $0.element }
        }
        let d = Effects.dynamicEq
        applyPref(d.bandCount, newCount)
        applyPref(d.freqs, removeBand(cur.freqs))
        applyPref(d.qs, removeBand(cur.qs))
        applyPref(d.gains, removeBand(cur.gains))
        applyPref(d.thresholds, removeBand(cur.thresholds))
        applyPref(d.attacks, removeBand(cur.attacks))
        applyPref(d.releases, removeBand(cur.releases))
        applyPref(d.filterTypes, removeBand(cur.filterTypes))
    }

    // MARK: - Effect enables

    func setPlaybackGainControlEnabled(_ enabled: Bool) {
        let e = Effects.playbackGainControl
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.playbackGainControl
            applyPref(e.strength, v.strength)
            applyPref(e.maxGain, v.maxGain)
            applyPref(e.outputThreshold, v.outputThreshold)
        }
    }

    func setLufsEnabled(_ enabled: Bool) {
        let e = Effects.lufs
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.lufs
            applyPref(e.target, v.target)
            applyPref(e.maxGain, v.maxGain)
            applyPref(e.speed, v.speed)
        }
    }

    func setFetCompressorEnabled(_ enabled: Bool) {
        let e = Effects.fetCompressor
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.fetCompressor
            applyPref(e.threshold, v.threshold)
            applyPref(e.ratio, v.ratio)
            applyPref(e.kneeAuto, v.kneeAuto)
            applyPref(e.knee, v.knee)
            applyPref(e.kneeMulti, v.kneeMulti)
            applyPref(e.gainAuto, v.gainAuto)
            applyPref(e.gain, v.gain)
        }
    }

    func setMultibandCompressorEnabled(_ enabled: Bool) {
        let mbc = Effects.multibandCompressor
        applyPref(mbc.enable, enabled)
        guard enabled else { return }
        let count = 5
        for pref in [mbc.crossovers] {
            let values = pref.get(uiState)
            for band in 0..<count { applyBandPref(pref, band, values.indices.contains(band) ? values[band] : 0, count) }
        }
        let floatPrefs = [mbc.thresholds, mbc.ratios, mbc.gains, mbc.knees, mbc.kneeMultis, mbc.attacks,
                          mbc.maxAttacks, mbc.releases, mbc.maxReleases, mbc.crests, mbc.adapts]
        for pref in floatPrefs {
            let values = pref.get(uiState)
            for band in 0..<count { applyBandPref(pref, band, values.indices.contains(band) ? values[band] : 0, count) }
        }
        let boolPrefs = [mbc.bandEnables, mbc.kneeAutos, mbc.gainAutos, mbc.attackAutos, mbc.releaseAutos, mbc.noClips]
        for pref in boolPrefs {
            let values = pref.get(uiState)
            for band in 0..<count {
                applyBandPref(pref, band, values.indices.contains(band) ? values[band] : false, count)
            }
        }
    }

    func setDdcEnabled(_ enabled: Bool) {
        applyPref(Effects.ddc.enable, enabled)
        if enabled {
            let v = uiState.ddc
            applyPref(Effects.ddc.device, v.device)
            applyDdcDevice(v.device)
        }
    }

    func setSpectrumExtensionEnabled(_ enabled: Bool) {
        let e = Effects.spectrumExtension
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.spectrumExtension
            applyPref(e.strength, v.strength)
            applyPref(e.exciter, v.exciter)
        }
    }

    func setEqEnabled(_ enabled: Bool) {
        let e = Effects.equalizer
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.eq
            applyPref(e.bandCount, v.bandCount)
            applyPref(e.bands, v.bands)
        }
    }

    func setDynamicEqEnabled(_ enabled: Bool) {
        let d = Effects.dynamicEq
        applyPref(d.enable, enabled)
        guard enabled else { return }
        let count = uiState.dynamicEq.bandCount
        applyPref(d.bandCount, count)
        for pref in [d.freqs, d.filterTypes] {
            let values = pref.get(uiState)
            for band in 0..<count where band < values.count { applyBandPref(pref, band, values[band], count) }
        }
        for pref in [d.qs, d.gains, d.thresholds, d.attacks, d.releases] {
            let values = pref.get(uiState)
            for band in 0..<count where band < values.count { applyBandPref(pref, band, values[band], count) }
        }
    }

    func setConvolverEnabled(_ enabled: Bool) {
        let e = Effects.convolver
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.convolver
            applyPref(e.kernelFile, v.kernelFile)
            applyPref(e.crossChannel, v.crossChannel)
            applyConvolverKernel(v.kernelFile)
        }
    }

    func setFieldSurroundEnabled(_ enabled: Bool) {
        let e = Effects.fieldSurround
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.fieldSurround
            applyPref(e.widening, v.widening)
            applyPref(e.midImage, v.midImage)
            applyPref(e.depth, v.depth)
        }
    }

    func setDiffSurroundEnabled(_ enabled: Bool) {
        let e = Effects.diffSurround
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.diffSurround
            applyPref(e.delay, v.delay)
            applyPref(e.reverse, v.reverse)
            applyPref(e.wetDryMix, v.wetDryMix)
            applyPref(e.lpCutoff, v.lpCutoff)
        }
    }

    func setStereoImagerEnabled(_ enabled: Bool) {
        let e = Effects.stereoImager
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.stereoImager
            applyPref(e.lowWidth, v.lowWidth)
            applyPref(e.midWidth, v.midWidth)
            applyPref(e.highWidth, v.highWidth)
            applyPref(e.lowCrossover, v.lowCrossover)
            applyPref(e.highCrossover, v.highCrossover)
        }
    }

    func setHeadphoneSurroundEnabled(_ enabled: Bool) {
        applyPref(Effects.headphoneSurround.enable, enabled)
        if enabled { applyPref(Effects.headphoneSurround.quality, uiState.headphoneSurround.quality) }
    }

    func setReverbEnabled(_ enabled: Bool) {
        let e = Effects.reverb
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.reverb
            applyPref(e.roomSize, v.roomSize)
            applyPref(e.width, v.width)
            applyPref(e.damp, v.damp)
            applyPref(e.wet, v.wet)
            applyPref(e.dry, v.dry)
        }
    }

    func setDynamicSystemEnabled(_ enabled: Bool) {
        let e = Effects.dynamicSystem
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.dynamicSystem
            applyPref(e.strength, v.strength)
            applyPref(e.xLow, v.xLow)
            applyPref(e.xHigh, v.xHigh)
            applyPref(e.yLow, v.yLow)
            applyPref(e.yHigh, v.yHigh)
            applyPref(e.sideGainLow, v.sideGainLow)
            applyPref(e.sideGainHigh, v.sideGainHigh)
        }
    }

    func setTubeSimulatorEnabled(_ enabled: Bool) {
        let e = Effects.tubeSimulator
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.tubeSimulator
            applyPref(e.model, v.model)
            applyPref(e.drive, v.drive)
            applyPref(e.mix, v.mix)
        }
    }

    func setPsychoacousticBassEnabled(_ enabled: Bool) {
        let e = Effects.psychoacousticBass
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.psychoacousticBass
            applyPref(e.cutoff, v.cutoff)
            applyPref(e.intensity, v.intensity)
            applyPref(e.harmonicOrder, v.harmonicOrder)
            applyPref(e.originalLevel, v.originalLevel)
        }
    }

    func setBassEnabled(_ enabled: Bool) {
        let e = Effects.bass
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.bass
            applyPref(e.mode, v.mode)
            applyPref(e.frequency, v.frequency)
            applyPref(e.gain, v.gain)
            applyPref(e.antiPop, v.antiPop)
        }
    }

    func setBassMonoEnabled(_ enabled: Bool) {
        let e = Effects.bassMono
        applyPref(e.enable, enabled)
        if enabled {
            let v = uiState.bassMono
            applyPref(e.mode, v.mode)
            applyPref(e.frequency, v.frequency)
            applyPref(e.gain, v.gain)
            applyPref(e.antiPop, v.antiPop)
        }
    }

    func setClarityEnabled(_ enabled: Bool) {
        let e = Effects.clarity
        applyPref(e.enable, enabled)
        if enabled {
            applyPref(e.mode, uiState.clarity.mode)
            applyPref(e.gain, uiState.clarity.gain)
        }
    }

    func setCureEnabled(_ enabled: Bool) {
        applyPref(Effects.cure.enable, enabled)
        if enabled { applyPref(Effects.cure.crossfeedPreset, uiState.cure.crossfeedPreset) }
    }

    func setAnalogXEnabled(_ enabled: Bool) {
        applyPref(Effects.analogX.enable, enabled)
        if enabled { applyPref(Effects.analogX.mode, uiState.analogX.mode) }
    }

    func setSpeakerCorrectionEnabled(_ enabled: Bool) {
        applyPref(Effects.speakerCorrection.enable, enabled)
    }

    // MARK: - Devices

    private func ensureDeviceEntry(_ device: AudioDevice) {
        if repository.getDeviceSettings(device.id) == nil {
            repository.saveDeviceSettings(DeviceSettings(
                deviceId: device.id, deviceName: device.name, isHeadphone: device.isHeadphone,
                settingsJson: jsonString(serializeEffectPrefs(uiState))
            ))
        } else {
            repository.updateDeviceLastConnected(device.id)
        }
    }

    private func saveCurrentDeviceSettings() {
        let state = uiState
        guard !state.activeDeviceId.isEmpty else { return }
        let existing = repository.getDeviceSettings(state.activeDeviceId)
        repository.saveDeviceSettings(DeviceSettings(
            deviceId: state.activeDeviceId,
            deviceName: existing?.deviceName ?? state.activeDeviceName,
            isHeadphone: existing?.isHeadphone ?? false,
            settingsJson: jsonString(serializeEffectPrefs(state))
        ))
    }

    private func loadDeviceSettings(_ device: AudioDevice) {
        guard let saved = repository.getDeviceSettings(device.id) else { return }
        uiState = deserializeEffectPrefs(parseJsonObject(saved.settingsJson), uiState)
        saveEffectPrefs(repository, uiState)
        dispatchFullState()
    }

    func saveSettingsOnBackground() {
        saveCurrentDeviceSettings()
    }

    func renameDevice(_ deviceId: String, _ name: String) {
        repository.renameDevice(deviceId, name)
        if deviceId == uiState.activeDeviceId { uiState.activeDeviceName = name }
    }

    func deleteDeviceSettings(_ deviceId: String) {
        repository.deleteDeviceSettings(deviceId)
    }

    func saveDevicePreset(_ deviceId: String) {
        guard var existing = repository.getDeviceSettings(deviceId) else { return }
        existing.settingsJson = jsonString(serializeEffectPrefs(uiState))
        repository.saveDeviceSettings(existing)
    }

    func loadDevicePreset(_ deviceId: String) {
        guard let saved = repository.getDeviceSettings(deviceId) else { return }
        uiState = deserializeEffectPrefs(parseJsonObject(saved.settingsJson), uiState)
        saveEffectPrefs(repository, uiState)
        dispatchFullState()
    }

    // MARK: - Files

    static var presetDirectory: URL {
        let fm = FileManager.default
        let dir = ViperPlatform.appSupport.appendingPathComponent("ViPER/Preset", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func filterByExtension(_ urls: [URL], _ allowed: Set<String>) -> [URL] {
        urls.filter { allowed.contains($0.pathExtension.lowercased()) }
    }

    private func copyToDir(_ url: URL, _ destDir: URL) -> URL? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dest = destDir.appendingPathComponent(url.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: url, to: dest)
            return dest
        } catch {
            FileLogger.e("ViewModel", "Failed to copy file", error)
            return nil
        }
    }

    func importPresetFiles(_ urls: [URL], onResult: @escaping (Bool) -> Void) {
        let urls = filterByExtension(urls, ["json"])
        if urls.isEmpty { onResult(false); return }
        let baseState = uiState
        var count = 0
        var lastParsed: EffectState?
        for url in urls {
            guard let file = copyToDir(url, Self.presetDirectory),
                  let text = try? String(contentsOf: file, encoding: .utf8) else {
                FileLogger.e("ViewModel", "Failed to import preset from \(url.lastPathComponent)")
                continue
            }
            let obj = parseJsonObject(text)
            let parsed = deserializeEffectPrefs(obj, baseState)
            let name = (obj["name"] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
                ?? file.deletingPathExtension().lastPathComponent
            let createdAt = (obj["createdAt"] as? NSNumber)?.int64Value ?? currentTimeMillis()
            let effectOnlyJson = jsonString(serializeEffectPrefs(parsed))
            if (jsonDouble(obj["schemaVersion"]) ?? 0) < PRESET_SCHEMA_VERSION {
                try? effectOnlyJson.write(to: file, atomically: true, encoding: .utf8)
            }
            repository.savePreset(Preset(name: name, settingsJson: effectOnlyJson, createdAt: createdAt))
            count += 1
            lastParsed = parsed
        }
        if urls.count == 1, count == 1, let applied = lastParsed {
            uiState = applied
            saveEffectPrefs(repository, applied)
            dispatchFullState()
        }
        onResult(count > 0)
    }

    func importKernels(_ urls: [URL], onResult: @escaping (Bool) -> Void) {
        let urls = filterByExtension(urls, ["wav", "irs"])
        if urls.isEmpty { onResult(false); return }
        let count = urls.compactMap { copyToDir($0, ViperService.kernelDirectory) }.count
        if count > 0 { refreshFileLists() }
        onResult(count > 0)
    }

    func importVdcs(_ urls: [URL], onResult: @escaping (Bool) -> Void) {
        let urls = filterByExtension(urls, ["vdc"])
        if urls.isEmpty { onResult(false); return }
        let count = urls.compactMap { copyToDir($0, ViperService.ddcDirectory) }.count
        if count > 0 { refreshFileLists() }
        onResult(count > 0)
    }

    func refreshFileLists() {
        let fm = FileManager.default
        vdcFileList = ((try? fm.contentsOfDirectory(at: ViperService.ddcDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "vdc" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
        kernelFileList = ((try? fm.contentsOfDirectory(at: ViperService.kernelDirectory, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.lastPathComponent }
            .sorted()
    }

    @discardableResult
    func deleteVdcFile(_ name: String) -> Bool {
        let file = ViperService.ddcDirectory.appendingPathComponent("\(name).vdc")
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        do { try FileManager.default.removeItem(at: file) } catch {
            FileLogger.e("ViewModel", "Failed to delete VDC: \(name)", error)
            return false
        }
        if uiState.ddc.device == name {
            applyPref(Effects.ddc.device, "")
            if uiState.ddc.enable { applyDdcDevice("") }
        }
        refreshFileLists()
        return true
    }

    @discardableResult
    func deleteKernelFile(_ fileName: String) -> Bool {
        let file = ViperService.kernelDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        do { try FileManager.default.removeItem(at: file) } catch {
            FileLogger.e("ViewModel", "Failed to delete kernel: \(fileName)", error)
            return false
        }
        if uiState.convolver.kernelFile == fileName {
            applyPref(Effects.convolver.kernelFile, "")
            if uiState.convolver.enable { applyConvolverKernel("") }
        }
        refreshFileLists()
        return true
    }

    // MARK: - Presets

    func savePreset(_ name: String) {
        let createdAt = currentTimeMillis()
        let roomJson = jsonString(serializeEffectPrefs(uiState))
        let fileJson = jsonString(serializeEffectPrefs(uiState, name: name, createdAt: createdAt))
        repository.savePreset(Preset(name: name, settingsJson: roomJson, createdAt: createdAt))
        let file = Self.presetDirectory.appendingPathComponent("\(name).json")
        do {
            try fileJson.write(to: file, atomically: true, encoding: .utf8)
            FileLogger.i("ViewModel", "savePreset: \(name) -> \(file.path)")
        } catch {
            FileLogger.e("ViewModel", "savePreset: failed for name=\(name)", error)
        }
    }

    func loadPreset(_ id: Int64) {
        guard let preset = repository.getPresetById(id) else { return }
        uiState = deserializeEffectPrefs(parseJsonObject(preset.settingsJson), uiState)
        saveEffectPrefs(repository, uiState)
        dispatchFullState()
    }

    func deletePreset(_ id: Int64) {
        guard let preset = repository.getPresetById(id) else { return }
        repository.deletePresetById(id)
        try? FileManager.default.removeItem(at: Self.presetDirectory.appendingPathComponent("\(preset.name).json"))
    }

    func clearAllPresets(onResult: @escaping (Int) -> Void) {
        let files = ((try? FileManager.default.contentsOfDirectory(at: Self.presetDirectory,
                                                                    includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        var deleted = 0
        for file in files where (try? FileManager.default.removeItem(at: file)) != nil { deleted += 1 }
        repository.deleteAllPresets()
        FileLogger.i("ViewModel", "clearAllPresets: files deleted=\(deleted)/\(files.count), db wiped")
        onResult(deleted)
    }

    func updatePreset(_ id: Int64) {
        guard var preset = repository.getPresetById(id) else { return }
        preset.settingsJson = jsonString(serializeEffectPrefs(uiState))
        preset.updatedAt = currentTimeMillis()
        repository.updatePreset(preset)
        let file = Self.presetDirectory.appendingPathComponent("\(preset.name).json")
        let fileJson = jsonString(serializeEffectPrefs(uiState, name: preset.name, createdAt: preset.createdAt))
        do {
            try fileJson.write(to: file, atomically: true, encoding: .utf8)
            FileLogger.i("ViewModel", "updatePreset: \(preset.name) -> \(file.path)")
        } catch {
            FileLogger.e("ViewModel", "updatePreset: file write failed for \(preset.name)", error)
        }
    }

    func renamePreset(_ id: Int64, _ newName: String) {
        guard var preset = repository.getPresetById(id) else { return }
        let oldName = preset.name
        preset.name = newName
        repository.updatePreset(preset)
        let dir = Self.presetDirectory
        let oldFile = dir.appendingPathComponent("\(oldName).json")
        let newFile = dir.appendingPathComponent("\(newName).json")
        do {
            if FileManager.default.fileExists(atPath: oldFile.path) {
                try FileManager.default.moveItem(at: oldFile, to: newFile)
            } else {
                try preset.settingsJson.write(to: newFile, atomically: true, encoding: .utf8)
            }
        } catch {
            FileLogger.e("ViewModel", "renamePreset: file rename failed", error)
        }
    }

    // MARK: - Status / settings

    func queryDriverStatus() {
        guard let status = service.probeDriverStatus(), status.versionCode > 0 else {
            if driverStatus.installed { return }
            driverStatus = DriverStatusUi(installed: false)
            return
        }
        let streaming = lastDriverFrames >= 0 && status.processedFrames != lastDriverFrames
        lastDriverFrames = status.processedFrames
        driverStatus = DriverStatusUi(
            installed: true,
            versionCode: status.versionCode,
            versionName: status.versionName,
            architecture: status.arch,
            streaming: streaming,
            samplingRate: status.sampleRate
        )
    }

    // MARK: - Pre-amp / system-wide mode (iOS additions)

    func setPreGain(_ db: Float) {
        preGainDb = db
        service.setPreGain(db)
    }

    func setSystemMode(_ on: Bool) {
        systemMode = on
        service.setSystemMode(on)
    }

    func setSystemTarget(_ mode: Int) {
        systemTarget = mode
        repository.setIntPreference(ViperRepository.prefSystemTarget, mode)
        if systemMode { dispatchFullState() }
    }

    func queryTweakStatus() {
        tweakStatus = service.readTweakStatus()
    }

    func requestProbeReport() {
        service.requestProbe()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self else { return }
            self.probeReport = self.service.readProbeReport()
        }
    }

    func enableDebugMode() {
        debugModeEnabled = true
        repository.setBooleanPreference(ViperRepository.prefDebugMode, true)
    }

    func disableDebugMode() {
        debugModeEnabled = false
        repository.setBooleanPreference(ViperRepository.prefDebugMode, false)
    }
}

func usFormat(_ format: String, _ value: Double) -> String {
    String(format: format, locale: Locale(identifier: "en_US_POSIX"), value)
}
