// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Shared
import SnapKit
import UIKit

/// The tour's web app tutorial: how to put a site on the Home Screen, step by
/// step, with the pictures of the buttons to look for.
final class FireGeckoWebAppCard: UIView, CardTheme {
    var nextClosure: (() -> Void)?

    private var textColour: UIColor { theme == .dark ? .white : .black }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = theme == .dark ? UIColor.Firefox.DarkGrey10 : .white

        let title = label(fgLocalized("Your sites as apps", "Tes sites en apps"), size: 26, weight: .semibold)
        title.textAlignment = .center
        let intro = label(
            fgLocalized("A web app opens full screen from its own icon, with its own accounts and cookies.",
                        "Une web app s’ouvre en plein écran depuis sa propre icône, avec ses propres comptes et cookies."),
            size: 16)
        intro.textAlignment = .center

        let steps = UIStackView(arrangedSubviews: [
            step(1, UIImage(named: "menu-More-Options")?.withRenderingMode(.alwaysTemplate),
                 fgLocalized("Open the site, then tap ••• in the address bar.",
                             "Ouvre le site, puis touche ••• dans la barre d’adresse.")),
            step(2, UIImage(named: "action_share")?.withRenderingMode(.alwaysTemplate),
                 fgLocalized("Tap Share.", "Touche Partager.")),
            step(3, FireGeckoShareActivities.addToHomeScreenSymbol,
                 fgLocalized("Pick Add to Home Screen. If you don’t see it, slide the bottom row to the left.",
                             "Choisis « Sur l’écran d’accueil ». Si tu ne le vois pas, fais glisser la rangée du bas vers la gauche.")),
            step(4, nil,
                 fgLocalized("Change the name if you like, then tap Add. The icon appears on your Home Screen.",
                             "Change le nom si tu veux, puis touche Ajouter. L’icône apparaît sur ton écran d’accueil.")),
        ])
        steps.axis = .vertical
        steps.spacing = 18

        let content = UIStackView(arrangedSubviews: [title, intro, steps])
        content.axis = .vertical
        content.spacing = 22

        let next = UIButton(type: .system)
        next.setTitle(fgLocalized("Continue", "Continuer"), for: .normal)
        next.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        next.setTitleColor(.white, for: .normal)
        next.backgroundColor = UIColor.Photon.Blue50
        next.layer.cornerRadius = 10
        next.addTarget(self, action: #selector(tapNext), for: .touchUpInside)

        // Scrolls on a small screen (iPhone 5s) or with a long text.
        let scroll = UIScrollView()
        scroll.addSubview(content)
        addSubview(scroll)
        addSubview(next)
        next.snp.makeConstraints { make in
            make.left.right.equalToSuperview().inset(24)
            make.bottom.equalTo(safeArea.bottom).offset(-16)
            make.height.equalTo(46)
        }
        scroll.snp.makeConstraints { make in
            make.top.equalTo(safeArea.top)
            make.left.right.equalToSuperview()
            make.bottom.equalTo(next.snp.top).offset(-12)
        }
        content.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(28)
            make.bottom.equalToSuperview().offset(-12)
            make.left.right.equalToSuperview().inset(24)
            make.width.equalToSuperview().offset(-48)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func tapNext() { nextClosure?() }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = textColour
        label.font = UIFont.systemFont(ofSize: size, weight: weight)
        label.numberOfLines = 0
        return label
    }

    /// "1", what to do, and the button's picture.
    private func step(_ number: Int, _ picture: UIImage?, _ text: String) -> UIView {
        let badge = label("\(number)", size: 16, weight: .bold)
        badge.textAlignment = .center
        badge.textColor = .white
        badge.backgroundColor = UIColor.Photon.Blue50
        badge.layer.cornerRadius = 15
        badge.clipsToBounds = true
        badge.snp.makeConstraints { make in make.width.height.equalTo(30) }

        let row = UIStackView(arrangedSubviews: [badge, label(text, size: 16)])
        row.spacing = 14
        row.alignment = .center
        if let picture {
            let view = UIImageView(image: picture)
            view.tintColor = textColour
            view.contentMode = .scaleAspectFit
            view.snp.makeConstraints { make in make.width.height.equalTo(26) }
            row.addArrangedSubview(view)
        }
        return row
    }
}
