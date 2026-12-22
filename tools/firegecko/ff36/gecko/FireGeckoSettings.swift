// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Shared
import UIKit

/// Settings › Support › Diagnostic Journal: what FireGecko noted about pages,
/// pop-ups, links to other apps and identities (GeckoDiagnostics), to copy
/// into a problem report.
class FireGeckoDiagnosticsSetting: Setting {
    override var accessibilityIdentifier: String? { return "FireGeckoDiagnostics" }

    init() {
        super.init(title: NSAttributedString(
            string: fgLocalized("Diagnostic Journal", "Journal de diagnostic"),
            attributes: [NSAttributedString.Key.foregroundColor: UIColor.theme.tableView.rowText]
        ))
    }

    override func onClick(_ navigationController: UINavigationController?) {
        let journal = UINavigationController(rootViewController: DiagnosticsViewController())
        journal.modalPresentationStyle = .fullScreen
        navigationController?.present(journal, animated: true)
    }
}
