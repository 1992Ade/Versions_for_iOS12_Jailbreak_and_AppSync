// Port of data/repository/ViperRepository.kt + the Room DAOs (ViPER4Android).
//
// Room (SQLite) is replaced by a small JSON store in Application Support with
// the same queries, ordering and unique constraints as the DAOs. DataStore
// preferences are kept in UserDefaults under a "viper." prefix so they never
// collide with VLC's own settings. Flows become observed properties.

import Foundation

// iOS 12 build: no Combine (iOS 13). The former @Published properties call
// ViperRepository.changed(), which tells the observers once per run loop.
final class ViperRepository {
    static let shared = ViperRepository()

    static let prefMasterEnable = "master_enable"
    static let prefAutoStart = "auto_start"
    static let prefGlobalMode = "global_mode"
    static let prefDebugMode = "debug_mode"
    static let prefV2Initialized = "v2_initialized"
    static let prefSystemTarget = "system_target"

    // MARK: Tables

    private struct Tables: Codable {
        var presets: [Preset] = []
        var eqPresets: [EqPreset] = []
        var dsPresets: [DsPreset] = []
        var deviceSettings: [DeviceSettings] = []
        var nextPresetId: Int64 = 1
        var nextEqPresetId: Int64 = 1
        var nextDsPresetId: Int64 = 1
    }

    private var tables = Tables()
    private let fileURL: URL
    private let queue = DispatchQueue(label: "viper.repository")
    private let defaults = UserDefaults.standard
    private let prefPrefix = "viper."

    /// presetDao.getAll(): ORDER BY name ASC
    private(set) var presets: [Preset] = [] { didSet { Self.changed() } }
    /// dsPresetDao.getAll(): ORDER BY id ASC
    private(set) var dsPresets: [DsPreset] = [] { didSet { Self.changed() } }
    /// deviceSettingsDao.getAll(): ORDER BY last_connected DESC
    private(set) var deviceSettings: [DeviceSettings] = [] { didSet { Self.changed() } }
    /// All EQ presets; filter with eqPresets(bandCount:)
    private(set) var eqPresetsAll: [EqPreset] = [] { didSet { Self.changed() } }
    /// Bumped on every preference write (stand-in for dataStore.data).
    private(set) var preferencesVersion = 0 { didSet { Self.changed() } }

    // MARK: Observers (replaces the Combine publishers)

    private static var observers: [() -> Void] = []
    private static var notifyPending = false

    /// Called on the main thread after the lists or the preferences changed.
    static func observe(_ block: @escaping () -> Void) { observers.append(block) }

    fileprivate static func changed() {
        guard !notifyPending else { return }
        notifyPending = true
        DispatchQueue.main.async {
            notifyPending = false
            observers.forEach { $0() }
        }
    }

    private init() {
        let fm = FileManager.default
        let dir = ViperPlatform.appSupport
        let viperDir = dir.appendingPathComponent("ViPER", isDirectory: true)
        try? fm.createDirectory(at: viperDir, withIntermediateDirectories: true)
        fileURL = viperDir.appendingPathComponent("viper_db.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(Tables.self, from: data) {
            tables = decoded
        }
        ensureV2Initialized()
        // RoomDatabase.Callback onCreate/onOpen (di/AppModule.kt)
        if countEqBuiltins() == 0 { seedEqPresets() }
        if countDsBuiltins() == 0 { seedDsPresets() }
        publish()
    }

    private func seedEqPresets() {
        var presets = [EqPreset]()
        for builtin in BuiltinPresets.builtinEqPresets {
            let bandsByCount: [(Int, String)] = [
                (10, builtin.bands10), (15, builtin.bands15), (25, builtin.bands25), (31, builtin.bands31),
            ]
            for (bandCount, bands) in bandsByCount {
                presets.append(EqPreset(name: builtin.key, nameKey: builtin.key, bandCount: bandCount, bands: bands))
            }
        }
        insertAllEqPresets(presets)
    }

    private func seedDsPresets() {
        insertAllDsPresets(BuiltinPresets.builtinDsPresets.map {
            DsPreset(name: $0.key, nameKey: $0.key, xLow: $0.xLow, xHigh: $0.xHigh, yLow: $0.yLow,
                     yHigh: $0.yHigh, sideGainLow: $0.sideGainLow, sideGainHigh: $0.sideGainHigh)
        })
    }

    private func persist() {
        let snapshot = tables
        queue.async { [fileURL] in
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
        publish()
    }

    private func publish() {
        let apply = { [self] in
            presets = tables.presets.sorted { $0.name < $1.name }
            dsPresets = tables.dsPresets.sorted { $0.id < $1.id }
            deviceSettings = tables.deviceSettings.sorted { $0.lastConnected > $1.lastConnected }
            eqPresetsAll = tables.eqPresets.sorted { $0.id < $1.id }
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    // MARK: Presets

    func getAllPresets() -> [Preset] { tables.presets.sorted { $0.name < $1.name } }

    func getPresetById(_ id: Int64) -> Preset? { tables.presets.first { $0.id == id } }

    func getPresetByName(_ name: String) -> Preset? { tables.presets.first { $0.name == name } }

    /// OnConflictStrategy.REPLACE
    @discardableResult
    func savePreset(_ preset: Preset) -> Int64 {
        var p = preset
        if p.id == 0 {
            p.id = tables.nextPresetId
            tables.nextPresetId += 1
        }
        tables.presets.removeAll { $0.id == p.id }
        tables.presets.append(p)
        tables.nextPresetId = max(tables.nextPresetId, p.id + 1)
        persist()
        return p.id
    }

    func updatePreset(_ preset: Preset) {
        guard let i = tables.presets.firstIndex(where: { $0.id == preset.id }) else { return }
        tables.presets[i] = preset
        persist()
    }

    func deletePresetById(_ id: Int64) {
        tables.presets.removeAll { $0.id == id }
        persist()
    }

    func deleteAllPresets() {
        tables.presets.removeAll()
        persist()
    }

    // MARK: EQ presets

    /// eqPresetDao.getByBandCount(): WHERE band_count = :bandCount ORDER BY id ASC
    func eqPresets(bandCount: Int) -> [EqPreset] {
        eqPresetsAll.filter { $0.bandCount == bandCount }
    }

    func getEqPresetById(_ id: Int64) -> EqPreset? { tables.eqPresets.first { $0.id == id } }

    /// OnConflictStrategy.REPLACE with UNIQUE(name_key, band_count)
    @discardableResult
    func saveEqPreset(_ preset: EqPreset) -> Int64 {
        var p = preset
        if p.id == 0 {
            p.id = tables.nextEqPresetId
            tables.nextEqPresetId += 1
        }
        tables.eqPresets.removeAll {
            $0.id == p.id || ($0.nameKey != nil && $0.nameKey == p.nameKey && $0.bandCount == p.bandCount)
        }
        tables.eqPresets.append(p)
        tables.nextEqPresetId = max(tables.nextEqPresetId, p.id + 1)
        persist()
        return p.id
    }

    /// OnConflictStrategy.IGNORE
    func insertAllEqPresets(_ presets: [EqPreset]) {
        for preset in presets {
            if preset.nameKey != nil,
               tables.eqPresets.contains(where: { $0.nameKey == preset.nameKey && $0.bandCount == preset.bandCount }) {
                continue
            }
            var p = preset
            p.id = tables.nextEqPresetId
            tables.nextEqPresetId += 1
            tables.eqPresets.append(p)
        }
        persist()
    }

    func renameEqPreset(_ id: Int64, _ name: String) {
        guard let i = tables.eqPresets.firstIndex(where: { $0.id == id }) else { return }
        tables.eqPresets[i].name = name
        persist()
    }

    func deleteEqPresetById(_ id: Int64) {
        tables.eqPresets.removeAll { $0.id == id }
        persist()
    }

    func countEqBuiltins() -> Int { tables.eqPresets.filter { $0.nameKey != nil }.count }

    // MARK: DS presets

    func getAllDsPresets() -> [DsPreset] { tables.dsPresets.sorted { $0.id < $1.id } }

    func getDsPresetById(_ id: Int64) -> DsPreset? { tables.dsPresets.first { $0.id == id } }

    /// OnConflictStrategy.REPLACE with UNIQUE(name_key)
    @discardableResult
    func saveDsPreset(_ preset: DsPreset) -> Int64 {
        var p = preset
        if p.id == 0 {
            p.id = tables.nextDsPresetId
            tables.nextDsPresetId += 1
        }
        tables.dsPresets.removeAll { $0.id == p.id || ($0.nameKey != nil && $0.nameKey == p.nameKey) }
        tables.dsPresets.append(p)
        tables.nextDsPresetId = max(tables.nextDsPresetId, p.id + 1)
        persist()
        return p.id
    }

    /// OnConflictStrategy.IGNORE
    func insertAllDsPresets(_ presets: [DsPreset]) {
        for preset in presets {
            if preset.nameKey != nil, tables.dsPresets.contains(where: { $0.nameKey == preset.nameKey }) {
                continue
            }
            var p = preset
            p.id = tables.nextDsPresetId
            tables.nextDsPresetId += 1
            tables.dsPresets.append(p)
        }
        persist()
    }

    func renameDsPreset(_ id: Int64, _ name: String) {
        guard let i = tables.dsPresets.firstIndex(where: { $0.id == id }) else { return }
        tables.dsPresets[i].name = name
        persist()
    }

    func deleteDsPresetById(_ id: Int64) {
        tables.dsPresets.removeAll { $0.id == id }
        persist()
    }

    func countDsBuiltins() -> Int { tables.dsPresets.filter { $0.nameKey != nil }.count }

    // MARK: Device settings

    func getAllDeviceSettings() -> [DeviceSettings] {
        tables.deviceSettings.sorted { $0.lastConnected > $1.lastConnected }
    }

    func getDeviceSettings(_ deviceId: String) -> DeviceSettings? {
        tables.deviceSettings.first { $0.deviceId == deviceId }
    }

    func saveDeviceSettings(_ settings: DeviceSettings) {
        tables.deviceSettings.removeAll { $0.deviceId == settings.deviceId }
        tables.deviceSettings.append(settings)
        persist()
    }

    func renameDevice(_ deviceId: String, _ name: String) {
        guard let i = tables.deviceSettings.firstIndex(where: { $0.deviceId == deviceId }) else { return }
        tables.deviceSettings[i].deviceName = name
        persist()
    }

    func deleteDeviceSettings(_ deviceId: String) {
        tables.deviceSettings.removeAll { $0.deviceId == deviceId }
        persist()
    }

    func updateDeviceLastConnected(_ deviceId: String) {
        guard let i = tables.deviceSettings.firstIndex(where: { $0.deviceId == deviceId }) else { return }
        tables.deviceSettings[i].lastConnected = currentTimeMillis()
        persist()
    }

    // MARK: Preferences

    private func k(_ key: String) -> String { prefPrefix + key }

    func getBooleanPreference(_ key: String, _ def: Bool = false) -> Bool {
        (defaults.object(forKey: k(key)) as? NSNumber)?.boolValue ?? def
    }

    func setBooleanPreference(_ key: String, _ value: Bool) {
        defaults.set(value, forKey: k(key))
        preferencesVersion += 1
    }

    func getIntPreference(_ key: String, _ def: Int = 0) -> Int {
        (defaults.object(forKey: k(key)) as? NSNumber)?.intValue ?? def
    }

    func setIntPreference(_ key: String, _ value: Int) {
        defaults.set(value, forKey: k(key))
        preferencesVersion += 1
    }

    func getFloatPreference(_ key: String, _ def: Float = 0) -> Float {
        (defaults.object(forKey: k(key)) as? NSNumber)?.floatValue ?? def
    }

    func setFloatPreference(_ key: String, _ value: Float) {
        defaults.set(value, forKey: k(key))
        preferencesVersion += 1
    }

    func getLongPreference(_ key: String, _ def: Int64 = 0) -> Int64 {
        (defaults.object(forKey: k(key)) as? NSNumber)?.int64Value ?? def
    }

    /// Bookkeeping value: does not bump preferencesVersion.
    func setLongPreference(_ key: String, _ value: Int64) {
        defaults.set(NSNumber(value: value), forKey: k(key))
    }

    func getStringPreference(_ key: String, _ def: String = "") -> String {
        defaults.string(forKey: k(key)) ?? def
    }

    func setStringPreference(_ key: String, _ value: String) {
        defaults.set(value, forKey: k(key))
        preferencesVersion += 1
    }

    /// dataStore.edit { } — values are Bool/Int/Float/String.
    func editPreferences(_ block: (inout [String: Any]) -> Void) {
        var prefs = [String: Any]()
        block(&prefs)
        for (key, value) in prefs { defaults.set(value, forKey: k(key)) }
        preferencesVersion += 1
    }

    /// Same contract as the Android v2 migration: wipe old preferences once.
    private func ensureV2Initialized() {
        if getBooleanPreference(Self.prefV2Initialized) { return }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefPrefix) {
            defaults.removeObject(forKey: key)
        }
        defaults.set(true, forKey: k(Self.prefV2Initialized))
    }
}
