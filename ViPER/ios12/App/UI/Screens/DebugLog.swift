// Port of ui/screens/debug/LogEntry.kt, DebugLogState.kt and DebugLogDialog.kt
// (ViPER4Android).
//
// Android reads driver logs from `su logcat`. Here the driver is ViPERDSP in
// this process, which writes "[ViPER][LEVEL] …" lines to stderr, so
// DriverLogCapture tees stderr and turns those lines into driver entries.
//
// iOS 12 build: no Combine/SwiftUI; the log is one UITextView.

import UIKit

enum LogSource { case app, driver }
enum LogLevel { case info, debug, warn, error, unknown }

struct LogEntry {
    let id = UUID()
    let source: LogSource
    let level: LogLevel
    let category: String?
    let tag: String?
    let message: String
    let raw: String
}

enum LogParser {
    private static let appHeader = try! NSRegularExpression(
        pattern: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3} \[([^\]]+)\]\[([^\]]+)\] (.*)$"#)
    private static let driverHeader = try! NSRegularExpression(
        pattern: #"^\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}\s+([VDIWEF])/([^(]+?)\s*\(\s*\d+\):\s?(.*)$"#)

    private static func groups(_ re: NSRegularExpression, _ line: String) -> [String]? {
        let ns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<m.numberOfRanges).map { ns.substring(with: m.range(at: $0)) }
    }

    static func parseApp(_ line: String) -> LogEntry {
        guard let g = groups(appHeader, line) else {
            return LogEntry(source: .app, level: .unknown, category: nil, tag: nil, message: line, raw: line)
        }
        return LogEntry(source: .app, level: mapAppLevel(g[1]), category: g[0], tag: nil, message: g[2], raw: line)
    }

    static func parseDriver(_ line: String) -> LogEntry? {
        guard let g = groups(driverHeader, line) else { return nil }
        return LogEntry(source: .driver, level: mapDriverLevel(g[0]), category: nil,
                        tag: g[1].trimmingCharacters(in: .whitespaces), message: g[2], raw: line)
    }

    private static func mapAppLevel(_ t: String) -> LogLevel {
        switch t.uppercased() {
        case "ERROR": return .error
        case "WARN": return .warn
        case "INFO": return .info
        case "DEBUG": return .debug
        default: return .unknown
        }
    }

    private static func mapDriverLevel(_ t: String) -> LogLevel {
        switch t {
        case "E", "F": return .error
        case "W": return .warn
        case "I": return .info
        case "D", "V": return .debug
        default: return .unknown
        }
    }
}

/// Tees the process stderr and keeps the ViPERDSP lines, logcat-formatted.
final class DriverLogCapture {
    static let shared = DriverLogCapture()

    private let lock = NSLock()
    private var buffer: [String] = []
    private var listener: ((String) -> Void)?
    private var started = false
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    func start() {
        guard !started else { return }
        started = true
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return }
        let original = dup(STDERR_FILENO)
        dup2(fds[1], STDERR_FILENO)
        close(fds[1])
        let readFd = fds[0]
        let pid = getpid()
        Thread.detachNewThread { [weak self] in
            var pending = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = read(readFd, &chunk, chunk.count)
                if n <= 0 { break }
                _ = chunk.withUnsafeBytes { write(original, $0.baseAddress, n) }
                pending.append(contentsOf: chunk[0..<n])
                while let nl = pending.firstIndex(of: 0x0A) {
                    let lineData = pending[pending.startIndex..<nl]
                    pending.removeSubrange(pending.startIndex...nl)
                    if let line = String(data: lineData, encoding: .utf8) { self?.ingest(line, pid) }
                }
            }
        }
    }

    private func ingest(_ line: String, _ pid: Int32) {
        // "[ViPER][LEVEL] message" from ViPERDSP/include/log.h
        guard line.hasPrefix("[ViPER][") else { return }
        let rest = line.dropFirst("[ViPER][".count)
        guard let close = rest.firstIndex(of: "]") else { return }
        let level = rest[rest.startIndex..<close]
        let message = rest[rest.index(after: close)...].trimmingCharacters(in: .whitespaces)
        let code: String = {
            switch level {
            case "ERROR": return "E"
            case "WARN": return "W"
            case "DEBUG": return "D"
            default: return "I"
            }
        }()
        let formatted = "\(formatter.string(from: Date())) \(code)/ViPER   (\(pid)): \(message)"
        lock.lock()
        buffer.append(formatted)
        if buffer.count > 2000 { buffer.removeFirst(buffer.count - 2000) }
        let l = listener
        lock.unlock()
        l?(formatted)
    }

    func attach(_ l: ((String) -> Void)?, replay: Bool) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        listener = l
        return replay ? buffer : []
    }

    func clear() {
        lock.lock()
        buffer.removeAll()
        lock.unlock()
    }
}

final class DebugLogState {
    private static let maxBufferedEntries = 2000

    private(set) var visibleEntries: [LogEntry] = [] { didSet { changed() } }
    private(set) var totalCount = 0
    private(set) var appStreamError: String? { didSet { changed() } }
    private(set) var driverStreamError: String? { didSet { changed() } }
    /// Bumped on every change so the log view knows when to redraw.
    private(set) var generation = 0

    private var pending: [LogEntry] = []
    private let lock = NSLock()
    private var timer: Timer?

    private func changed() {
        generation += 1
        VRenderer.setNeedsRender()
    }

    func start(includeFileHistory: Bool) {
        FileLogger.setListener { [weak self] line in self?.enqueue(LogParser.parseApp(line)) }
        if includeFileHistory { loadAppHistory() }
        let history = DriverLogCapture.shared.attach({ [weak self] line in
            if let e = LogParser.parseDriver(line) { self?.enqueue(e) }
        }, replay: includeFileHistory)
        history.compactMap(LogParser.parseDriver).forEach(enqueue)
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.commit() }
    }

    func clear() {
        FileLogger.clearLogs()
        DriverLogCapture.shared.clear()
        lock.lock()
        pending.removeAll()
        lock.unlock()
        visibleEntries.removeAll()
        totalCount = 0
    }

    func shutdown() {
        FileLogger.setListener(nil)
        _ = DriverLogCapture.shared.attach(nil, replay: false)
        timer?.invalidate()
        timer = nil
    }

    private func enqueue(_ e: LogEntry) {
        lock.lock()
        pending.append(e)
        lock.unlock()
    }

    private func loadAppHistory() {
        guard let file = FileLogger.getLogFile() else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                let text = try String(contentsOf: file, encoding: .utf8)
                for line in text.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    self?.enqueue(LogParser.parseApp(line))
                }
            } catch {
                DispatchQueue.main.async { self?.appStreamError = error.localizedDescription }
            }
        }
    }

    private func commit() {
        lock.lock()
        let batch = pending
        pending.removeAll()
        lock.unlock()
        guard !batch.isEmpty else { return }
        var all = visibleEntries
        all.append(contentsOf: batch)
        let overflow = all.count - Self.maxBufferedEntries
        if overflow > 0 { all.removeFirst(overflow) }
        totalCount = all.count
        visibleEntries = all
    }
}

private enum SourceFilter: CaseIterable { case all, app, driver }
private enum LevelFilter: CaseIterable { case all, info, debug, warn, error }

/// Opens the debug log; the capture runs while the dialog is open.
func showDebugLogDialog(onDisableDebug: @escaping () -> Void) {
    let host = DialogHost.shared
    let state = DebugLogState()
    VState.set("debug.source", 0)
    VState.set("debug.level", 0)
    VState.set("debug.query", "")
    var id: UUID?
    let close = { if let id = id { host.dismiss(id) } }
    id = host.present(maxWidth: wideDialogWidth, onDismiss: { state.shutdown() }) {
        DebugLogDialog(state: state, onDisableDebug: { onDisableDebug(); close() }, onDismiss: close)
    }
    state.start(includeFileHistory: true)
}

struct DebugLogDialog: VComponent {
    let state: DebugLogState
    let onDisableDebug: () -> Void
    let onDismiss: () -> Void

    private var sourceFilter: SourceFilter { return SourceFilter.allCases[VState.get("debug.source", 0)] }
    private var levelFilter: LevelFilter { return LevelFilter.allCases[VState.get("debug.level", 0)] }
    private var searchQuery: String { return VState.get("debug.query", "") }

    private var filtered: [LogEntry] {
        let q = searchQuery
        return state.visibleEntries.filter { e in
            matchesSource(e) && matchesLevel(e)
                && (q.isEmpty || e.raw.range(of: q, options: .caseInsensitive) != nil)
        }
    }

    var body: VNode {
        let entries = filtered
        let signature = "\(state.generation)|\(VState.get("debug.source", 0))|\(VState.get("debug.level", 0))|\(searchQuery)|\(VTheme.isDark())"
        return WideAlertFrame {
            HStackNode {
                TextNode(L("debug_log_title"), font: VFont.headline, color: VColor.onSurface, expands: true)
                IconButton(symbol: "xmark", size: 18, tint: VColor.onSurfaceVariant, box: 40, action: onDismiss)
            }
            VStackNode {
                SearchField(placeholder: L("debug_search_hint"))
                Gap(height: UiDimens.medium)
                chipRow(SourceFilter.allCases, selected: sourceFilter, label: sourceLabel, color: colorForSource) {
                    VState.set("debug.source", SourceFilter.allCases.firstIndex(of: $0) ?? 0)
                }
                chipRow(LevelFilter.allCases, selected: levelFilter, label: levelLabel, color: colorForLevel) {
                    VState.set("debug.level", LevelFilter.allCases.firstIndex(of: $0) ?? 0)
                }
                if let e = state.appStreamError {
                    TextNode("App log: \(e)", font: VFont.labelSmall, color: VColor.error)
                }
                if let e = state.driverStreamError {
                    TextNode("Driver log: \(e)", font: VFont.labelSmall, color: VColor.error)
                }
                TextNode("\(entries.count) / \(state.totalCount)", font: VFont.labelSmall, color: VColor.onSurfaceVariant,
                         insets: UIEdgeInsets(top: 0, left: 0, bottom: UiDimens.xSmall, right: 0))
                DialogCard {
                    CustomNode("DebugLogText", make: { () -> LogTextView in LogTextView() }, update: { v in
                        guard v.signature != signature else { return }
                        v.signature = signature
                        let out = NSMutableAttributedString()
                        let font = VFont.mono(10)
                        let para = NSMutableParagraphStyle()
                        para.paragraphSpacing = UiDimens.hairline * 2
                        for (i, e) in entries.enumerated() {
                            out.append(NSAttributedString(string: i == entries.count - 1 ? e.raw : e.raw + "\n", attributes: [
                                .font: font, .foregroundColor: self.colorForEntry(e), .paragraphStyle: para,
                            ]))
                        }
                        v.attributedText = out
                        if out.length > 0 {
                            v.layoutIfNeeded()
                            v.scrollRangeToVisible(NSRange(location: out.length - 1, length: 1))
                        }
                    })
                }
            }
            HStackNode {
                CustomNode("DebugActions", make: { () -> StackBox in
                    let b = StackBox(axis: .horizontal)
                    b.stack.distribution = .fillEqually
                    return b
                }, update: { b in
                    b.apply(spacing: 0, alignment: .center, insets: .zero, background: nil, cornerRadius: 0)
                    vreconcile(b.stack, [
                        IconActionItem(icon: "xmark.circle", label: L("action_clear"), onClick: { state.clear() }),
                        IconActionItem(icon: "square.and.arrow.down", label: L("debug_export_action"),
                                       onClick: { self.confirmExport() }),
                        IconActionItem(icon: "nosign", label: L("debug_disable_debug"), onClick: self.onDisableDebug,
                                       tint: VColor.error),
                    ])
                })
            }
        }
    }

    private func chipRow<T: Hashable>(_ options: [T], selected: T, label: @escaping (T) -> String,
                                      color: @escaping (T) -> UIColor?, onSelect: @escaping (T) -> Void) -> VNode {
        return VStackNode(insets: UIEdgeInsets(top: 0, left: 0, bottom: UiDimens.xSmall, right: 0)) {
            ScrollBox(axis: .horizontal, spacing: UiDimens.xSmall) {
                for option in options {
                    let isSel = option == selected
                    let c = color(option) ?? VColor.onSecondaryContainer
                    Chip(title: label(option), selected: isSel, color: c) { onSelect(option) }
                }
            }
        }
    }

    private func confirmExport() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd_HHmmss"
        let ts = f.string(from: Date())
        showConfirmDialog(title: L("debug_export_title"),
                          body: L("debug_export_confirm", "\(ts).app.log", "\(ts).driver.log"),
                          confirmLabel: L("debug_export_action")) { self.exportLogs(ts) }
    }

    /// Written to Documents/ViPER-logs so the files show up in VLC's file list
    /// and in iTunes file sharing.
    private func exportLogs(_ ts: String) {
        let fm = FileManager.default
        let dialogs = DialogHost.shared
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let dir = docs.appendingPathComponent("ViPER-logs", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try state.visibleEntries.filter { $0.source == .app }.map { $0.raw }.joined(separator: "\n")
                .write(to: dir.appendingPathComponent("\(ts).app.log"), atomically: true, encoding: .utf8)
            try state.visibleEntries.filter { $0.source == .driver }.map { $0.raw }.joined(separator: "\n")
                .write(to: dir.appendingPathComponent("\(ts).driver.log"), atomically: true, encoding: .utf8)
            dialogs.toast(L("debug_export_done", dir.path), long: true)
        } catch {
            dialogs.toast(L("debug_export_failed"))
        }
    }

    private func matchesSource(_ e: LogEntry) -> Bool {
        switch sourceFilter {
        case .all: return true
        case .app: return e.source == .app
        case .driver: return e.source == .driver
        }
    }

    private func matchesLevel(_ e: LogEntry) -> Bool {
        switch levelFilter {
        case .all: return true
        case .info: return e.level == .info
        case .debug: return e.level == .debug
        case .warn: return e.level == .warn
        case .error: return e.level == .error
        }
    }

    private func sourceLabel(_ o: SourceFilter) -> String {
        switch o {
        case .all: return L("debug_filter_all")
        case .app: return L("debug_filter_app")
        case .driver: return L("debug_filter_driver")
        }
    }

    private func levelLabel(_ o: LevelFilter) -> String {
        switch o {
        case .all: return L("debug_filter_all")
        case .info: return L("debug_filter_info")
        case .debug: return L("debug_filter_debug")
        case .warn: return L("debug_filter_warn")
        case .error: return L("debug_filter_error")
        }
    }

    private func colorForSource(_ o: SourceFilter) -> UIColor? {
        switch o {
        case .all: return nil
        case .app: return VColor.logSourceApp
        case .driver: return VColor.logSourceDriver
        }
    }

    private func colorForLevel(_ o: LevelFilter) -> UIColor? {
        switch o {
        case .all: return nil
        case .info: return VColor.logLevelInfo
        case .debug: return VColor.logLevelDebug
        case .warn: return VColor.logLevelWarn
        case .error: return VColor.logLevelError
        }
    }

    fileprivate func colorForEntry(_ e: LogEntry) -> UIColor {
        switch e.level {
        case .error: return VColor.logLevelError
        case .warn: return VColor.logLevelWarn
        case .info: return VColor.logLevelInfo
        case .debug: return VColor.logLevelDebug
        case .unknown: return VColor.onSurface
        }
    }
}

final class LogTextView: UITextView {
    var signature = ""

    init() {
        super.init(frame: .zero, textContainer: nil)
        isEditable = false
        backgroundColor = .clear
        textContainerInset = UIEdgeInsets(all: UiDimens.large)
        textContainer.lineFragmentPadding = 0
        heightAnchor.constraint(equalToConstant: UIScreen.main.bounds.height * 0.4).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// The search box (magnifying glass + TextField) of the debug log.
private struct SearchField: VNode {
    let placeholder: String

    func makeView() -> UIView { return SearchFieldView() }

    func update(_ view: UIView) {
        guard let v = view as? SearchFieldView else { return }
        v.field.placeholder = placeholder
        v.field.textColor = VColor.onSurface
        v.icon.image = VIcon.image("magnifyingglass")
        v.icon.tintColor = VColor.onSurfaceVariant
        v.layer.borderColor = VColor.outline.withAlphaComponent(0.5).cgColor
        let q: String = VState.get("debug.query", "")
        if !v.field.isFirstResponder, v.field.text != q { v.field.text = q }
    }
}

private final class SearchFieldView: UIView {
    let icon = UIImageView()
    let field = UITextField()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 4
        layer.borderWidth = 1
        field.font = VFont.bodySmall
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .done
        field.addTarget(self, action: #selector(changed), for: .editingChanged)
        field.addTarget(self, action: #selector(done), for: .editingDidEndOnExit)
        icon.contentMode = .scaleAspectFit
        [icon, field].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 14),
            icon.heightAnchor.constraint(equalToConstant: 14),
            field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            field.topAnchor.constraint(equalTo: topAnchor),
            field.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func changed() { VState.set("debug.query", field.text ?? "") }
    @objc private func done() { field.resignFirstResponder() }
}

/// FilterChip
private struct Chip: VNode {
    let title: String
    let selected: Bool
    let color: UIColor
    let action: () -> Void

    func makeView() -> UIView {
        let b = ClosureButton(type: .custom)
        b.titleLabel?.font = VFont.labelSmall
        b.layer.cornerRadius = 8
        b.heightAnchor.constraint(equalToConstant: UiDimens.chipHeight).isActive = true
        return b
    }

    func update(_ view: UIView) {
        guard let b = view as? ClosureButton else { return }
        let fg = selected ? color : VColor.onSurfaceVariant
        b.setTitle(title, for: .normal)
        b.setTitleColor(fg, for: .normal)
        b.setImage(selected ? VIcon.image("checkmark").map { vResize($0, 10) } : nil, for: .normal)
        b.tintColor = fg
        b.imageView?.tintColor = fg
        b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: selected ? 14 : 10)
        b.titleEdgeInsets = UIEdgeInsets(top: 0, left: selected ? 4 : 0, bottom: 0, right: selected ? -4 : 0)
        b.backgroundColor = selected ? color.withAlphaComponent(0.2) : .clear
        b.layer.borderWidth = selected ? 0 : 1
        b.layer.borderColor = VColor.outline.cgColor
        b.onTap = action
    }
}
