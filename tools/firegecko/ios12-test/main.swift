// FireGecko iOS 12 feasibility test: Gecko + one page, no browser UI.

import Darwin
import Foundation
import GeckoView
import UIKit

private func configureUnsandboxedAppDataDirectories() {
    guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
          let bundleIdentifier = Bundle.main.bundleIdentifier else { return }
    let appData = caches
        .appendingPathComponent(bundleIdentifier, isDirectory: true)
        .appendingPathComponent(".mozilla/firefox", isDirectory: true)
    try? FileManager.default.createDirectory(at: appData, withIntermediateDirectories: true)
    setenv("MOZ_APP_DATA", appData.path, 1)
    setenv("MOZ_LOCAL_APP_DATA", appData.path, 1)
}

private func reportJITLessChildren() {
    _ = NotificationCenter.default.addObserver(
        forName: Notification.Name("GeckoRuntime.ChildProcessDidStart"), object: nil, queue: nil
    ) { notification in
        guard let pid = (notification.userInfo?["pid"] as? NSNumber)?.int32Value, pid > 0 else { return }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let info = JITRuntimeInfo(
            hasTXMSupport: 0,
            deviceOSVersion: DeviceOSVersion(
                majorVersion: Int32(version.majorVersion),
                minorVersion: Int32(version.minorVersion),
                patchVersion: Int32(version.patchVersion)
            )
        )
        ReportJITStatusForChild(pid, false, info)
    }
}

@objc(TestAppDelegate)
final class TestAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = TestViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        GeckoRuntime.applicationWillTerminate()
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        GeckoRuntime.applicationDidReceiveMemoryWarning()
    }
}

final class TestViewController: UIViewController, UITextFieldDelegate, NavigationDelegate, ProgressDelegate, ContentDelegate {
    private let field = UITextField()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let status = UILabel()
    private let geckoView = GeckoView(frame: .zero)
    private let session = GeckoSession(settings: .default, isPrivateMode: false)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        field.borderStyle = .roundedRect
        field.keyboardType = .URL
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = .go
        field.clearButtonMode = .whileEditing
        field.text = "https://www.wikipedia.org"
        field.delegate = self
        status.font = .systemFont(ofSize: 11)
        status.textColor = .darkGray
        status.text = "Gecko \(ProcessInfo.processInfo.operatingSystemVersionString)"

        [field, progress, status, geckoView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: guide.topAnchor, constant: 6),
            field.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
            status.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 2),
            status.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            status.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            progress.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 2),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            geckoView.topAnchor.constraint(equalTo: progress.bottomAnchor),
            geckoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            geckoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            geckoView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        session.navigationDelegate = self
        session.progressDelegate = self
        session.contentDelegate = self
        session.open()
        geckoView.session = session
        session.setActive(true)
        session.setFocused(true)
        load(field.text ?? "")
    }

    private func load(_ text: String) {
        var address = text.trimmingCharacters(in: .whitespaces)
        if !address.contains("://") { address = "https://" + address }
        session.load(address)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        load(textField.text ?? "")
        return true
    }

    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        if let url, !field.isFirstResponder { field.text = url }
    }

    func onPageStart(session: GeckoSession, url: String) {
        progress.setProgress(0.1, animated: false)
        status.text = "Chargement…"
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        progress.setProgress(1, animated: true)
        status.text = success ? "Chargé avec Gecko" : "Échec du chargement"
    }

    func onProgressChange(session: GeckoSession, progress value: Int) {
        progress.setProgress(Float(value) / 100, animated: true)
    }

    func onTitleChange(session: GeckoSession, title: String) {
        status.text = title
    }

    func onCrash(session: GeckoSession) {
        status.text = "Le processus de contenu a planté"
    }
}

if #available(iOS 14.0, *) {} else if getEntitlementValue("com.apple.private.security.no-sandbox") {
    configureUnsandboxedAppDataDirectories()
}
reportJITLessChildren()
GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv, appDelegateClass: TestAppDelegate.self)
