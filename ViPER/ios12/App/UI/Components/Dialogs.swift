// Port of ui/components/ConfirmDialog.kt, InputDialog.kt, DialogWidgets.kt and
// RichText.kt (ViPER4Android).
//
// Compose's Dialog() floats a card above the screen. Here DialogHost puts
// each dialog in its own layer over the window (scrim + card); its content is
// a node tree redrawn with the screen, so dialogs follow the live state.

import UIKit

final class DialogHost {
    static let shared = DialogHost()

    private struct Entry {
        let id: UUID
        let overlay: DialogOverlay
        let root: VRoot
        let onDismiss: () -> Void
    }

    private var stack: [Entry] = []
    private var toastLabel: InsetLabel?
    private var toastWork: DispatchWorkItem?

    /// Toast.makeText(...).show()
    func toast(_ text: String, long: Bool = false) {
        guard let window = vKeyWindow() else { return }
        toastWork?.cancel()
        let label: InsetLabel
        if let l = toastLabel {
            label = l
        } else {
            label = InsetLabel()
            label.insets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
            label.font = VFont.bodyMedium
            label.textColor = .white
            label.textAlignment = .center
            label.numberOfLines = 0
            label.backgroundColor = UIColor.black.withAlphaComponent(0.8)
            label.layer.cornerRadius = 18
            label.clipsToBounds = true
            label.isUserInteractionEnabled = false
            label.translatesAutoresizingMaskIntoConstraints = false
            toastLabel = label
        }
        label.text = text
        if label.superview !== window {
            label.removeFromSuperview()
            window.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: window.centerXAnchor),
                label.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 32),
                label.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -96),
            ])
        }
        window.bringSubviewToFront(label)
        label.alpha = 0
        UIView.animate(withDuration: 0.2) { label.alpha = 1 }
        let work = DispatchWorkItem { [weak label] in
            UIView.animate(withDuration: 0.2, animations: { label?.alpha = 0 }) { _ in label?.removeFromSuperview() }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (long ? 3.5 : 2.0), execute: work)
    }

    @discardableResult
    func present(maxWidth: CGFloat = 560, onDismiss: @escaping () -> Void = {},
                 _ content: @escaping () -> VNode) -> UUID {
        let id = UUID()
        guard let window = vKeyWindow() else { return id }
        window.endEditing(true)
        let root = VRoot { [content()] }
        let overlay = DialogOverlay(content: root.box, maxWidth: maxWidth)
        overlay.onScrimTap = { [weak self] in self?.dismiss(id) }
        stack.append(Entry(id: id, overlay: overlay, root: root, onDismiss: onDismiss))
        overlay.show(in: window)
        VRenderer.add(root)
        if let t = toastLabel, t.superview != nil { window.bringSubviewToFront(t) }
        return id
    }

    func dismiss(_ id: UUID) {
        guard let i = stack.firstIndex(where: { $0.id == id }) else { return }
        let e = stack.remove(at: i)
        VRenderer.remove(e.root)
        e.overlay.hide()
        e.onDismiss()
    }

    func dismissTop() {
        guard let e = stack.last else { return }
        dismiss(e.id)
    }
}

func vKeyWindow() -> UIWindow? {
    return UIApplication.shared.windows.first { $0.isKeyWindow } ?? UIApplication.shared.windows.first
}

/// Scrim + centred card that scrolls when taller than the screen, lifted
/// above the keyboard.
final class DialogOverlay: UIView {
    var onScrimTap: (() -> Void)?
    private let scrim = UIView()
    private let scroll = DialogScrollView()
    private var bottomLimit: NSLayoutConstraint!

    init(content: UIView, maxWidth: CGFloat) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        scrim.backgroundColor = UIColor.black.withAlphaComponent(0.32)
        scrim.translatesAutoresizingMaskIntoConstraints = false
        scrim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(scrimTapped)))
        addSubview(scrim)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsVerticalScrollIndicator = false
        scroll.keyboardDismissMode = .interactive
        addSubview(scroll)
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)

        let guide = safeAreaLayoutGuide
        bottomLimit = scroll.bottomAnchor.constraint(lessThanOrEqualTo: guide.bottomAnchor, constant: -24)
        let width = scroll.widthAnchor.constraint(equalTo: widthAnchor, constant: -40)
        width.priority = .defaultHigh
        let center = scroll.centerYAnchor.constraint(equalTo: guide.centerYAnchor)
        center.priority = .defaultLow
        let fit = scroll.heightAnchor.constraint(equalTo: content.heightAnchor)
        fit.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrim.topAnchor.constraint(equalTo: topAnchor),
            scrim.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrim.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.centerXAnchor.constraint(equalTo: centerXAnchor),
            scroll.widthAnchor.constraint(lessThanOrEqualToConstant: maxWidth),
            width,
            scroll.topAnchor.constraint(greaterThanOrEqualTo: guide.topAnchor, constant: 24),
            bottomLimit,
            center,
            fit,
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    func show(in window: UIWindow) {
        window.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: window.topAnchor),
            leadingAnchor.constraint(equalTo: window.leadingAnchor),
            trailingAnchor.constraint(equalTo: window.trailingAnchor),
            bottomAnchor.constraint(equalTo: window.bottomAnchor),
        ])
        alpha = 0
        UIView.animate(withDuration: 0.15) { self.alpha = 1 }
    }

    func hide() {
        endEditing(true)
        UIView.animate(withDuration: 0.15, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview() }
    }

    @objc private func scrimTapped() { onScrimTap?() }

    @objc private func keyboardChanged(_ note: Notification) {
        guard let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
              let window = window else { return }
        let overlap = max(0, window.bounds.maxY - frame.minY - window.safeAreaInsets.bottom)
        bottomLimit.constant = -24 - overlap
        UIView.animate(withDuration: 0.25) { self.layoutIfNeeded() }
    }
}

final class DialogScrollView: UIScrollView {
    /// Scroll gestures only when the content is taller than the card.
    override func layoutSubviews() {
        super.layoutSubviews()
        isScrollEnabled = contentSize.height > bounds.height + 1
    }
}

/// Dialog(...) { Surface(RoundedCornerShape(28), surfaceContainerHigh) { … } }
struct DialogSurface: VComponent {
    let children: [VNode]

    init(@VBuilder _ content: () -> [VNode]) { children = content() }

    var body: VNode {
        VStackNode(insets: UIEdgeInsets(all: UiDimens.iconLarge), background: VColor.surfaceContainerHigh,
                   cornerRadius: UiDimens.dialogCornerRadius) { children }
    }
}

/// Title row with the close (X) button used by every custom dialog.
struct DialogTitleRow: VComponent {
    let title: String
    let onClose: () -> Void

    var body: VNode {
        HStackNode {
            TextNode(title, font: VFont.titleMedium, color: VColor.onSurface, expands: true)
            IconButton(symbol: "xmark", size: 18, tint: VColor.onSurfaceVariant, box: 40, action: onClose)
        }
    }
}

/// A plain icon button (Button { Image(systemName:) }).
struct IconButton: VNode {
    let symbol: String
    var size: CGFloat = 19
    var tint: UIColor = VColor.onSurfaceVariant
    var box: CGFloat = 44
    var background: UIColor?
    var backgroundSize: CGFloat = 0
    var enabled = true
    var accessibilityLabel: String?
    let action: () -> Void

    init(symbol: String, size: CGFloat = 19, tint: UIColor = VColor.onSurfaceVariant, box: CGFloat = 44,
         background: UIColor? = nil, backgroundSize: CGFloat = 0, enabled: Bool = true,
         accessibilityLabel: String? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.size = size
        self.tint = tint
        self.box = box
        self.background = background
        self.backgroundSize = backgroundSize
        self.enabled = enabled
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    func makeView() -> UIView { return IconButtonView() }

    func update(_ view: UIView) {
        guard let b = view as? IconButtonView else { return }
        b.configure(image: VIcon.image(symbol), size: size, tint: tint, box: box,
                    background: background, backgroundSize: backgroundSize)
        b.isEnabled = enabled
        b.alpha = enabled ? 1 : 0.38
        b.accessibilityLabel = accessibilityLabel
        b.onTap = action
    }
}

final class IconButtonView: ClosureButton {
    private let circle = UIView()
    private let icon = UIImageView()
    private var boxW: NSLayoutConstraint!
    private var boxH: NSLayoutConstraint!
    private var iconW: NSLayoutConstraint!
    private var iconH: NSLayoutConstraint!
    private var circleW: NSLayoutConstraint!
    private var circleH: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        circle.isUserInteractionEnabled = false
        icon.isUserInteractionEnabled = false
        icon.contentMode = .scaleAspectFit
        [circle, icon].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        boxW = widthAnchor.constraint(equalToConstant: 44)
        boxH = heightAnchor.constraint(equalToConstant: 44)
        iconW = icon.widthAnchor.constraint(equalToConstant: 19)
        iconH = icon.heightAnchor.constraint(equalToConstant: 19)
        circleW = circle.widthAnchor.constraint(equalToConstant: 0)
        circleH = circle.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            boxW, boxH, iconW, iconH, circleW, circleH,
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            circle.centerXAnchor.constraint(equalTo: centerXAnchor),
            circle.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(image: UIImage?, size: CGFloat, tint: UIColor, box: CGFloat,
                   background: UIColor?, backgroundSize: CGFloat) {
        icon.image = image
        icon.tintColor = tint
        iconW.constant = size
        iconH.constant = size
        boxW.constant = box
        boxH.constant = box
        circle.backgroundColor = background
        circleW.constant = background == nil ? 0 : backgroundSize
        circleH.constant = background == nil ? 0 : backgroundSize
        circle.layer.cornerRadius = backgroundSize / 2
    }

    override var isHighlighted: Bool {
        didSet { icon.alpha = isHighlighted ? 0.5 : 1 }
    }
}

/// FilledTonalButton / Button / destructive Button
struct M3Button: VNode {
    enum Kind { case filled, tonal, destructive, text, outlined }

    let title: String
    var kind: Kind = .filled
    var enabled = true
    /// Text colour override (outlined "Clear all" in red).
    var textColor: UIColor?
    let action: () -> Void

    init(title: String, kind: Kind = .filled, enabled: Bool = true, textColor: UIColor? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.enabled = enabled
        self.textColor = textColor
        self.action = action
    }

    func makeView() -> UIView {
        let b = ClosureButton(type: .system)
        b.titleLabel?.font = VFont.labelLarge
        b.titleLabel?.lineBreakMode = .byTruncatingTail
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        b.layer.cornerRadius = 20
        return b
    }

    func update(_ view: UIView) {
        guard let b = view as? ClosureButton else { return }
        b.setTitle(title, for: .normal)
        let fg = (textColor ?? foreground).withAlphaComponent(enabled ? 1 : 0.38)
        b.setTitleColor(fg, for: .normal)
        b.tintColor = fg
        switch kind {
        case .text:
            b.backgroundColor = .clear
            b.layer.borderWidth = 0
        case .outlined:
            b.backgroundColor = .clear
            b.layer.borderWidth = 1
            b.layer.borderColor = VColor.outline.cgColor
        default:
            b.backgroundColor = background.withAlphaComponent(enabled ? 1 : 0.12)
            b.layer.borderWidth = 0
        }
        b.contentEdgeInsets = UIEdgeInsets(top: 0, left: kind == .text ? 12 : 24, bottom: 0,
                                           right: kind == .text ? 12 : 24)
        let hug: UILayoutPriority = kind == .text ? .required : UILayoutPriority(10)
        b.setContentHuggingPriority(hug, for: .horizontal)
        b.isEnabled = enabled
        b.onTap = action
    }

    private var foreground: UIColor {
        switch kind {
        case .filled: return VColor.onPrimary
        case .tonal: return VColor.onSecondaryContainer
        case .destructive: return VColor.onErrorContainer
        case .text, .outlined: return VColor.primary
        }
    }

    private var background: UIColor {
        switch kind {
        case .filled: return VColor.primary
        case .tonal: return VColor.secondaryContainer
        case .destructive: return VColor.errorContainer
        case .text, .outlined: return .clear
        }
    }
}

/// Two buttons side by side, same width (HStack of M3Button).
struct ButtonRow: VComponent {
    let buttons: [VNode]

    init(@VBuilder _ content: () -> [VNode]) { buttons = content() }

    var body: VNode {
        CustomNode("ButtonRow", make: { () -> StackBox in
            let b = StackBox(axis: .horizontal)
            b.stack.distribution = .fillEqually
            return b
        }, update: { [buttons] box in
            box.apply(spacing: UiDimens.medium, alignment: .fill, insets: .zero, background: nil, cornerRadius: 0)
            vreconcile(box.stack, buttons)
        })
    }
}

// MARK: - ConfirmDialog

struct ConfirmDialog: VComponent {
    let title: String
    let body_: String
    let confirmLabel: String
    let onConfirm: () -> Void
    let onDismiss: () -> Void
    var dismissLabel = L("android_cancel")
    var destructive = false

    init(title: String, body: String, confirmLabel: String, onConfirm: @escaping () -> Void,
         onDismiss: @escaping () -> Void, dismissLabel: String = L("android_cancel"), destructive: Bool = false) {
        self.title = title
        body_ = body
        self.confirmLabel = confirmLabel
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        self.dismissLabel = dismissLabel
        self.destructive = destructive
    }

    var body: VNode {
        DialogSurface {
            DialogTitleRow(title: title, onClose: onDismiss)
            TextNode(body_, font: VFont.bodyMedium, color: VColor.onSurfaceVariant,
                     insets: UIEdgeInsets(top: UiDimens.medium, left: 0, bottom: UiDimens.iconLarge, right: 0))
            ButtonRow {
                M3Button(title: dismissLabel, kind: .tonal, action: onDismiss)
                M3Button(title: confirmLabel, kind: destructive ? .destructive : .filled, action: onConfirm)
            }
        }
    }
}

// MARK: - InputDialog

/// Text typed in a dialog; it lives as long as the dialog (SwiftUI @State).
final class TextBox {
    var text: String
    init(_ text: String) { self.text = text }
}

struct InputDialog: VComponent {
    let title: String
    let confirmLabel: String
    let onConfirm: (String) -> Void
    let onDismiss: () -> Void
    var dismissLabel = L("android_cancel")
    var bodyText: String?
    var placeholder = ""
    var keyboard: UIKeyboardType = .default
    let value: TextBox

    init(title: String, value: TextBox, confirmLabel: String, onConfirm: @escaping (String) -> Void,
         onDismiss: @escaping () -> Void, dismissLabel: String = L("android_cancel"), body: String? = nil,
         placeholder: String = "") {
        self.title = title
        self.value = value
        self.confirmLabel = confirmLabel
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        self.dismissLabel = dismissLabel
        bodyText = body
        self.placeholder = placeholder
    }

    private var trimmed: String { return value.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: VNode {
        DialogSurface {
            DialogTitleRow(title: title, onClose: onDismiss)
            if let b = bodyText {
                TextNode(b, font: VFont.bodyMedium, color: VColor.onSurfaceVariant,
                         insets: UIEdgeInsets(top: UiDimens.medium, left: 0, bottom: 0, right: 0))
            }
            Gap(height: UiDimens.standard)
            OutlinedTextField(text: value, placeholder: placeholder, keyboard: keyboard, autofocus: true)
            Gap(height: UiDimens.iconLarge)
            ButtonRow {
                M3Button(title: dismissLabel, kind: .tonal, action: onDismiss)
                M3Button(title: confirmLabel, enabled: !trimmed.isEmpty) {
                    let t = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { onConfirm(t) }
                }
            }
        }
    }
}

/// Opens an InputDialog and closes it after the confirm action.
func showInputDialog(title: String, initial: String, confirmLabel: String, placeholder: String = "",
                     body: String? = nil, onConfirm: @escaping (String) -> Void) {
    let host = DialogHost.shared
    let box = TextBox(initial)
    var id: UUID?
    let close = { if let id = id { host.dismiss(id) } }
    id = host.present {
        InputDialog(title: title, value: box, confirmLabel: confirmLabel,
                    onConfirm: { onConfirm($0); close() }, onDismiss: close, body: body, placeholder: placeholder)
    }
}

/// Opens a ConfirmDialog; the confirm action runs after it closes.
func showConfirmDialog(title: String, body: String, confirmLabel: String, destructive: Bool = false,
                       onConfirm: @escaping () -> Void) {
    let host = DialogHost.shared
    var id: UUID?
    let close = { if let id = id { host.dismiss(id) } }
    id = host.present {
        ConfirmDialog(title: title, body: body, confirmLabel: confirmLabel,
                      onConfirm: { close(); onConfirm() }, onDismiss: close, destructive: destructive)
    }
}

struct OutlinedTextField: VNode {
    let text: TextBox
    var label: String?
    var placeholder = ""
    var keyboard: UIKeyboardType = .default
    var isError = false
    var suffix: String?
    var supportingText: String?
    var autofocus = false
    var font: UIFont = VFont.bodyLarge
    var height: CGFloat = 56

    func makeView() -> UIView { return OutlinedFieldView() }

    func update(_ view: UIView) {
        guard let v = view as? OutlinedFieldView else { return }
        v.configure(self)
    }
}

final class OutlinedFieldView: UIView, UITextFieldDelegate {
    private let labelView = UILabel()
    private let frameView = UIView()
    private let field = UITextField()
    private let suffixLabel = UILabel()
    private let supporting = UILabel()
    private var heightConstraint: NSLayoutConstraint!
    private var box: TextBox?
    private var didAutofocus = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = UIStackView(arrangedSubviews: [labelView, frameView, supporting])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        labelView.font = VFont.bodySmall
        supporting.font = VFont.bodySmall
        supporting.numberOfLines = 0
        frameView.layer.cornerRadius = 4
        frameView.layer.borderWidth = 1
        let row = UIStackView(arrangedSubviews: [field, suffixLabel])
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        frameView.addSubview(row)
        field.autocorrectionType = .no
        field.clearButtonMode = .never
        field.delegate = self
        field.addTarget(self, action: #selector(edited), for: .editingChanged)
        suffixLabel.setContentHuggingPriority(.required, for: .horizontal)
        heightConstraint = frameView.heightAnchor.constraint(equalToConstant: 56)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightConstraint,
            row.leadingAnchor.constraint(equalTo: frameView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: frameView.trailingAnchor, constant: -16),
            row.centerYAnchor.constraint(equalTo: frameView.centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ n: OutlinedTextField) {
        let fresh = box !== n.text
        box = n.text
        if fresh || !field.isFirstResponder, field.text != n.text.text { field.text = n.text.text }
        field.placeholder = n.placeholder
        field.keyboardType = n.keyboard
        field.autocapitalizationType = n.keyboard == .default ? .sentences : .none
        field.font = n.font
        field.textColor = VColor.onSurface
        field.tintColor = VColor.primary
        labelView.text = n.label
        labelView.isHidden = n.label == nil
        labelView.textColor = n.isError ? VColor.error : VColor.onSurfaceVariant
        suffixLabel.text = n.suffix
        suffixLabel.isHidden = n.suffix == nil
        suffixLabel.font = n.font
        suffixLabel.textColor = VColor.onSurfaceVariant
        supporting.text = n.supportingText
        supporting.isHidden = n.supportingText == nil
        supporting.textColor = n.isError ? VColor.error : VColor.onSurfaceVariant
        frameView.layer.borderColor = (n.isError ? VColor.error : VColor.outline).cgColor
        heightConstraint.constant = n.height
        if n.autofocus, !didAutofocus {
            didAutofocus = true
            DispatchQueue.main.async { [weak self] in self?.field.becomeFirstResponder() }
        }
    }

    @objc private func edited() {
        box?.text = field.text ?? ""
        VRenderer.setNeedsRender()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

// MARK: - DialogWidgets

struct DialogSectionLabel: VComponent {
    let label: String
    var body: VNode {
        TextNode(label, font: VFont.labelLarge, color: VColor.primary,
                 insets: UIEdgeInsets(top: UiDimens.standard, left: UiDimens.medium, bottom: UiDimens.compact, right: 0))
    }
}

struct DialogCard: VComponent {
    let children: [VNode]
    init(@VBuilder _ content: () -> [VNode]) { children = content() }
    var body: VNode {
        VStackNode(background: VColor.surfaceContainerLow, cornerRadius: UiDimens.standard) { children }
    }
}

/// DialogListCard: a card whose LazyColumn content is capped at maxHeight.
struct DialogListCard: VComponent {
    var maxHeight: CGFloat = UiDimens.dialogListMaxHeight
    let children: [VNode]
    init(maxHeight: CGFloat = UiDimens.dialogListMaxHeight, @VBuilder _ content: () -> [VNode]) {
        self.maxHeight = maxHeight
        children = content()
    }
    var body: VNode {
        DialogCard { ScrollBox(maxHeight: maxHeight) { children } }
    }
}

struct DialogEmptyState: VComponent {
    let text: String
    var body: VNode {
        TextNode(text, font: VFont.bodyMedium, color: VColor.onSurfaceVariant, align: .center,
                 insets: UIEdgeInsets(h: 0, v: UiDimens.iconLarge))
    }
}

struct RowDivider: VNode {
    func makeView() -> UIView {
        let outer = UIView()
        let line = UIView()
        line.tag = 1
        line.translatesAutoresizingMaskIntoConstraints = false
        outer.addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: outer.topAnchor),
            line.bottomAnchor.constraint(equalTo: outer.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: outer.leadingAnchor, constant: UiDimens.standard),
            line.trailingAnchor.constraint(equalTo: outer.trailingAnchor, constant: -UiDimens.standard),
            line.heightAnchor.constraint(equalToConstant: 1),
        ])
        return outer
    }

    func update(_ view: UIView) { view.viewWithTag(1)?.backgroundColor = VColor.outlineVariant }
}

struct ToggleRow: VComponent {
    let label: String
    let checked: Bool
    let onCheckedChange: (Bool) -> Void
    var subtitle: String?

    var body: VNode {
        HStackNode(spacing: UiDimens.standard, insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.large)) {
            VStackNode(spacing: 2) {
                TextNode(label, font: VFont.bodyLarge, color: VColor.onSurface, lines: 1)
                if let s = subtitle {
                    TextNode(s, font: VFont.bodySmall, color: VColor.onSurfaceVariant, lines: 2)
                }
            }
            Flex()
            M3Switch(checked: checked, onCheckedChange: onCheckedChange)
        }
    }
}

struct NavRow: VComponent {
    let label: String
    let onClick: () -> Void
    var subtitle: String?
    var leadingIcon: String?
    var statusColor: UIColor?

    init(label: String, onClick: @escaping () -> Void, subtitle: String? = nil, leadingIcon: String? = nil,
         statusColor: UIColor? = nil) {
        self.label = label
        self.onClick = onClick
        self.subtitle = subtitle
        self.leadingIcon = leadingIcon
        self.statusColor = statusColor
    }

    var body: VNode {
        HStackNode(insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.large), onTap: onClick) {
            if let icon = leadingIcon {
                IconNode(icon, size: 20, tint: VColor.onSurfaceVariant, box: UiDimens.iconLarge)
                Gap(width: UiDimens.large)
            }
            VStackNode(spacing: 2) {
                HStackNode(spacing: UiDimens.compact) {
                    if let c = statusColor { Dot(color: c, size: UiDimens.medium) }
                    TextNode(label, font: VFont.bodyLarge, color: VColor.onSurface, lines: 1)
                }
                if let s = subtitle {
                    TextNode(s, font: VFont.bodySmall, color: VColor.onSurfaceVariant)
                }
            }
            Flex()
            IconNode("chevron.right", size: 14, tint: VColor.onSurfaceVariant)
        }
    }
}

struct ActionRow: VComponent {
    let label: String
    let subtitle: String
    let onClick: () -> Void
    var icon = "square.and.arrow.down"

    var body: VNode {
        HStackNode(spacing: UiDimens.large, insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.large),
                   onTap: onClick) {
            IconNode(icon, size: 18, tint: VColor.primary, box: UiDimens.iconMedium)
            VStackNode(spacing: 2) {
                TextNode(label, font: VFont.bodyLarge, color: VColor.onSurface, lines: 1)
                TextNode(subtitle, font: VFont.bodySmall, color: VColor.onSurfaceVariant, lines: 2)
            }
            Flex()
        }
    }
}

struct InfoRow: VComponent {
    let label: String
    let value: String
    var onClick: (() -> Void)?

    init(label: String, value: String, onClick: (() -> Void)? = nil) {
        self.label = label
        self.value = value
        self.onClick = onClick
    }

    var body: VNode {
        HStackNode(spacing: UiDimens.standard, insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.large),
                   onTap: onClick) {
            TextNode(label, font: VFont.bodyMedium, color: VColor.onSurfaceVariant)
            TextNode(value, font: VFont.bodyMedium, color: VColor.onSurface, lines: 2, align: .right, expands: true)
        }
    }
}

struct IndicatorInfoRow: VComponent {
    let label: String
    let indicatorColor: UIColor

    var body: VNode {
        HStackNode(insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.large)) {
            TextNode(label, font: VFont.bodyMedium, color: VColor.onSurfaceVariant)
            Flex()
            Dot(color: indicatorColor, size: UiDimens.medium)
        }
    }
}

/// Circle().fill(color).frame(width: size, height: size)
struct Dot: VNode {
    let color: UIColor
    let size: CGFloat

    func makeView() -> UIView { return FixedSizeView() }

    func update(_ view: UIView) {
        guard let v = view as? FixedSizeView else { return }
        v.set(width: size, height: size)
        v.backgroundColor = color
        v.layer.cornerRadius = size / 2
    }
}

struct IconActionItem: VComponent {
    let icon: String
    let label: String
    let onClick: () -> Void
    var enabled = true
    var tint: UIColor = VColor.onSurfaceVariant

    init(icon: String, label: String, onClick: @escaping () -> Void, enabled: Bool = true,
         tint: UIColor = VColor.onSurfaceVariant) {
        self.icon = icon
        self.label = label
        self.onClick = onClick
        self.enabled = enabled
        self.tint = tint
    }

    var body: VNode {
        let c = tint.withAlphaComponent(enabled ? 1 : 0.38)
        return VStackNode(spacing: UiDimens.xSmall, alignment: .center, insets: UIEdgeInsets(all: UiDimens.medium),
                          onTap: enabled ? onClick : nil) {
            IconNode(icon, size: 18, tint: c, box: UiDimens.iconMedium)
            TextNode(label, font: VFont.labelSmall, color: c, lines: 1, align: .center)
        }
    }
}

/// Row of IconActionItem spread evenly (Spacer() between each in SwiftUI):
/// the items get equal columns.
struct DialogIconActionRow: VNode {
    let children: [VNode]
    init(@VBuilder _ content: () -> [VNode]) { children = content() }

    func makeView() -> UIView {
        let b = StackBox(axis: .horizontal)
        b.stack.distribution = .fillEqually
        return b
    }

    func update(_ view: UIView) {
        guard let b = view as? StackBox else { return }
        b.apply(spacing: 0, alignment: .center, insets: UIEdgeInsets(h: 0, v: UiDimens.medium), background: nil,
                cornerRadius: 0)
        vreconcile(b.stack, children)
    }
}

// MARK: - RichText (AnnotatedString.fromHtml for <b> and <br>)

enum RichText {
    static func parse(_ html: String, font: UIFont = VFont.bodyMedium,
                      color: UIColor = VColor.onSurfaceVariant) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let bold = UIFont.systemFont(ofSize: font.pointSize, weight: .bold)
        var isBold = false
        var rest = Substring(html.replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n"))
        while !rest.isEmpty {
            if rest.hasPrefix("<b>") { isBold = true; rest = rest.dropFirst(3); continue }
            if rest.hasPrefix("</b>") { isBold = false; rest = rest.dropFirst(4); continue }
            let next = rest.firstIndex(of: "<") ?? rest.endIndex
            let chunkEnd = next == rest.startIndex ? rest.index(after: next) : next
            out.append(NSAttributedString(string: String(rest[rest.startIndex..<chunkEnd]),
                                          attributes: [.font: isBold ? bold : font, .foregroundColor: color]))
            rest = rest[chunkEnd...]
        }
        return out
    }
}

// MARK: - Switch (Material 3 look)

struct M3Switch: VNode {
    let checked: Bool
    let onCheckedChange: (Bool) -> Void
    var enabled = true

    init(checked: Bool, onCheckedChange: @escaping (Bool) -> Void, enabled: Bool = true) {
        self.checked = checked
        self.onCheckedChange = onCheckedChange
        self.enabled = enabled
    }

    func makeView() -> UIView { return ClosureSwitch() }

    func update(_ view: UIView) {
        guard let s = view as? ClosureSwitch else { return }
        s.onTintColor = VColor.primary
        if s.isOn != checked { s.setOn(checked, animated: s.window != nil) }
        s.isEnabled = enabled
        s.onChange = onCheckedChange
    }
}
