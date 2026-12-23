// Port of ui/components/LabeledSlider.kt, LabeledSwitch.kt, LabeledDropdown.kt
// and PresetNameResolver.kt (ViPER4Android).

import UIKit

struct SliderEdit {
    let displayValue: Double
    let displayRange: ClosedRange<Double>
    let decimals: Int
    var unit = ""
    let onCommit: (Double) -> Void

    init(displayValue: Double, displayRange: ClosedRange<Double>, decimals: Int, unit: String = "",
         onCommit: @escaping (Double) -> Void) {
        self.displayValue = displayValue
        self.displayRange = displayRange
        self.decimals = decimals
        self.unit = unit
        self.onCommit = onCommit
    }
}

struct LabeledSlider: VNode {
    let label: String
    let value: Float
    let onValueChange: (Float) -> Void
    let valueRange: ClosedRange<Float>
    var steps = 0
    var enabled = true
    var valueLabel: String?
    var edit: SliderEdit?

    init(label: String, value: Float, onValueChange: @escaping (Float) -> Void, valueRange: ClosedRange<Float>,
         steps: Int = 0, enabled: Bool = true, valueLabel: String? = nil, edit: SliderEdit? = nil) {
        self.label = label
        self.value = value
        self.onValueChange = onValueChange
        self.valueRange = valueRange
        self.steps = steps
        self.enabled = enabled
        self.valueLabel = valueLabel
        self.edit = edit
    }

    func makeView() -> UIView { return SliderRowView() }

    func update(_ view: UIView) {
        guard let v = view as? SliderRowView else { return }
        let canEdit = enabled && edit != nil
        v.title.text = label
        v.title.textColor = VColor.onSurface.withAlphaComponent(enabled ? 1 : 0.38)
        v.valueText.text = valueLabel ?? String(roundToInt(value))
        v.valueText.textColor = canEdit ? VColor.primary : VColor.onSurfaceVariant
        v.valueText.onTap = canEdit ? {
            guard let edit = edit else { return }
            showNumberInputDialog(label: label, edit: edit)
        } : nil
        v.slider.configure(value: value, range: valueRange, steps: steps, enabled: enabled,
                           onValueChange: onValueChange)
    }
}

final class SliderRowView: UIView {
    let title = UILabel()
    let valueText = TapLabel()
    let slider = M3SliderView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.font = VFont.bodyMedium
        title.numberOfLines = 0
        valueText.font = VFont.bodyMedium
        valueText.insets = UIEdgeInsets(h: UiDimens.medium, v: UiDimens.xSmall)
        valueText.setContentHuggingPriority(.required, for: .horizontal)
        valueText.setContentCompressionResistancePriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [title, valueText])
        header.alignment = .center
        let stack = UIStackView(arrangedSubviews: [header, slider])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: UiDimens.xSmall),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: UiDimens.xSmall),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Material slider: steps = number of discrete stops between the ends.
struct M3Slider: VNode {
    let value: Float
    let range: ClosedRange<Float>
    var steps = 0
    var enabled = true
    let onValueChange: (Float) -> Void

    init(value: Float, range: ClosedRange<Float>, steps: Int = 0, enabled: Bool = true,
         onValueChange: @escaping (Float) -> Void) {
        self.value = value
        self.range = range
        self.steps = steps
        self.enabled = enabled
        self.onValueChange = onValueChange
    }

    func makeView() -> UIView { return M3SliderView() }

    func update(_ view: UIView) {
        (view as? M3SliderView)?.configure(value: value, range: range, steps: steps, enabled: enabled,
                                           onValueChange: onValueChange)
    }
}

final class M3SliderView: UISlider {
    private var steps = 0
    private var modelValue: Float = 0
    private var onValueChange: ((Float) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isContinuous = true
        addTarget(self, action: #selector(changed), for: .valueChanged)
        heightAnchor.constraint(equalToConstant: 44).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(value: Float, range: ClosedRange<Float>, steps: Int, enabled: Bool,
                   onValueChange: @escaping (Float) -> Void) {
        self.steps = steps
        self.onValueChange = onValueChange
        modelValue = value
        minimumTrackTintColor = VColor.primary
        thumbTintColor = enabled ? VColor.primary : VColor.onSurfaceVariant
        if minimumValue != range.lowerBound { minimumValue = range.lowerBound }
        if maximumValue != range.upperBound { maximumValue = range.upperBound }
        // Never move the thumb under the user's finger.
        if !isTracking {
            let v = value.coerceIn(range.lowerBound, range.upperBound)
            if self.value != v { self.value = v }
        }
        isEnabled = enabled
        alpha = enabled ? 1 : 0.38
    }

    @objc private func changed() {
        var v = value
        if steps > 0 {
            let stepSize = (maximumValue - minimumValue) / Float(steps + 1)
            v = minimumValue + ((v - minimumValue) / stepSize).rounded() * stepSize
        }
        if v != modelValue {
            modelValue = v
            onValueChange?(v)
        }
    }
}

struct NumberInputDialog: VComponent {
    let label: String
    let edit: SliderEdit
    let onDismiss: () -> Void
    let text: TextBox

    static func format(_ v: Double, _ decimals: Int) -> String {
        return decimals <= 0 ? String(roundToInt(v)) : fmt("%.\(decimals)f", v)
    }

    var body: VNode {
        let parsed = Double(text.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        let lo = Self.format(edit.displayRange.lowerBound, edit.decimals)
        let hi = Self.format(edit.displayRange.upperBound, edit.decimals)
        let rangeHint = edit.unit.isEmpty
            ? L("dialog_value_range", lo, hi)
            : L("dialog_value_range_unit", lo, hi, edit.unit)
        let onDismiss = self.onDismiss
        return DialogSurface {
            DialogTitleRow(title: label, onClose: onDismiss)
            Gap(height: UiDimens.standard)
            OutlinedTextField(text: text, keyboard: .numbersAndPunctuation, isError: parsed == nil,
                              suffix: edit.unit.isEmpty ? nil : edit.unit, supportingText: rangeHint, autofocus: true)
            Gap(height: UiDimens.iconLarge)
            ButtonRow {
                M3Button(title: L("android_cancel"), kind: .tonal, action: onDismiss)
                M3Button(title: L("android_ok"), enabled: parsed != nil) {
                    guard let p = parsed else { return }
                    edit.onCommit(p.coerceIn(edit.displayRange.lowerBound, edit.displayRange.upperBound))
                    onDismiss()
                }
            }
        }
    }
}

func showNumberInputDialog(label: String, edit: SliderEdit) {
    let host = DialogHost.shared
    let box = TextBox(NumberInputDialog.format(edit.displayValue, edit.decimals))
    var id: UUID?
    id = host.present {
        NumberInputDialog(label: label, edit: edit, onDismiss: { if let id = id { host.dismiss(id) } }, text: box)
    }
}

struct LabeledSwitch: VComponent {
    let label: String
    let checked: Bool
    let onCheckedChange: (Bool) -> Void
    var subtitle: String?
    var enabled = true

    init(label: String, checked: Bool, onCheckedChange: @escaping (Bool) -> Void, subtitle: String? = nil,
         enabled: Bool = true) {
        self.label = label
        self.checked = checked
        self.onCheckedChange = onCheckedChange
        self.subtitle = subtitle
        self.enabled = enabled
    }

    var body: VNode {
        HStackNode(spacing: UiDimens.medium, insets: UIEdgeInsets(h: 0, v: UiDimens.xSmall)) {
            VStackNode(spacing: 2) {
                TextNode(label, font: VFont.bodyMedium, color: VColor.onSurface)
                if let s = subtitle {
                    TextNode(s, font: VFont.bodySmall, color: VColor.onSurfaceVariant)
                }
            }
            Flex()
            M3Switch(checked: checked, onCheckedChange: onCheckedChange, enabled: enabled)
        }
    }
}

/// ExposedDropdownMenuBox with an outlined read-only field. Options with a
/// delete handler can be long-pressed to delete (confirmation dialog).
struct LabeledDropdown: VNode {
    let label: String
    let selectedValue: String
    let options: [String]
    let onOptionSelected: (Int, String) -> Void
    var enabled = true
    var onDeleteOption: ((Int, String) -> Void)?
    var isOptionDeletable: ((Int, String) -> Bool)?

    init(label: String, selectedValue: String, options: [String], onOptionSelected: @escaping (Int, String) -> Void,
         enabled: Bool = true, onDeleteOption: ((Int, String) -> Void)? = nil,
         isOptionDeletable: ((Int, String) -> Bool)? = nil) {
        self.label = label
        self.selectedValue = selectedValue
        self.options = options
        self.onOptionSelected = onOptionSelected
        self.enabled = enabled
        self.onDeleteOption = onDeleteOption
        self.isOptionDeletable = isOptionDeletable
    }

    func makeView() -> UIView { return DropdownFieldView() }

    func update(_ view: UIView) {
        guard let v = view as? DropdownFieldView else { return }
        v.valueLabel.text = selectedValue
        v.valueLabel.textColor = VColor.onSurface
        v.floatingLabel.text = label
        v.floatingLabel.textColor = VColor.onSurfaceVariant
        v.floatingLabel.backgroundColor = VColor.surfaceContainerLow
        v.frameView.layer.borderColor = VColor.outline.cgColor
        v.arrow.tintColor = VColor.onSurfaceVariant
        v.arrow.image = VIcon.image("arrowtriangle.down.fill")
        v.alpha = enabled ? 1 : 0.38
        v.isUserInteractionEnabled = enabled
        let node = self
        v.onTap = { node.openMenu() }
    }

    private func openMenu() {
        let host = DialogHost.shared
        var id: UUID?
        let close = { if let id = id { host.dismiss(id) } }
        let onDelete = onDeleteOption
        let deletable = isOptionDeletable
        let select = onOptionSelected
        id = host.present(maxWidth: 420) {
            DropdownMenuDialog(
                title: self.label,
                options: self.options,
                selected: self.selectedValue,
                canDelete: { i, o in onDelete != nil && (deletable?(i, o) ?? true) },
                onSelect: { i, o in close(); select(i, o) },
                onLongPress: { i, o in
                    close()
                    showConfirmDialog(title: L("delete_file_title"), body: L("delete_file_message", o),
                                      confirmLabel: L("action_delete"), destructive: true) {
                        onDelete?(i, o)
                    }
                }
            )
        }
    }
}

final class DropdownFieldView: UIView {
    let frameView = UIView()
    let valueLabel = UILabel()
    let arrow = UIImageView()
    let floatingLabel = InsetLabel()
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        frameView.layer.cornerRadius = 4
        frameView.layer.borderWidth = 1
        valueLabel.font = VFont.bodyLarge
        valueLabel.lineBreakMode = .byTruncatingTail
        floatingLabel.font = VFont.bodySmall
        floatingLabel.insets = UIEdgeInsets(h: 4, v: 0)
        arrow.contentMode = .scaleAspectFit
        [frameView, valueLabel, arrow, floatingLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            frameView.topAnchor.constraint(equalTo: topAnchor, constant: 6 + UiDimens.xSmall),
            frameView.leadingAnchor.constraint(equalTo: leadingAnchor),
            frameView.trailingAnchor.constraint(equalTo: trailingAnchor),
            frameView.heightAnchor.constraint(equalToConstant: 56),
            bottomAnchor.constraint(equalTo: frameView.bottomAnchor, constant: UiDimens.xSmall),
            valueLabel.leadingAnchor.constraint(equalTo: frameView.leadingAnchor, constant: 16),
            valueLabel.centerYAnchor.constraint(equalTo: frameView.centerYAnchor),
            arrow.leadingAnchor.constraint(greaterThanOrEqualTo: valueLabel.trailingAnchor, constant: 8),
            arrow.trailingAnchor.constraint(equalTo: frameView.trailingAnchor, constant: -16),
            arrow.centerYAnchor.constraint(equalTo: frameView.centerYAnchor),
            arrow.widthAnchor.constraint(equalToConstant: 18),
            arrow.heightAnchor.constraint(equalToConstant: 18),
            floatingLabel.leadingAnchor.constraint(equalTo: frameView.leadingAnchor, constant: 12),
            floatingLabel.centerYAnchor.constraint(equalTo: frameView.topAnchor),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tapped() { onTap?() }
}

private struct DropdownMenuDialog: VComponent {
    let title: String
    let options: [String]
    let selected: String
    let canDelete: (Int, String) -> Bool
    let onSelect: (Int, String) -> Void
    let onLongPress: (Int, String) -> Void

    var body: VNode {
        VStackNode(insets: UIEdgeInsets(h: 0, v: UiDimens.medium), background: VColor.surfaceContainer,
                   cornerRadius: 4) {
            TextNode(title, font: VFont.labelLarge, color: VColor.onSurfaceVariant,
                     insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.medium))
            ScrollBox(maxHeight: 420) {
                for (index, option) in options.enumerated() {
                    HStackNode(insets: UIEdgeInsets(h: UiDimens.standard, v: 0), minHeight: UiDimens.switchSlotHeight,
                               onTap: { onSelect(index, option) },
                               onLongPress: canDelete(index, option) ? { vHaptic(); onLongPress(index, option) } : nil) {
                        TextNode(option, font: VFont.bodyLarge,
                                 color: option == selected ? VColor.primary : VColor.onSurface, expands: true)
                    }
                }
            }
        }
    }
}

// MARK: - PresetNameResolver

func resolvePresetName(_ preset: EqPreset) -> String {
    if let key = preset.nameKey, let res = BuiltinPresets.eqPresetNameRes[key] { return L(res) }
    return preset.name
}

func resolvePresetName(_ preset: DsPreset) -> String {
    if let key = preset.nameKey, let res = BuiltinPresets.dsPresetNameRes[key] { return L(res) }
    return preset.name
}
