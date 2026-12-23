// Stand-ins for the VLC for iOS types the ViPER files use, so the Swift
// sources can be type-checked for iOS 12.2 in a minute, before the long
// VLC build. Not part of the app.

import UIKit

class MediaLibraryService: NSObject {}

class MediaViewController: UIViewController {
    var mediaLibraryService = MediaLibraryService()
}

class PlaylistViewController: UIViewController {
    init(mediaLibraryService: MediaLibraryService) { super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
}

class VLCServerListViewController: UIViewController {
    init(medialibraryService: MediaLibraryService) { super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
}

class SettingsController: UIViewController {
    init(mediaLibraryService: MediaLibraryService) { super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
}

class PresentationTheme: NSObject {
    static var current = PresentationTheme()
    var isDark: Bool { return false }
}

extension Notification.Name {
    static let VLCThemeDidChangeNotification = Notification.Name("themeDidChangeNotfication")
}
