// Port of ui/components/EqGraphView.kt (ViPER4Android).
//
// iOS 12 build: the curve is drawn with Core Graphics in a UIView.

import UIKit

private let dbMin: Float = -12
private let dbMax: Float = 12
private let dbGridLines: [Float] = [-12, -6, 0, 6, 12]

struct EqCurveGraph: VNode {
    let bands: [Float]
    let onClick: () -> Void
    var height: CGFloat = UiDimens.eqGraphHeight
    var bandCount = 10

    init(bands: [Float], onClick: @escaping () -> Void, height: CGFloat = UiDimens.eqGraphHeight,
         bandCount: Int = 10) {
        self.bands = bands
        self.onClick = onClick
        self.height = height
        self.bandCount = bandCount
    }

    func makeView() -> UIView { return EqGraphUIView() }

    func update(_ view: UIView) {
        guard let v = view as? EqGraphUIView else { return }
        v.setHeight(height)
        v.onClick = onClick
        let b = Array(bands.prefix(bandCount))
        if v.bands != b || v.bandCount != bandCount || v.themeDark != VTheme.isDark() {
            v.bands = b
            v.bandCount = bandCount
            v.themeDark = VTheme.isDark()
            v.backgroundColor = VColor.surfaceContainerHighest
            v.setNeedsDisplay()
        }
    }
}

final class EqGraphUIView: UIView {
    var bands: [Float] = []
    var bandCount = 10
    var themeDark = false
    var onClick: (() -> Void)?
    private var heightConstraint: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        layer.cornerRadius = UiDimens.large
        clipsToBounds = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setHeight(_ h: CGFloat) {
        if heightConstraint == nil {
            heightConstraint = heightAnchor.constraint(equalToConstant: h)
            heightConstraint?.isActive = true
        }
        heightConstraint?.constant = h
    }

    @objc private func tapped() { onClick?() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let size = bounds.size
        let paddingLeft = UiDimens.chipHeight
        let paddingRight = UiDimens.standard
        let paddingTop = UiDimens.iconLarge
        let paddingBottom = UiDimens.chipHeight
        let graphWidth = size.width - paddingLeft - paddingRight
        let graphHeight = size.height - paddingTop - paddingBottom
        let gridY: (Float) -> CGFloat = { db in paddingTop + graphHeight * CGFloat(1 - (db - dbMin) / (dbMax - dbMin)) }
        let freqLabels = BuiltinPresets.eqGraphLabelsForCount(bandCount)

        // Grid lines and dB labels (white, like the Android graph, on both themes).
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(25.0 / 255).cgColor)
        ctx.setLineWidth(1)
        for db in dbGridLines {
            ctx.move(to: CGPoint(x: paddingLeft, y: gridY(db)))
            ctx.addLine(to: CGPoint(x: size.width - paddingRight, y: gridY(db)))
        }
        ctx.strokePath()
        let gridAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: UiDimens.medium),
            .foregroundColor: UIColor.white.withAlphaComponent(120.0 / 255),
        ]
        for db in dbGridLines {
            let s = (db > 0 ? "+\(Int(db))" : (db == 0 ? "0" : "\(Int(db))")) as NSString
            let ts = s.size(withAttributes: gridAttrs)
            s.draw(at: CGPoint(x: paddingLeft - UiDimens.xSmall - ts.width, y: gridY(db) - ts.height / 2),
                   withAttributes: gridAttrs)
        }

        let hasCurve = bands.count >= bandCount && bandCount > 1
        guard hasCurve else { return }
        let points: [CGPoint] = bands.prefix(bandCount).enumerated().map { i, db in
            CGPoint(x: paddingLeft + graphWidth * CGFloat(i) / CGFloat(bandCount - 1),
                    y: paddingTop + graphHeight * CGFloat(1 - (db.coerceIn(dbMin, dbMax) - dbMin) / (dbMax - dbMin)))
        }
        let labelStep: Int
        switch bandCount {
        case 31: labelStep = 5
        case 25: labelStep = 4
        case 15: labelStep = 2
        default: labelStep = 1
        }
        let showValues = bandCount <= 15
        let radius = bandCount > 15 ? UiDimens.tiny : UiDimens.mini
        let primary = VColor.primary

        // Gradient fill under the curve.
        let curve = buildSplinePath(points)
        let fill = curve.mutableCopy()!
        fill.addLine(to: CGPoint(x: points.last!.x, y: paddingTop + graphHeight))
        fill.addLine(to: CGPoint(x: points.first!.x, y: paddingTop + graphHeight))
        fill.closeSubpath()
        ctx.saveGState()
        ctx.addPath(fill)
        ctx.clip()
        let colors = [primary.withAlphaComponent(0.35).cgColor, primary.withAlphaComponent(0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: paddingTop),
                                   end: CGPoint(x: 0, y: paddingTop + graphHeight), options: [])
        }
        ctx.restoreGState()

        ctx.addPath(curve)
        ctx.setStrokeColor(primary.cgColor)
        ctx.setLineWidth(UiDimens.tiny)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()

        let freqAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: bandCount > 15 ? UiDimens.graphLabelSmall : UiDimens.graphLabel),
            .foregroundColor: VColor.onSurfaceVariant,
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: UiDimens.medium, weight: .bold),
            .foregroundColor: primary,
        ]
        ctx.setFillColor(primary.cgColor)
        for (i, pt) in points.enumerated() {
            ctx.fillEllipse(in: CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2))
            if i % labelStep == 0 {
                let s = (freqLabels.indices.contains(i) ? freqLabels[i] : "") as NSString
                let ts = s.size(withAttributes: freqAttrs)
                // Bottom of the label at paddingTop + graphHeight + xLarge.
                s.draw(at: CGPoint(x: pt.x - ts.width / 2, y: paddingTop + graphHeight + UiDimens.xLarge - ts.height),
                       withAttributes: freqAttrs)
            }
            if showValues {
                let s = fmt("%.1f", Double(bands[i])) as NSString
                let ts = s.size(withAttributes: valueAttrs)
                s.draw(at: CGPoint(x: pt.x - ts.width / 2, y: pt.y - UiDimens.compact - ts.height),
                       withAttributes: valueAttrs)
            }
        }
    }

    private func buildSplinePath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        let n = points.count
        if n == 0 { return path }
        path.move(to: points[0])
        if n == 1 { return path }
        if n == 2 { path.addLine(to: points[1]); return path }
        let tension: CGFloat = 0.3
        let damping: CGFloat = 0.15
        for i in 0..<(n - 1) {
            let prev = points[max(0, i - 1)]
            let curr = points[i]
            let next = points[i + 1]
            let afterNext = points[min(n - 1, i + 2)]
            var t1 = tension
            if (curr.y <= prev.y && curr.y <= next.y) || (curr.y >= prev.y && curr.y >= next.y) { t1 = damping }
            var t2 = tension
            if (next.y <= curr.y && next.y <= afterNext.y) || (next.y >= curr.y && next.y >= afterNext.y) { t2 = damping }
            let cp1 = CGPoint(x: curr.x + (next.x - prev.x) * t1, y: curr.y + (next.y - prev.y) * t1)
            let cp2 = CGPoint(x: next.x - (afterNext.x - curr.x) * t2, y: next.y - (afterNext.y - curr.y) * t2)
            path.addCurve(to: next, control1: cp1, control2: cp2)
        }
        return path
    }
}

/// @State localBands of EqEditDialog, kept while the dialog is open.
final class BandsBox {
    var bands: [Float] = []
    var lastIncoming: [Float]?
}

/// Text + icon button ("Save", "Delete", "Reset" under the preset list).
struct IconTextButton: VNode {
    let icon: String
    let title: String
    var enabled = true
    let action: () -> Void

    init(icon: String, title: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.enabled = enabled
        self.action = action
    }

    func makeView() -> UIView {
        let b = ClosureButton(type: .custom)
        b.titleLabel?.font = VFont.labelLarge
        b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        b.titleEdgeInsets = UIEdgeInsets(top: 0, left: UiDimens.xSmall, bottom: 0, right: -UiDimens.xSmall)
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return b
    }

    func update(_ view: UIView) {
        guard let b = view as? ClosureButton else { return }
        let color = VColor.primary.withAlphaComponent(enabled ? 1 : 0.38)
        b.setTitle(title, for: .normal)
        b.setTitleColor(color, for: .normal)
        b.setImage(VIcon.image(icon).flatMap { vResize($0, 14) }, for: .normal)
        b.tintColor = color
        b.imageView?.tintColor = color
        b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12 + UiDimens.xSmall)
        b.isEnabled = enabled
        b.onTap = action
    }
}

/// A template image redrawn at `side` points (icons are 24 pt in the catalog).
func vResize(_ image: UIImage, _ side: CGFloat) -> UIImage {
    let size = CGSize(width: side, height: side)
    let r = UIGraphicsImageRenderer(size: size)
    return r.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.withRenderingMode(.alwaysTemplate)
}

struct EqEditDialog: VComponent {
    let bands: [Float]
    let onBandsChange: ([Double]) -> Void
    let presetId: Int64?
    let presets: [EqPreset]
    let onPresetSelect: (Int64) -> Void
    let onPresetAdd: (String) -> Void
    let onPresetDelete: (Int64) -> Void
    let onReset: () -> Void
    let onDismiss: () -> Void
    var bandCount = 10
    let local: BandsBox

    var body: VNode {
        // onAppear + onChange(of: bands)
        let incoming = Array(bands.prefix(bandCount))
        if local.lastIncoming != incoming {
            local.lastIncoming = incoming
            if incoming != local.bands { local.bands = incoming }
        }
        let presetNames = presets.map(resolvePresetName)
        let selectedPresetName = presets.first { $0.id == presetId }.map(resolvePresetName) ?? L("label_custom")
        let bandLabels = BuiltinPresets.eqBandLabelsForCount(bandCount)
        let onReset = self.onReset
        let onPresetSelect = self.onPresetSelect

        return VStackNode(insets: UIEdgeInsets(all: UiDimens.iconLarge), background: VColor.surfaceContainerHigh,
                          cornerRadius: UiDimens.dialogCornerRadius) {
            TextNode(L("section_equalizer"), font: VFont.titleMedium, color: VColor.onSurface,
                     insets: UIEdgeInsets(top: 0, left: 0, bottom: 16, right: 0))
            EqCurveGraph(bands: local.bands, onClick: {}, height: UiDimens.eqEditGraphHeight, bandCount: bandCount)
            Gap(height: UiDimens.large)
            LabeledDropdown(
                label: L("label_preset"), selectedValue: selectedPresetName, options: presetNames,
                onOptionSelected: { i, _ in onPresetSelect(presets[i].id) }
            )
            Gap(height: UiDimens.xSmall)
            HStackNode(spacing: UiDimens.medium) {
                IconTextButton(icon: "plus", title: L("action_save")) { self.showSave() }
                IconTextButton(icon: "trash", title: L("action_delete"), enabled: presetId != nil) {
                    if let id = presetId { self.confirmDelete(id) }
                }
                IconTextButton(icon: "arrow.counterclockwise", title: L("action_reset")) {
                    local.bands = local.bands.map { _ in 0 }
                    onReset()
                    VRenderer.setNeedsRender()
                }
                Flex()
            }
            Gap(height: UiDimens.medium)
            ScrollBox(maxHeight: UiDimens.eqBandListMaxHeight) {
                for (index, label) in bandLabels.enumerated() {
                    if index < local.bands.count {
                        bandRow(index, label)
                    }
                }
            }
            HStackNode(insets: UIEdgeInsets(top: 16, left: 0, bottom: 0, right: 0)) {
                Flex()
                M3Button(title: L("android_ok"), kind: .text, action: onDismiss)
            }
        }
    }

    private func applyBandChange(_ index: Int, _ newVal: Float) {
        guard local.bands.indices.contains(index) else { return }
        local.bands[index] = newVal.coerceIn(dbMin, dbMax)
        onBandsChange(local.bands.map { Double(fmt("%.1f", Double($0))) ?? Double($0) })
        VRenderer.setNeedsRender()
    }

    private func bandRow(_ index: Int, _ label: String) -> VNode {
        let value = local.bands[index]
        return HStackNode(minHeight: UiDimens.listRowHeight) {
            CustomNode("EqBandLabel", make: { () -> UILabel in
                let l = UILabel()
                l.font = VFont.bodySmall
                l.widthAnchor.constraint(equalToConstant: UiDimens.switchSlotHeight).isActive = true
                return l
            }, update: { l in
                l.text = label
                l.textColor = VColor.onSurface
            })
            M3Slider(value: value, range: dbMin...dbMax) { self.applyBandChange(index, $0) }
            Gap(width: UiDimens.large)
            CustomNode("EqBandValue", make: { () -> TapLabel in
                let l = TapLabel()
                l.font = VFont.bodySmall
                l.numberOfLines = 1
                l.widthAnchor.constraint(equalToConstant: UiDimens.valueColumnWidth).isActive = true
                return l
            }, update: { l in
                l.text = "\(fmt("%.1f", Double(value)))dB"
                l.textColor = VColor.primary
                l.onTap = {
                    showNumberInputDialog(
                        label: label,
                        edit: SliderEdit(displayValue: Double(self.local.bands.indices.contains(index) ? self.local.bands[index] : 0),
                                         displayRange: Double(dbMin)...Double(dbMax), decimals: 1, unit: "dB") {
                            self.applyBandChange(index, Float($0))
                        }
                    )
                }
            })
        }
    }

    private func showSave() {
        let onPresetAdd = self.onPresetAdd
        showInputDialog(title: L("preset_save_title"), initial: "", confirmLabel: L("android_ok"),
                        placeholder: L("preset_name_hint")) { name in onPresetAdd(name) }
    }

    private func confirmDelete(_ targetId: Int64) {
        let targetName = presets.first { $0.id == targetId }.map(resolvePresetName) ?? L("label_custom")
        let onPresetDelete = self.onPresetDelete
        showConfirmDialog(title: L("preset_delete_title"), body: L("preset_delete_confirm", targetName),
                          confirmLabel: L("action_delete"), destructive: true) {
            onPresetDelete(targetId)
        }
    }
}
