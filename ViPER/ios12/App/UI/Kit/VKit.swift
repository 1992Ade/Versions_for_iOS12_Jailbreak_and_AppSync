// ViPER Player for iOS 12 — a small declarative layer over UIKit.
//
// SwiftUI starts at iOS 13. To keep the ViPER screen as close as possible to
// the main version (App/UI in 1992Ade/viper-ios), the screens are written the
// same way: a `body` built from nodes with a result builder (if / for / let
// work as in a SwiftUI body). Each render rebuilds the cheap node structs and
// updates the existing UIKit views in place (same position + same kind of
// node = same view), so sliders being dragged and text being typed keep their
// state. Values that SwiftUI keeps in @State live in VState.

import UIKit
import ObjectiveC

// MARK: - Nodes

protocol VNode {
    /// Two nodes with the same key can share a view (update in place).
    var reuseKey: String { get }
    func makeView() -> UIView
    func update(_ view: UIView)
}

extension VNode {
    var reuseKey: String { return String(describing: type(of: self)) }
}

/// A node made of other nodes (SwiftUI's `body`).
protocol VComponent: VNode {
    var body: VNode { get }
}

extension VComponent {
    var reuseKey: String { return vresolve(body).reuseKey }
    func makeView() -> UIView { return vresolve(body).makeView() }
    func update(_ view: UIView) { vresolve(body).update(view) }
}

/// Follows `body` down to the node that owns a view.
func vresolve(_ node: VNode) -> VNode {
    var n = node
    var depth = 0
    while let c = n as? VComponent, depth < 64 {
        n = c.body
        depth += 1
    }
    return n
}

@resultBuilder
enum VBuilder {
    static func buildBlock(_ parts: [VNode]...) -> [VNode] { return parts.flatMap { $0 } }
    static func buildExpression(_ node: VNode) -> [VNode] { return [node] }
    static func buildExpression(_ nodes: [VNode]) -> [VNode] { return nodes }
    static func buildExpression(_ group: Group) -> [VNode] { return group.children }
    static func buildOptional(_ nodes: [VNode]?) -> [VNode] { return nodes ?? [] }
    static func buildEither(first nodes: [VNode]) -> [VNode] { return nodes }
    static func buildEither(second nodes: [VNode]) -> [VNode] { return nodes }
    static func buildArray(_ nodes: [[VNode]]) -> [VNode] { return nodes.flatMap { $0 } }
}

/// SwiftUI's Group: its children go straight into the parent.
struct Group {
    let children: [VNode]
    init(@VBuilder _ content: () -> [VNode]) { children = content() }
}

/// Nothing (SwiftUI's EmptyView).
struct EmptyNode: VNode {
    func makeView() -> UIView { return UIView() }
    func update(_ view: UIView) { view.isHidden = true }
}

// MARK: - Reconciliation

private var vKeyAssoc = 0

extension UIView {
    /// Reuse key of the node that made this view.
    var vKey: String? {
        get { return objc_getAssociatedObject(self, &vKeyAssoc) as? String }
        set { objc_setAssociatedObject(self, &vKeyAssoc, newValue, .OBJC_ASSOCIATION_COPY_NONATOMIC) }
    }
}

/// Makes `stack` show `nodes`, keeping the views that can be updated.
func vreconcile(_ stack: UIStackView, _ nodes: [VNode]) {
    let leaves = nodes.map(vresolve)
    var current = stack.arrangedSubviews
    for (i, node) in leaves.enumerated() {
        let key = node.reuseKey
        if i < current.count, current[i].vKey == key {
            node.update(current[i])
            continue
        }
        let view = node.makeView()
        view.vKey = key
        node.update(view)
        if i < current.count {
            let old = current[i]
            stack.removeArrangedSubview(old)
            old.removeFromSuperview()
            stack.insertArrangedSubview(view, at: i)
            current[i] = view
        } else {
            stack.addArrangedSubview(view)
            current.append(view)
        }
    }
    while stack.arrangedSubviews.count > leaves.count, let last = stack.arrangedSubviews.last {
        stack.removeArrangedSubview(last)
        last.removeFromSuperview()
    }
}

// MARK: - Rendering

/// A tree of nodes drawn into a stack (the screen, each open dialog).
final class VRoot {
    let box: StackBox
    private let build: () -> [VNode]

    init(axis: NSLayoutConstraint.Axis = .vertical, _ build: @escaping () -> [VNode]) {
        box = StackBox(axis: axis)
        self.build = build
    }

    func render() { vreconcile(box.stack, build()) }
}

enum VRenderer {
    private static var roots: [VRoot] = []
    private static var pending = false

    static func add(_ root: VRoot) {
        roots.append(root)
        root.render()
    }

    static func remove(_ root: VRoot) { roots.removeAll { $0 === root } }

    /// Redraws every root on the next run-loop turn (coalesced).
    static func setNeedsRender() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async {
            pending = false
            roots.forEach { $0.render() }
        }
    }
}

/// What SwiftUI keeps in @State: small values, keyed by name.
enum VState {
    private static var values: [String: Any] = [:]

    static func get<T>(_ key: String, _ def: T) -> T { return values[key] as? T ?? def }

    static func set<T>(_ key: String, _ value: T) {
        values[key] = value
        VRenderer.setNeedsRender()
    }

    static func clear(prefix: String) {
        for k in values.keys where k.hasPrefix(prefix) { values.removeValue(forKey: k) }
    }
}

// MARK: - Icons

/// SF Symbols (iOS 13) replaced by Material Design Icons in the asset catalog
/// ("vi_<symbol name with _ for .>", template images, 24 pt).
enum VIcon {
    private static var cache: [String: UIImage] = [:]

    static func image(_ symbol: String) -> UIImage? {
        if let i = cache[symbol] { return i }
        let name = "vi_" + symbol.replacingOccurrences(of: ".", with: "_")
        let i = UIImage(named: name)?.withRenderingMode(.alwaysTemplate)
        cache[symbol] = i
        return i
    }
}

// MARK: - Containers

/// A UIStackView inside a view that can have insets, a background, rounded
/// corners, a tap and a long press.
class StackBox: UIView, UIGestureRecognizerDelegate {
    let stack = UIStackView()
    private var top: NSLayoutConstraint!
    private var leading: NSLayoutConstraint!
    private var bottom: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    private var tapRecognizer: UITapGestureRecognizer?
    private var longRecognizer: UILongPressGestureRecognizer?

    init(axis: NSLayoutConstraint.Axis) {
        super.init(frame: .zero)
        stack.axis = axis
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        top = stack.topAnchor.constraint(equalTo: topAnchor)
        leading = stack.leadingAnchor.constraint(equalTo: leadingAnchor)
        bottom = bottomAnchor.constraint(equalTo: stack.bottomAnchor)
        trailing = trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        NSLayoutConstraint.activate([top, leading, bottom, trailing])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func apply(spacing: CGFloat, alignment: UIStackView.Alignment, insets: UIEdgeInsets,
               background: UIColor?, cornerRadius: CGFloat, alpha: CGFloat = 1) {
        stack.spacing = spacing
        stack.alignment = alignment
        top.constant = insets.top
        leading.constant = insets.left
        bottom.constant = insets.bottom
        trailing.constant = insets.right
        backgroundColor = background
        layer.cornerRadius = cornerRadius
        clipsToBounds = cornerRadius > 0
        self.alpha = alpha
    }

    func setGestures(tap: (() -> Void)?, longPress: (() -> Void)?) {
        onTap = tap
        onLongPress = longPress
        if tap != nil, tapRecognizer == nil {
            let r = UITapGestureRecognizer(target: self, action: #selector(tapped))
            r.cancelsTouchesInView = false
            r.delegate = self
            addGestureRecognizer(r)
            tapRecognizer = r
        }
        if longPress != nil, longRecognizer == nil {
            let r = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
            r.delegate = self
            addGestureRecognizer(r)
            longRecognizer = r
        }
        tapRecognizer?.isEnabled = tap != nil
        longRecognizer?.isEnabled = longPress != nil
    }

    @objc private func tapped() { onTap?() }

    @objc private func longPressed(_ r: UILongPressGestureRecognizer) {
        if r.state == .began { onLongPress?() }
    }

    /// Like SwiftUI: a switch, button or slider inside the row keeps its own
    /// touches, and an inner tappable row wins over this one.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let cur = v, cur !== self {
            if cur is UIControl { return false }
            if let box = cur as? StackBox {
                if g is UITapGestureRecognizer, box.onTap != nil { return false }
                if g is UILongPressGestureRecognizer, box.onLongPress != nil { return false }
            }
            if cur is TapLabel, (cur as! TapLabel).onTap != nil, g is UITapGestureRecognizer { return false }
            v = cur.superview
        }
        return true
    }
}

struct VStackNode: VNode {
    var spacing: CGFloat = 0
    var alignment: UIStackView.Alignment = .fill
    var insets: UIEdgeInsets = .zero
    var background: UIColor?
    var cornerRadius: CGFloat = 0
    var alpha: CGFloat = 1
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    let children: [VNode]

    init(spacing: CGFloat = 0, alignment: UIStackView.Alignment = .fill, insets: UIEdgeInsets = .zero,
         background: UIColor? = nil, cornerRadius: CGFloat = 0, alpha: CGFloat = 1,
         onTap: (() -> Void)? = nil, onLongPress: (() -> Void)? = nil,
         @VBuilder _ content: () -> [VNode]) {
        self.spacing = spacing
        self.alignment = alignment
        self.insets = insets
        self.background = background
        self.cornerRadius = cornerRadius
        self.alpha = alpha
        self.onTap = onTap
        self.onLongPress = onLongPress
        children = content()
    }

    func makeView() -> UIView { return StackBox(axis: .vertical) }

    func update(_ view: UIView) {
        guard let box = view as? StackBox else { return }
        box.apply(spacing: spacing, alignment: alignment, insets: insets, background: background,
                  cornerRadius: cornerRadius, alpha: alpha)
        box.setGestures(tap: onTap, longPress: onLongPress)
        vreconcile(box.stack, children)
    }
}

struct HStackNode: VNode {
    var spacing: CGFloat = 0
    var alignment: UIStackView.Alignment = .center
    var insets: UIEdgeInsets = .zero
    var background: UIColor?
    var cornerRadius: CGFloat = 0
    var alpha: CGFloat = 1
    var minHeight: CGFloat = 0
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    let children: [VNode]

    init(spacing: CGFloat = 0, alignment: UIStackView.Alignment = .center, insets: UIEdgeInsets = .zero,
         background: UIColor? = nil, cornerRadius: CGFloat = 0, alpha: CGFloat = 1, minHeight: CGFloat = 0,
         onTap: (() -> Void)? = nil, onLongPress: (() -> Void)? = nil,
         @VBuilder _ content: () -> [VNode]) {
        self.spacing = spacing
        self.alignment = alignment
        self.insets = insets
        self.background = background
        self.cornerRadius = cornerRadius
        self.alpha = alpha
        self.minHeight = minHeight
        self.onTap = onTap
        self.onLongPress = onLongPress
        children = content()
    }

    func makeView() -> UIView { return MinHeightBox(axis: .horizontal) }

    func update(_ view: UIView) {
        guard let box = view as? MinHeightBox else { return }
        box.apply(spacing: spacing, alignment: alignment, insets: insets, background: background,
                  cornerRadius: cornerRadius, alpha: alpha)
        box.setMinHeight(minHeight)
        box.setGestures(tap: onTap, longPress: onLongPress)
        vreconcile(box.stack, children)
    }
}

final class MinHeightBox: StackBox {
    private var minHeightConstraint: NSLayoutConstraint?

    func setMinHeight(_ h: CGFloat) {
        if h <= 0 {
            minHeightConstraint?.isActive = false
            return
        }
        if minHeightConstraint == nil {
            minHeightConstraint = heightAnchor.constraint(greaterThanOrEqualToConstant: h)
        }
        minHeightConstraint?.constant = h
        minHeightConstraint?.isActive = true
    }
}

/// A vertical stack that scrolls past `maxHeight` (DialogList, band lists).
struct ScrollBox: VNode {
    var maxHeight: CGFloat
    var axis: NSLayoutConstraint.Axis = .vertical
    var spacing: CGFloat = 0
    var insets: UIEdgeInsets = .zero
    /// Scroll to the end when the content grows (log viewers).
    var followEnd = false
    let children: [VNode]

    init(maxHeight: CGFloat = .greatestFiniteMagnitude, axis: NSLayoutConstraint.Axis = .vertical,
         spacing: CGFloat = 0, insets: UIEdgeInsets = .zero, followEnd: Bool = false,
         @VBuilder _ content: () -> [VNode]) {
        self.maxHeight = maxHeight
        self.axis = axis
        self.spacing = spacing
        self.insets = insets
        self.followEnd = followEnd
        children = content()
    }

    var reuseKey: String { return axis == .vertical ? "ScrollBox.v" : "ScrollBox.h" }

    func makeView() -> UIView { return ScrollBoxView(axis: axis) }

    func update(_ view: UIView) {
        guard let v = view as? ScrollBoxView else { return }
        v.maxHeight = maxHeight
        v.followEnd = followEnd
        v.box.apply(spacing: spacing, alignment: axis == .vertical ? .fill : .center, insets: insets,
                    background: nil, cornerRadius: 0)
        vreconcile(v.box.stack, children)
        v.contentChanged()
    }
}

final class ScrollBoxView: UIScrollView {
    let box: StackBox
    private let axis: NSLayoutConstraint.Axis
    var maxHeight: CGFloat = .greatestFiniteMagnitude
    var followEnd = false
    private var lastContentHeight: CGFloat = -1

    init(axis: NSLayoutConstraint.Axis) {
        self.axis = axis
        box = StackBox(axis: axis)
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = false
        box.translatesAutoresizingMaskIntoConstraints = false
        addSubview(box)
        var cs = [
            box.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            box.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            box.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
        ]
        if axis == .vertical {
            cs.append(box.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor))
        } else {
            cs.append(box.heightAnchor.constraint(equalTo: frameLayoutGuide.heightAnchor))
        }
        NSLayoutConstraint.activate(cs)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func contentChanged() {
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize {
        if axis == .horizontal {
            let h = box.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height
            return CGSize(width: UIView.noIntrinsicMetric, height: h)
        }
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        let h = box.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        return CGSize(width: UIView.noIntrinsicMetric, height: min(h, maxHeight))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = contentSize.height
        if axis == .vertical, abs(h - lastContentHeight) > 0.5 {
            let grew = h > lastContentHeight
            lastContentHeight = h
            invalidateIntrinsicContentSize()
            if followEnd, grew, h > bounds.height {
                setContentOffset(CGPoint(x: 0, y: h - bounds.height), animated: false)
            }
        }
    }
}

// MARK: - Spacing

/// Fills the free space of a stack (SwiftUI's Spacer()).
struct Flex: VNode {
    func makeView() -> UIView {
        let v = UIView()
        v.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        v.setContentHuggingPriority(UILayoutPriority(1), for: .vertical)
        v.setContentCompressionResistancePriority(UILayoutPriority(1), for: .horizontal)
        v.setContentCompressionResistancePriority(UILayoutPriority(1), for: .vertical)
        return v
    }

    func update(_ view: UIView) {}
}

/// A fixed gap (Spacer().frame(height:) / frame(width:)).
struct Gap: VNode {
    var width: CGFloat = 0
    var height: CGFloat = 0

    init(width: CGFloat = 0, height: CGFloat = 0) {
        self.width = width
        self.height = height
    }

    func makeView() -> UIView { return FixedSizeView() }

    func update(_ view: UIView) { (view as? FixedSizeView)?.set(width: width, height: height) }
}

final class FixedSizeView: UIView {
    private var size = CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)

    func set(width: CGFloat, height: CGFloat) {
        let s = CGSize(width: width > 0 ? width : UIView.noIntrinsicMetric,
                       height: height > 0 ? height : UIView.noIntrinsicMetric)
        if s != size {
            size = s
            invalidateIntrinsicContentSize()
        }
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    override var intrinsicContentSize: CGSize { return size }
}

// MARK: - Leaves

class InsetLabel: UILabel {
    var insets = UIEdgeInsets.zero {
        didSet { if insets != oldValue { invalidateIntrinsicContentSize() } }
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }

    override func textRect(forBounds bounds: CGRect, limitedToNumberOfLines n: Int) -> CGRect {
        let r = super.textRect(forBounds: bounds.inset(by: insets), limitedToNumberOfLines: n)
        return r.inset(by: UIEdgeInsets(top: -insets.top, left: -insets.left,
                                        bottom: -insets.bottom, right: -insets.right))
    }

    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}

struct TextNode: VNode {
    let text: String
    var font: UIFont = VFont.bodyMedium
    var color: UIColor = VColor.onSurface
    var lines = 0
    var align: NSTextAlignment = .natural
    var insets: UIEdgeInsets = .zero
    var attributed: NSAttributedString?
    /// Stretch (true) or keep the text's own width (false) in a row.
    var expands = false
    var onTap: (() -> Void)?

    init(_ text: String, font: UIFont = VFont.bodyMedium, color: UIColor = VColor.onSurface, lines: Int = 0,
         align: NSTextAlignment = .natural, insets: UIEdgeInsets = .zero, expands: Bool = false,
         onTap: (() -> Void)? = nil) {
        self.text = text
        self.font = font
        self.color = color
        self.lines = lines
        self.align = align
        self.insets = insets
        self.expands = expands
        self.onTap = onTap
    }

    init(attributed: NSAttributedString, lines: Int = 0, insets: UIEdgeInsets = .zero) {
        text = attributed.string
        self.attributed = attributed
        self.lines = lines
        self.insets = insets
    }

    func makeView() -> UIView { return TapLabel() }

    func update(_ view: UIView) {
        guard let l = view as? TapLabel else { return }
        if let a = attributed {
            if l.attributedText != a { l.attributedText = a }
        } else {
            l.font = font
            l.textColor = color
            l.textAlignment = align
            if l.text != text { l.text = text }
        }
        l.numberOfLines = lines
        l.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        l.insets = insets
        let hug: UILayoutPriority = expands ? UILayoutPriority(10) : UILayoutPriority(251)
        l.setContentHuggingPriority(hug, for: .horizontal)
        l.setContentCompressionResistancePriority(expands ? UILayoutPriority(10) : .defaultHigh, for: .horizontal)
        l.onTap = onTap
    }
}

final class TapLabel: InsetLabel {
    var onTap: (() -> Void)? {
        didSet {
            isUserInteractionEnabled = onTap != nil
            if onTap != nil, gestureRecognizers?.isEmpty ?? true {
                addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            }
        }
    }

    @objc private func tapped() { onTap?() }
}

struct IconNode: VNode {
    let symbol: String
    var size: CGFloat = 20
    var tint: UIColor = VColor.onSurfaceVariant
    /// Square box the icon sits in (0: the icon size).
    var box: CGFloat = 0

    init(_ symbol: String, size: CGFloat = 20, tint: UIColor = VColor.onSurfaceVariant, box: CGFloat = 0) {
        self.symbol = symbol
        self.size = size
        self.tint = tint
        self.box = box
    }

    func makeView() -> UIView { return IconView() }

    func update(_ view: UIView) {
        guard let v = view as? IconView else { return }
        v.set(VIcon.image(symbol), size: size, box: box > 0 ? box : size, tint: tint)
    }
}

final class IconView: UIView {
    private let imageView = UIImageView()
    private var w: NSLayoutConstraint!
    private var h: NSLayoutConstraint!
    private var boxW: NSLayoutConstraint!
    private var boxH: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        w = imageView.widthAnchor.constraint(equalToConstant: 20)
        h = imageView.heightAnchor.constraint(equalToConstant: 20)
        boxW = widthAnchor.constraint(equalToConstant: 20)
        boxH = heightAnchor.constraint(equalToConstant: 20)
        NSLayoutConstraint.activate([
            w, h, boxW, boxH,
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(_ image: UIImage?, size: CGFloat, box: CGFloat, tint: UIColor) {
        imageView.image = image
        imageView.tintColor = tint
        w.constant = size
        h.constant = size
        boxW.constant = box
        boxH.constant = box
    }
}

/// Generic one-off leaf: makes a view once, updates it on every render.
struct CustomNode<V: UIView>: VNode {
    let key: String
    let make: () -> V
    let configure: (V) -> Void

    init(_ key: String, make: @escaping () -> V, update: @escaping (V) -> Void) {
        self.key = key
        self.make = make
        configure = update
    }

    var reuseKey: String { return "Custom.\(key)" }

    func makeView() -> UIView { return make() }

    func update(_ view: UIView) {
        if let v = view as? V { configure(v) }
    }
}

// MARK: - Controls with closures

final class ClosureSwitch: UISwitch {
    var onChange: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(changed), for: .valueChanged)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func changed() { onChange?(isOn) }
}

class ClosureButton: UIButton {
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    private var longRecognizer: UILongPressGestureRecognizer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tapped() { onTap?() }

    func setLongPress(_ action: (() -> Void)?) {
        onLongPress = action
        if action != nil, longRecognizer == nil {
            let r = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
            addGestureRecognizer(r)
            longRecognizer = r
        }
        longRecognizer?.isEnabled = action != nil
    }

    @objc private func longPressed(_ r: UILongPressGestureRecognizer) {
        if r.state == .began { onLongPress?() }
    }
}

func vHaptic() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
}

/// Frontmost view controller of the key window (for pickers and sheets).
func vTopViewController() -> UIViewController? {
    let window = UIApplication.shared.windows.first { $0.isKeyWindow } ?? UIApplication.shared.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
}
