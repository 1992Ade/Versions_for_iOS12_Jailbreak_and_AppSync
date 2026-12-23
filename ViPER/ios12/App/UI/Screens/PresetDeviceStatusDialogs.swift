// Port of ui/screens/preset/PresetDialog.kt and ui/screens/device/DeviceDialog.kt
// (ViPER4Android).
//
// iOS 12 build: UIKit nodes (VKit). The system-mode dialog (jailbreak tweak)
// is not part of this build: ViPER only processes VLC's own audio here.

import UIKit

/// AlertDialog(modifier = fillMaxWidth(0.9f), usePlatformDefaultWidth = false)
/// Present it with `wideDialogWidth` as the max width.
struct WideAlertFrame: VComponent {
    let children: [VNode]

    init(@VBuilder _ content: () -> [VNode]) { children = content() }

    var body: VNode {
        VStackNode(spacing: 16, insets: UIEdgeInsets(all: UiDimens.iconLarge), background: VColor.surfaceContainerHigh,
                   cornerRadius: UiDimens.dialogCornerRadius) { children }
    }
}

var wideDialogWidth: CGFloat { return min(UIScreen.main.bounds.width * 0.9 + 40, 600) }

private struct ListTitle: VComponent {
    let title: String
    let onClose: () -> Void

    var body: VNode {
        HStackNode {
            TextNode(title, font: VFont.headline, color: VColor.onSurface, expands: true)
            IconButton(symbol: "xmark", size: 18, tint: VColor.onSurfaceVariant, box: 40, action: onClose)
        }
    }
}

private struct DetailTitle: VComponent {
    let title: String
    let onBack: () -> Void
    let onRename: () -> Void

    var body: VNode {
        HStackNode {
            IconButton(symbol: "arrow.left", size: 18, tint: VColor.onSurfaceVariant, box: 40, action: onBack)
            TextNode(title, font: VFont.headline, color: VColor.onSurface, lines: 1, expands: true)
            IconButton(symbol: "pencil", size: 18, tint: VColor.onSurfaceVariant, box: 40, action: onRename)
        }
    }
}

private let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f
}()

private func formatMillis(_ ms: Int64) -> String {
    return dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(ms) / 1000))
}

/// RelativeDateTimeFormatter is iOS 13+: "Today, 14:03" / "Yesterday, 09:12"
/// (localized) is the iOS 12 equivalent.
private let relativeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateStyle = .medium
    f.timeStyle = .short
    f.doesRelativeDateFormatting = true
    return f
}()

private func confirm(_ title: String, _ body: String, _ label: String, destructive: Bool = false,
                     onConfirm: @escaping () -> Void) {
    showConfirmDialog(title: title, body: body, confirmLabel: label, destructive: destructive, onConfirm: onConfirm)
}

// MARK: - PresetDialog

struct PresetDialog: VComponent {
    let viewModel: MainViewModel
    let onLoad: (Int64) -> Void
    let onClearAll: () -> Void
    let onDismiss: () -> Void

    /// @State selectedPresetId
    private static let selectedKey = "presetDialog.selected"
    private var selectedPresetId: Int64 { return VState.get(Self.selectedKey, Int64(-1)) }
    private func select(_ id: Int64) { VState.set(Self.selectedKey, id) }

    static func resetState() { VState.set(selectedKey, Int64(-1)) }

    var body: VNode {
        let presets = viewModel.presetList
        let selected = presets.first { $0.id == selectedPresetId }
        let onLoad = self.onLoad
        let onClearAll = self.onClearAll
        return WideAlertFrame {
            if let p = selected {
                DetailTitle(title: p.name, onBack: { self.select(-1) }) {
                    showInputDialog(title: L("preset_rename_title"), initial: p.name, confirmLabel: L("action_rename")) {
                        viewModel.renamePreset(p.id, $0)
                    }
                }
                DialogCard {
                    InfoRow(label: L("preset_label_created"), value: formatMillis(p.createdAt))
                    RowDivider()
                    InfoRow(label: L("preset_label_updated"), value: formatMillis(p.updatedAt))
                    RowDivider()
                    DialogIconActionRow {
                        IconActionItem(icon: "clock.arrow.circlepath", label: L("action_load"), onClick: {
                            confirm(L("preset_load_title"), L("preset_load_confirm", p.name), L("action_load")) {
                                onLoad(p.id)
                            }
                        })
                        IconActionItem(icon: "arrow.triangle.2.circlepath", label: L("action_update"), onClick: {
                            confirm(L("preset_update_title"), L("preset_update_confirm", p.name), L("action_update")) {
                                viewModel.updatePreset(p.id)
                            }
                        })
                        IconActionItem(icon: "trash", label: L("action_delete"), onClick: {
                            confirm(L("preset_delete_title"), L("preset_delete_confirm", p.name), L("action_delete"),
                                    destructive: true) {
                                viewModel.deletePreset(p.id)
                                if self.selectedPresetId == p.id { self.select(-1) }
                            }
                        }, tint: VColor.error)
                    }
                }
            } else {
                ListTitle(title: L("menu_presets"), onClose: onDismiss)
                if presets.isEmpty {
                    DialogEmptyState(text: L("preset_empty"))
                } else {
                    DialogListCard {
                        for preset in presets {
                            NavRow(label: preset.name, onClick: { self.select(preset.id) },
                                   subtitle: L("preset_tap_for_details"))
                            if preset.id != presets.last?.id { RowDivider() }
                        }
                    }
                }
                HStackNode(spacing: UiDimens.medium) {
                    CustomNode("ClearAllButton", make: { () -> StackBox in
                        let b = StackBox(axis: .horizontal)
                        b.stack.distribution = .fillEqually
                        return b
                    }, update: { box in
                        box.apply(spacing: UiDimens.medium, alignment: .center, insets: .zero, background: nil,
                                  cornerRadius: 0)
                        vreconcile(box.stack, [
                            M3Button(title: L("preset_clear_all"), kind: .outlined, enabled: !presets.isEmpty,
                                     textColor: VColor.error) {
                                confirm(L("preset_clear_all_title"), L("preset_clear_all_confirm", presets.count),
                                        L("preset_clear_all"), destructive: true, onConfirm: onClearAll)
                            },
                            M3Button(title: L("preset_save_current")) {
                                showInputDialog(title: L("preset_save_title"), initial: "", confirmLabel: L("action_save"),
                                                placeholder: L("preset_name_hint")) { viewModel.savePreset($0) }
                            },
                        ])
                    })
                }
            }
        }
    }
}

// MARK: - DeviceDialog

private let builtinDeviceIds: Set<String> = [AudioDevice.idSpeaker, AudioDevice.idWired]

struct DeviceDialog: VComponent {
    let viewModel: MainViewModel
    let onDismiss: () -> Void

    /// @State selectedDeviceId
    private static let selectedKey = "deviceDialog.selected"
    private var selectedDeviceId: String? {
        let v: String = VState.get(Self.selectedKey, "")
        return v.isEmpty ? nil : v
    }
    private func select(_ id: String?) { VState.set(Self.selectedKey, id ?? "") }

    static func resetState() { VState.set(selectedKey, "") }

    var body: VNode {
        let devices = viewModel.deviceSettingsList
        let activeDeviceId = viewModel.uiState.activeDeviceId
        let selected = selectedDeviceId.flatMap { id in devices.first { $0.deviceId == id } }
        return WideAlertFrame {
            if let d = selected {
                DetailTitle(title: d.deviceName, onBack: { self.select(nil) }) {
                    showInputDialog(title: L("device_rename_title"), initial: d.deviceName,
                                    confirmLabel: L("action_rename")) { viewModel.renameDevice(d.deviceId, $0) }
                }
                detailView(d, isActive: d.deviceId == activeDeviceId)
            } else {
                ListTitle(title: L("device_dialog_title"), onClose: onDismiss)
                if devices.isEmpty {
                    DialogEmptyState(text: L("device_no_devices"))
                } else {
                    let sorted = devices.sorted {
                        let a0 = $0.deviceId == activeDeviceId, a1 = $1.deviceId == activeDeviceId
                        if a0 != a1 { return a0 }
                        return $0.lastConnected > $1.lastConnected
                    }
                    DialogListCard(maxHeight: UIScreen.main.bounds.height * 0.5) {
                        for (index, device) in sorted.enumerated() {
                            let isActive = device.deviceId == activeDeviceId
                            NavRow(
                                label: device.deviceName,
                                onClick: { self.select(device.deviceId) },
                                subtitle: isActive ? L("status_active") : relativeTime(device.lastConnected),
                                leadingIcon: device.isHeadphone ? "headphones" : "hifispeaker",
                                statusColor: isActive ? VColor.statusActiveGreen : nil
                            )
                            if index != sorted.count - 1 { RowDivider() }
                        }
                    }
                }
            }
        }
    }

    private func relativeTime(_ ms: Int64) -> String {
        return relativeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(ms) / 1000))
    }

    private func typeName(_ d: DeviceSettings) -> String {
        if d.deviceId == AudioDevice.idSpeaker { return L("device_type_speaker") }
        if d.deviceId == AudioDevice.idWired { return L("device_type_wired") }
        if d.isHeadphone { return L("device_type_bluetooth") }
        return L("device_type_speaker")
    }

    private func detailView(_ d: DeviceSettings, isActive: Bool) -> VNode {
        let canDelete = !isActive && !builtinDeviceIds.contains(d.deviceId)
        let viewModel = self.viewModel
        return DialogCard {
            InfoRow(label: L("device_label_type"), value: typeName(d))
            RowDivider()
            InfoRow(label: L("device_label_address"), value: builtinDeviceIds.contains(d.deviceId) ? "-" : d.deviceId)
            RowDivider()
            InfoRow(label: L("label_mode"), value: d.isHeadphone ? L("device_mode_headphone") : L("device_mode_speaker"))
            RowDivider()
            InfoRow(label: L("device_label_last_conn"), value: isActive ? "-" : formatMillis(d.lastConnected))
            RowDivider()
            DialogIconActionRow {
                IconActionItem(icon: "clock.arrow.circlepath", label: L("action_load"), onClick: {
                    confirm(L("device_load_title"), L("device_load_confirm", d.deviceName), L("action_load")) {
                        viewModel.loadDevicePreset(d.deviceId)
                    }
                })
                IconActionItem(icon: "arrow.triangle.2.circlepath", label: L("action_update"), onClick: {
                    confirm(L("device_update_title"), L("device_update_confirm", d.deviceName), L("action_update")) {
                        viewModel.saveDevicePreset(d.deviceId)
                    }
                })
                IconActionItem(
                    icon: "trash", label: L("action_delete"),
                    onClick: {
                        confirm(L("device_delete_title"), L("device_delete_confirm", d.deviceName), L("action_delete"),
                                destructive: true) {
                            viewModel.deleteDeviceSettings(d.deviceId)
                            self.select(nil)
                        }
                    },
                    enabled: canDelete,
                    tint: canDelete ? VColor.error : VColor.onSurface.withAlphaComponent(0.38)
                )
            }
        }
    }
}
