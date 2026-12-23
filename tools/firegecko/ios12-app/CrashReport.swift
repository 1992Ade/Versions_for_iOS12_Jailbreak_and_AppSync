// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

/// Shown at launch, before the browser, when the previous run crashed
/// (CrashCatcher.m): the report can be copied or shared, then the browser
/// starts. The same text is in /var/mobile/Documents/FireGecko (Filza).
final class CrashReportViewController: UIViewController {
    private let report: String
    private let onContinue: () -> Void
    private let textView = UITextView()

    init(report: String, onContinue: @escaping () -> Void) {
        self.report = report
        self.onContinue = onContinue
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let title = UILabel()
        title.text = fgLocalized("FireGecko stopped during the last run", "FireGecko s'est arrêté au dernier lancement")
        title.font = .boldSystemFont(ofSize: 17)
        title.numberOfLines = 0

        let hint = UILabel()
        hint.text = fgLocalized("Copy this report and send it with your bug report. It is also in /var/mobile/Documents/FireGecko.",
                                "Copie ce rapport et envoie-le avec ton signalement. Il est aussi dans /var/mobile/Documents/FireGecko.")
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .darkGray
        hint.numberOfLines = 0

        textView.text = report
        textView.isEditable = false
        textView.font = UIFont(name: "Menlo", size: 10) ?? .systemFont(ofSize: 10)
        textView.layer.borderColor = UIColor.lightGray.cgColor
        textView.layer.borderWidth = 0.5

        let copy = button(fgLocalized("Copy", "Copier"), #selector(copyReport))
        let share = button(fgLocalized("Share", "Partager"), #selector(shareReport))
        let resume = button(fgLocalized("Continue", "Continuer"), #selector(continueLaunch))
        resume.titleLabel?.font = .boldSystemFont(ofSize: 17)
        let buttons = UIStackView(arrangedSubviews: [copy, share, resume])
        buttons.distribution = .fillEqually

        let stack = UIStackView(arrangedSubviews: [title, hint, textView, buttons])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            buttons.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func button(_ title: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func copyReport() {
        UIPasteboard.general.string = report
    }

    @objc private func shareReport(_ sender: UIButton) {
        let sheet = UIActivityViewController(activityItems: [report], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = sender
        present(sheet, animated: true)
    }

    @objc private func continueLaunch() {
        onContinue()
    }
}
