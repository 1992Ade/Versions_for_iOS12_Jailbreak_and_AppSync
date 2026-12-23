// ViPER Player — the ViPER tab added to VLC's tab bar, and the Swift boot hook.
//
// iOS 12 build: UIKit only (no UIHostingController / SwiftUI, no UIAction,
// no SF Symbols). The ViPER colours follow VLC's own light/dark theme.

import UIKit

@objc(ViperBoot)
final class ViperBoot: NSObject {
    /// Called by ViperBootstrap.m on UIApplicationDidFinishLaunchingNotification.
    @objc static func start() {
        DriverLogCapture.shared.start()
        FileLogger.initialize()
        FileLogger.i("App", "ViPER Player started (iOS 12 build)")
        VTheme.isDark = { PresentationTheme.current.isDark }
        MainViewModel.onChange = { VRenderer.setNeedsRender() }
        NotificationCenter.default.addObserver(forName: .VLCThemeDidChangeNotification, object: nil, queue: .main) { _ in
            VRenderer.setNeedsRender()
        }
        _ = MainViewModel.shared
    }
}

final class ViperTabViewController: UIViewController {
    private let screen = MainScreenController()

    init() {
        super.init(nibName: nil, bundle: nil)
        tabBarItem = UITabBarItem(title: "ViPER", image: UIImage(named: "ViperTab"), tag: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(screen)
        screen.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(screen.view)
        NSLayoutConstraint.activate([
            screen.view.topAnchor.constraint(equalTo: view.topAnchor),
            screen.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            screen.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            screen.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        screen.didMove(toParent: self)
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged),
                                               name: .VLCThemeDidChangeNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func themeChanged() {
        screen.applyColors()
        setNeedsStatusBarAppearanceUpdate()
    }

    override var childForStatusBarStyle: UIViewController? { return screen }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        VRenderer.setNeedsRender()
    }
}

// MARK: - Library navigation (Playlists, Browse and Settings in the top bar)

/// VLC's Playlists, Network ("Browse") and Settings tabs are removed; they
/// open from the top bar of the Video and Audio tabs instead.
enum ViperLibraryNav {
    enum Destination { case playlists, browse, settings }

    /// Bar items for a Video/Audio root page (left: playlists, browse).
    static func leftItems(for owner: MediaViewController) -> [UIBarButtonItem] {
        return [NavItem("music.note.list", .playlists, owner), NavItem("magnifyingglass", .browse, owner)]
    }

    static func settingsItem(for owner: MediaViewController) -> UIBarButtonItem {
        return NavItem("gearshape", .settings, owner)
    }

    static func open(_ destination: Destination, service: MediaLibraryService,
                     in navigationController: UINavigationController?) {
        guard let nav = navigationController else { return }
        let vc: UIViewController
        switch destination {
        case .playlists:
            vc = PlaylistViewController(mediaLibraryService: service)
        case .browse:
            vc = VLCServerListViewController(medialibraryService: service)
        case .settings:
            vc = SettingsController(mediaLibraryService: service)
        }
        // Settings puts "About" on the left: keep the back button beside it.
        vc.navigationItem.leftItemsSupplementBackButton = true
        nav.pushViewController(vc, animated: true)
    }

    /// UIBarButtonItem(primaryAction:) is iOS 14: target/action instead.
    private final class NavItem: UIBarButtonItem {
        private var destination = Destination.playlists
        private weak var owner: MediaViewController?

        convenience init(_ symbol: String, _ destination: Destination, _ owner: MediaViewController) {
            self.init()
            self.destination = destination
            self.owner = owner
            image = VIcon.image(symbol).map { vResize($0, 22) }
            style = .plain
            target = self
            action = #selector(tapped)
            switch destination {
            case .playlists: accessibilityLabel = NSLocalizedString("PLAYLISTS", comment: "")
            case .browse: accessibilityLabel = NSLocalizedString("NETWORK", comment: "")
            case .settings: accessibilityLabel = NSLocalizedString("Settings", comment: "")
            }
        }

        @objc private func tapped() {
            guard let owner = owner else { return }
            ViperLibraryNav.open(destination, service: owner.mediaLibraryService, in: owner.navigationController)
        }
    }
}

// MARK: - About

/// Replaces VLC's About page: ViPER Player name, VLC base, both credits,
/// licence summary.
final class ViperAboutController: UIViewController {
    private var root: VRoot!

    init() {
        super.init(nibName: nil, bundle: nil)
        title = L("about_title")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: L("about_done"), style: .done, target: self, action: #selector(close))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func close() { dismiss(animated: true) }

    /// Presented by VLC's Settings "About" button.
    static func present(from presenter: UIViewController) {
        let nav = UINavigationController(rootViewController: ViperAboutController())
        presenter.present(nav, animated: true)
    }

    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private let vlcVersion = Bundle.main.object(forInfoDictionaryKey: "VLCBaseVersion") as? String ?? ""

    private let credits: [(String, String)] = [
        ("ViPER Player", "1992Ade — GPL-3.0"),
        ("ViPER4Android", "likelikeslike & contributors — GPL-3.0"),
        ("ViPERDSP / ViPERFX_RE", "© Zhuhang, ViPER520 — non-commercial"),
        ("VLC for iOS, VLCKit", "VideoLAN & VLC authors — MPL-2.0 / GPL-2.0+"),
        ("fishhook", "Facebook — BSD"),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = VColor.surface
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        root = VRoot { [weak self] in self.map { [$0.content()] } ?? [] }
        let box = root.box
        box.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(box)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            box.topAnchor.constraint(equalTo: scroll.topAnchor),
            box.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            box.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])
        root.render()
    }

    private func content() -> VNode {
        let credits = self.credits
        return VStackNode(spacing: 16, insets: UIEdgeInsets(top: 24, left: 0, bottom: 24, right: 0)) {
            VStackNode(spacing: 8, alignment: .center) {
                CustomNode("AboutCone", make: { () -> UIImageView in
                    let v = UIImageView(image: UIImage(named: "LaunchCone"))
                    v.contentMode = .scaleAspectFit
                    v.widthAnchor.constraint(equalToConstant: 64).isActive = true
                    v.heightAnchor.constraint(equalToConstant: 64).isActive = true
                    return v
                }, update: { _ in })
                TextNode("ViPER Player", font: UIFont.systemFont(ofSize: 24, weight: .semibold), color: VColor.onSurface,
                         align: .center)
                TextNode(version, font: VFont.bodyMedium, color: VColor.onSurfaceVariant, align: .center)
                TextNode(L("about_tagline"), font: VFont.bodyMedium, color: VColor.onSurface, align: .center)
                TextNode(L("about_based_on", vlcVersion), font: VFont.bodyMedium, color: VColor.onSurfaceVariant,
                         align: .center)
            }
            card {
                TextNode(L("about_license"), font: VFont.bodyMedium, color: VColor.onSurface)
                TextNode("VLC and the VLC cone are trademarks of VideoLAN. ViPER Player is not affiliated with or endorsed by VideoLAN.",
                         font: VFont.bodySmall, color: VColor.onSurfaceVariant)
            }
            card {
                TextNode(L("about_credits"), font: VFont.titleMedium, color: VColor.primary)
                for (name, detail) in credits {
                    VStackNode(spacing: 2) {
                        TextNode(name, font: VFont.bodyLarge, color: VColor.onSurface)
                        TextNode(detail, font: VFont.bodySmall, color: VColor.onSurfaceVariant)
                    }
                }
            }
            VStackNode(spacing: 10, alignment: .center) {
                link(L("about_source"), "https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync")
                link("VLC for iOS — videolan.org", "https://www.videolan.org/vlc/download-ios.html")
            }
        }
    }

    private func card(@VBuilder _ content: () -> [VNode]) -> VNode {
        return VStackNode(spacing: 10, insets: UIEdgeInsets(all: 16), background: VColor.surfaceContainer,
                          cornerRadius: 16, content)
    }

    private func link(_ title: String, _ url: String) -> VNode {
        return TextNode(title, font: VFont.labelLarge, color: VColor.primary, align: .center,
                        insets: UIEdgeInsets(h: 8, v: 6)) {
            if let u = URL(string: url) { UIApplication.shared.open(u) }
        }
    }
}
