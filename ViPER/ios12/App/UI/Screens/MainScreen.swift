// Port of ui/screens/main/MainScreen.kt and ui/screens/settings/SettingsDialog.kt
// (ViPER4Android).
//
// Not ported (no iOS meaning): excluded apps, global mode, auto start, AIDL
// indicator, update checker. SAF pickers become UIDocumentPickerViewController.
//
// iOS 12 build: a UIKit view controller drawing VKit nodes. No system-mode
// button: this build has no system-wide tweak.

import UIKit
import MobileCoreServices

final class MainScreenController: UIViewController, UIDocumentPickerDelegate {
    private let viewModel = MainViewModel.shared
    private var topBar: VRoot!
    private var list: VRoot!
    private let scroll = UIScrollView()
    private var importKind: ImportKind?

    enum ImportKind { case preset, kernel, vdc }

    private var appVersionName: String {
        return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        topBar = VRoot(axis: .horizontal) { [weak self] in
            guard let self = self else { return [] }
            return [self.topBarNode(self.viewModel.uiState)]
        }
        list = VRoot { [weak self] in
            guard let self = self else { return [] }
            return self.effectNodes(self.viewModel.uiState)
        }

        let bar = topBar.box
        bar.translatesAutoresizingMaskIntoConstraints = false
        let barBackground = UIView()
        barBackground.tag = 100
        barBackground.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(barBackground)
        view.addSubview(bar)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .onDrag
        view.addSubview(scroll)
        let content = list.box
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            barBackground.topAnchor.constraint(equalTo: view.topAnchor),
            barBackground.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            barBackground.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            barBackground.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            bar.topAnchor.constraint(equalTo: guide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 44), // same height as VLC's bars
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
        ])
        VRenderer.add(topBar)
        VRenderer.add(list)
        applyColors()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(didEnterBackground),
                       name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(willEnterForeground),
                       name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func didEnterBackground() { viewModel.saveSettingsOnBackground() }

    @objc private func willEnterForeground() { viewModel.syncFromPeer() }

    /// Called on every redraw (theme changes included).
    func applyColors() {
        view.backgroundColor = VColor.surface
        view.viewWithTag(100)?.backgroundColor = VColor.primaryContainer
        scroll.indicatorStyle = VTheme.isDark() ? .white : .black
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return VTheme.isDark() ? .lightContent : .default
    }

    // MARK: Top app bar

    private func topBarNode(_ state: EffectState) -> VNode {
        let viewModel = self.viewModel
        return HStackNode(insets: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 4)) {
            VStackNode(spacing: 2) {
                TextNode(L("app_name"), font: VFont.titleLarge, color: VColor.onPrimaryContainer, lines: 1)
                if !state.activeDeviceName.isEmpty {
                    HStackNode(spacing: UiDimens.small) {
                        Dot(color: state.masterEnable ? VColor.statusActiveGreen : VColor.onSurfaceVariant,
                            size: UiDimens.small)
                        TextNode(state.activeDeviceName, font: VFont.labelSmall, color: VColor.onPrimaryContainer,
                                 lines: 1)
                    }
                }
            }
            Flex()
            if viewModel.debugModeEnabled {
                barButton("ladybug") {
                    showDebugLogDialog(onDisableDebug: { viewModel.disableDebugMode() })
                }
            }
            // The Android FAB sat under VLC's mini player, so it lives in the bar.
            IconButton(symbol: "power", size: 17,
                       tint: state.masterEnable ? VColor.masterOnOnContainer : VColor.onErrorContainer, box: 44,
                       background: state.masterEnable ? VColor.masterOnContainer : VColor.errorContainer,
                       backgroundSize: 34, accessibilityLabel: L("master_enable")) {
                viewModel.setMasterEnabled(!state.masterEnable)
            }
            barButton("hifispeaker.2") {
                DeviceDialog.resetState()
                self.present(width: wideDialogWidth) { close in DeviceDialog(viewModel: viewModel, onDismiss: close) }
            }
            barButton("music.note.list") {
                PresetDialog.resetState()
                self.present(width: wideDialogWidth) { close in
                    PresetDialog(
                        viewModel: viewModel,
                        onLoad: { id in viewModel.loadPreset(id); close() },
                        onClearAll: {
                            viewModel.clearAllPresets { count in
                                DialogHost.shared.toast("\(L("preset_cleared")): \(count)")
                            }
                        },
                        onDismiss: close
                    )
                }
            }
            barButton("gearshape") {
                viewModel.queryDriverStatus()
                VState.set("settings.taps", 0)
                self.present(width: wideDialogWidth) { close in
                    SettingsDialog(
                        viewModel: viewModel,
                        appVersionName: self.appVersionName,
                        onImportPreset: { self.pickFiles(.preset) },
                        onImportKernel: { self.pickFiles(.kernel) },
                        onImportVdc: { self.pickFiles(.vdc) },
                        onDismiss: close
                    )
                }
            }
        }
    }

    private func barButton(_ icon: String, tint: UIColor = VColor.onPrimaryContainer,
                           action: @escaping () -> Void) -> VNode {
        return IconButton(symbol: icon, size: 19, tint: tint, box: 44, action: action)
    }

    /// Presents a dialog whose builder receives its own close action.
    private func present(width: CGFloat = 560, _ build: @escaping (@escaping () -> Void) -> VNode) {
        let host = DialogHost.shared
        var id: UUID?
        let close = { if let id = id { host.dismiss(id) } }
        id = host.present(maxWidth: width) { build(close) }
    }

    // MARK: Effect list

    private func effectNodes(_ state: EffectState) -> [VNode] {
        let vm = viewModel
        applyColors()
        let sections: [VNode] = [
            MasterLimiterRows(state: state, viewModel: vm),
            PlaybackGainSection(state: state, viewModel: vm),
            LUFSTargetingSection(state: state, viewModel: vm),
            MultibandCompressorSection(state: state, viewModel: vm),
            FetCompressorSection(state: state, viewModel: vm),
            DdcSection(state: state, viewModel: vm),
            SpectrumExtensionSection(state: state, viewModel: vm),
            EqualizerSection(state: state, viewModel: vm),
            DynamicEqSection(state: state, viewModel: vm),
            ConvolverSection(state: state, viewModel: vm),
            FieldSurroundSection(state: state, viewModel: vm),
            DiffSurroundSection(state: state, viewModel: vm),
            StereoImagerSection(state: state, viewModel: vm),
            HeadphoneSurroundSection(state: state, viewModel: vm),
            ReverberationSection(state: state, viewModel: vm),
            DynamicSystemSection(state: state, viewModel: vm),
            TubeSimulatorSection(state: state, viewModel: vm),
            PsychoacousticBassSection(state: state, viewModel: vm),
            ViperBassSection(state: state, viewModel: vm),
            ViperBassMonoSection(state: state, viewModel: vm),
            ViperClaritySection(state: state, viewModel: vm),
            AuditoryProtectionSection(state: state, viewModel: vm),
            AnalogXSection(state: state, viewModel: vm),
            SpeakerOptSection(state: state, viewModel: vm),
        ]
        let alpha: CGFloat = state.masterEnable ? 1 : 0.38
        if list != nil, list.box.alpha != alpha {
            UIView.animate(withDuration: 0.2) { self.list.box.alpha = alpha }
        }
        return [
            VStackNode(insets: UIEdgeInsets(top: UiDimens.medium, left: 0, bottom: UiDimens.fabListPadding, right: 0)) {
                for s in sections { SectionMargin(section: s) }
            },
        ]
    }

    // MARK: File import (fileImporter)

    private func pickFiles(_ kind: ImportKind) {
        importKind = kind
        let types = kind == .preset ? [kUTTypeJSON as String] : [kUTTypeItem as String]
        let picker = UIDocumentPickerViewController(documentTypes: types, in: .import)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        // Wait for the settings dialog to close.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            (vTopViewController() ?? self).present(picker, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let kind = importKind
        importKind = nil
        guard !urls.isEmpty, let k = kind else { return }
        let done: (Bool) -> Void = { ok in DialogHost.shared.toast(ok ? L("import_success") : L("import_failed")) }
        switch k {
        case .preset: viewModel.importPresetFiles(urls, onResult: done)
        case .kernel: viewModel.importKernels(urls, onResult: done)
        case .vdc: viewModel.importVdcs(urls, onResult: done)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { importKind = nil }
}

// MARK: - SettingsDialog

struct SettingsDialog: VComponent {
    let viewModel: MainViewModel
    let appVersionName: String
    let onImportPreset: () -> Void
    let onImportKernel: () -> Void
    let onImportVdc: () -> Void
    let onDismiss: () -> Void

    var body: VNode {
        let s = viewModel.driverStatus
        let onDismiss = self.onDismiss
        let onImportPreset = self.onImportPreset
        let onImportKernel = self.onImportKernel
        let onImportVdc = self.onImportVdc
        let dialogs = DialogHost.shared
        return WideAlertFrame {
            HStackNode {
                TextNode(L("menu_settings"), font: VFont.headline, color: VColor.onSurface, expands: true)
                IconButton(symbol: "xmark", size: 18, tint: VColor.onSurfaceVariant, box: 40, action: onDismiss)
            }
            ScrollBox(maxHeight: UIScreen.main.bounds.height * 0.6) {
                DialogSectionLabel(label: L("settings_files_section"))
                DialogCard {
                    ActionRow(label: L("settings_import_preset"), subtitle: L("settings_import_preset_desc")) {
                        onDismiss(); onImportPreset()
                    }
                    RowDivider()
                    ActionRow(label: L("settings_import_kernel"), subtitle: L("settings_import_kernel_desc")) {
                        onDismiss(); onImportKernel()
                    }
                    RowDivider()
                    ActionRow(label: L("settings_import_vdc"), subtitle: L("settings_import_vdc_desc")) {
                        onDismiss(); onImportVdc()
                    }
                }
                DialogSectionLabel(label: L("settings_about_section"))
                DialogCard {
                    InfoRow(label: L("settings_driver_version"), value: s.installed ? s.versionName : "—") {
                        if viewModel.debugModeEnabled {
                            dialogs.toast(L("debug_already_enabled"))
                        } else {
                            let taps = VState.get("settings.taps", 0) + 1
                            if taps >= 7 {
                                VState.set("settings.taps", 0)
                                viewModel.enableDebugMode()
                                dialogs.toast(L("debug_mode_enabled"))
                            } else {
                                VState.set("settings.taps", taps)
                            }
                        }
                    }
                    RowDivider()
                    InfoRow(label: L("settings_driver_arch"), value: s.installed ? s.architecture : "—")
                    RowDivider()
                    InfoRow(label: L("settings_app_version"), value: appVersionName)
                }
            }
        }
    }
}
