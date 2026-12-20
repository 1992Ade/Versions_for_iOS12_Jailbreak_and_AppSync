// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// Page prompts on iOS 12: alert, confirm, prompt, sign-in, "leave page?" and
/// <select> lists. Color, date and file pickers are not offered yet in this
/// version (the page gets no answer, as if cancelled).
@MainActor
final class PromptPresenter: PromptDelegate {
    private let presenter: () -> UIViewController?

    init(presenter: @escaping () -> UIViewController?) {
        self.presenter = presenter
    }

    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        switch request {
        case .alert(let request):
            _ = await ask(title: request.title, message: request.message,
                          actions: [(fgLocalized("OK", "OK"), .default)])
            return nil
        case .button(let request):
            var titles: [(String, UIAlertAction.Style, Int)] = []
            for index in 0..<3 {
                let custom = request.customButtonTitles.indices.contains(index) ? request.customButtonTitles[index] : ""
                let kind = request.buttonTitles.indices.contains(index) ? request.buttonTitles[index] : ""
                let title = !custom.isEmpty ? custom : standardTitle(kind)
                guard !title.isEmpty else { continue }
                titles.append((title, kind == "cancel" ? .cancel : .default, index))
            }
            if titles.isEmpty { titles = [(fgLocalized("OK", "OK"), .default, 0)] }
            guard let chosen = await ask(title: request.title, message: request.message,
                                         actions: titles.map { ($0.0, $0.1) }) else { return nil }
            return .button(titles[chosen].2)
        case .text(let request):
            guard let values = await askText(title: request.title, message: request.message,
                                             fields: [(request.value, false)]) else { return nil }
            return .text(values.first ?? "")
        case .auth(let request):
            let host = URL(string: request.uri)?.host
            let title = host.map { fgLocalized("Sign in to \($0)", "Connexion à \($0)") } ?? request.title
            if request.mode == "password" {
                guard let values = await askText(title: title, message: request.message,
                                                 fields: [(request.password, true)]) else { return nil }
                return .auth(username: request.username, password: values.first ?? "")
            }
            guard let values = await askText(title: title, message: request.message,
                                             fields: [(request.username, false), (request.password, true)]) else { return nil }
            return .auth(username: values.first ?? "", password: values.count > 1 ? values[1] : "")
        case .beforeUnload:
            let chosen = await ask(
                title: fgLocalized("Leave this page?", "Quitter cette page ?"),
                message: fgLocalized("Changes you made may not be saved.",
                                     "Les modifications que vous avez faites pourraient ne pas être enregistrées."),
                actions: [(fgLocalized("Stay", "Rester"), .cancel), (fgLocalized("Leave", "Quitter"), .destructive)]
            )
            return .beforeUnload(allowed: chosen == 1)
        case .choice(let request):
            return await presentChoice(request)
        default:
            return nil
        }
    }

    private func standardTitle(_ kind: String) -> String {
        switch kind {
        case "ok": return fgLocalized("OK", "OK")
        case "cancel": return fgLocalized("Cancel", "Annuler")
        case "yes": return fgLocalized("Yes", "Oui")
        case "no": return fgLocalized("No", "Non")
        case "save": return fgLocalized("Save", "Enregistrer")
        case "dontsave": return fgLocalized("Don't Save", "Ne pas enregistrer")
        case "revert": return fgLocalized("Revert", "Rétablir")
        default: return kind
        }
    }

    /// Shows an alert; the index of the chosen action, nil if it couldn't be shown.
    private func ask(title: String, message: String, actions: [(String, UIAlertAction.Style)]) async -> Int? {
        guard let top = presenter()?.topPresented, top.viewIfLoaded?.window != nil else { return nil }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: title.isEmpty ? nil : title, message: message.isEmpty ? nil : message,
                                          preferredStyle: .alert)
            for (index, action) in actions.enumerated() {
                alert.addAction(UIAlertAction(title: action.0, style: action.1) { _ in
                    continuation.resume(returning: index)
                })
            }
            top.present(alert, animated: true)
        }
    }

    /// Shows an alert with text fields; their values, nil if cancelled.
    private func askText(title: String, message: String, fields: [(String, Bool)]) async -> [String]? {
        guard let top = presenter()?.topPresented, top.viewIfLoaded?.window != nil else { return nil }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: title.isEmpty ? nil : title, message: message.isEmpty ? nil : message,
                                          preferredStyle: .alert)
            for (value, secure) in fields {
                alert.addTextField { field in
                    field.text = value
                    field.isSecureTextEntry = secure
                }
            }
            alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel) { _ in
                continuation.resume(returning: nil)
            })
            alert.addAction(UIAlertAction(title: fgLocalized("OK", "OK"), style: .default) { _ in
                continuation.resume(returning: alert.textFields?.map { $0.text ?? "" } ?? [])
            })
            top.present(alert, animated: true)
        }
    }

    // MARK: - <select>

    private func presentChoice(_ request: SelectPromptRequest) async -> PromptResponse? {
        guard let top = presenter()?.topPresented, top.viewIfLoaded?.window != nil else { return nil }
        var flat: [PromptChoice] = []
        for choice in request.choices {
            if let items = choice.items { flat += items } else if !choice.separator { flat.append(choice) }
        }
        flat = flat.filter { !$0.separator }
        return await withCheckedContinuation { continuation in
            let list = ChoiceListViewController(choices: flat, multiple: request.mode == "multiple") { ids in
                continuation.resume(returning: ids.map { PromptResponse.choices($0) })
            }
            let navigation = UINavigationController(rootViewController: list)
            navigation.modalPresentationStyle = .formSheet
            top.present(navigation, animated: true)
        }
    }
}

/// The options of a <select>: tap one (or several, then Done).
private final class ChoiceListViewController: UITableViewController {
    private let choices: [PromptChoice]
    private let multiple: Bool
    private var selected: Set<String>
    private var completion: (([String]?) -> Void)?

    init(choices: [PromptChoice], multiple: Bool, completion: @escaping ([String]?) -> Void) {
        self.choices = choices
        self.multiple = multiple
        selected = Set(choices.filter(\.selected).map(\.id))
        self.completion = completion
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "choice")
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        if multiple {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let index = choices.firstIndex(where: { selected.contains($0.id) }) {
            tableView.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: false)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        finish(nil)
    }

    private func finish(_ ids: [String]?) {
        completion?(ids)
        completion = nil
    }

    @objc private func cancel() {
        finish(nil)
        dismiss(animated: true)
    }

    @objc private func done() {
        finish(choices.map(\.id).filter { selected.contains($0) })
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        choices.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "choice", for: indexPath)
        let choice = choices[indexPath.row]
        cell.textLabel?.text = choice.label
        cell.textLabel?.textColor = choice.disabled ? Palette.secondaryText : .black
        cell.accessoryType = selected.contains(choice.id) ? .checkmark : .none
        cell.tintColor = Palette.green
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let choice = choices[indexPath.row]
        guard !choice.disabled else { return }
        if multiple {
            if selected.contains(choice.id) { selected.remove(choice.id) } else { selected.insert(choice.id) }
            tableView.reloadRows(at: [indexPath], with: .none)
        } else {
            finish([choice.id])
            dismiss(animated: true)
        }
    }
}
