// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

// FireGecko for iOS 12: shared helpers. The app is compiled with the iOS 13
// SDK level (GeckoView needs Swift concurrency) but runs on iOS 12, so nothing
// here uses an API newer than iOS 12: no SF Symbols, no system colors, no
// UIMenu, no scenes.

import UIKit

/// FireGecko's own strings, in French or English.
func fgLocalized(_ english: String, _ french: String) -> String {
    (Locale.preferredLanguages.first ?? "").hasPrefix("fr") ? french : english
}

enum Palette {
    static let green = UIColor(red: 0.30, green: 0.76, blue: 0.23, alpha: 1)
    static let yellow = UIColor(red: 1.0, green: 0.82, blue: 0.12, alpha: 1)
    static let bar = UIColor(white: 0.97, alpha: 1)
    static let field = UIColor(white: 0.90, alpha: 1)
    static let secondaryText = UIColor(white: 0.45, alpha: 1)
}

extension UIColor {
    convenience init?(cssHex: String?) {
        guard var hex = cssHex?.trimmingCharacters(in: .whitespaces).lowercased(), hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else { return nil }
        let rgb = hex.count == 8 ? value >> 8 : value
        let alpha = hex.count == 8 ? CGFloat(value & 0xff) / 255 : 1
        self.init(red: CGFloat((rgb >> 16) & 0xff) / 255,
                  green: CGFloat((rgb >> 8) & 0xff) / 255,
                  blue: CGFloat(rgb & 0xff) / 255,
                  alpha: alpha)
    }

    var isLight: Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (0.299 * red + 0.587 * green + 0.114 * blue) > 0.6
    }
}

/// Toolbar icons drawn by hand (SF Symbols need iOS 13).
enum Icons {
    enum Kind { case back, forward, tabs, menu, close, plus }

    static func image(_ kind: Kind, size: CGFloat = 24) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        let image = UIGraphicsImageRenderer(size: rect.size).image { _ in
            let unit = size / 24
            let path = UIBezierPath()
            path.lineWidth = 2 * unit
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            switch kind {
            case .back:
                path.move(to: CGPoint(x: 15 * unit, y: 4 * unit))
                path.addLine(to: CGPoint(x: 7 * unit, y: 12 * unit))
                path.addLine(to: CGPoint(x: 15 * unit, y: 20 * unit))
            case .forward:
                path.move(to: CGPoint(x: 9 * unit, y: 4 * unit))
                path.addLine(to: CGPoint(x: 17 * unit, y: 12 * unit))
                path.addLine(to: CGPoint(x: 9 * unit, y: 20 * unit))
            case .tabs:
                path.append(UIBezierPath(roundedRect: CGRect(x: 4 * unit, y: 7 * unit, width: 13 * unit, height: 13 * unit),
                                         cornerRadius: 3 * unit))
                path.move(to: CGPoint(x: 8 * unit, y: 4 * unit))
                path.addLine(to: CGPoint(x: 17 * unit, y: 4 * unit))
                path.addQuadCurve(to: CGPoint(x: 20 * unit, y: 7 * unit), controlPoint: CGPoint(x: 20 * unit, y: 4 * unit))
                path.addLine(to: CGPoint(x: 20 * unit, y: 16 * unit))
            case .menu:
                for x in [5, 12, 19] {
                    path.append(UIBezierPath(ovalIn: CGRect(x: CGFloat(x) * unit - 1.5 * unit, y: 10.5 * unit,
                                                            width: 3 * unit, height: 3 * unit)))
                }
                UIColor.black.setFill()
                path.fill()
            case .close:
                path.move(to: CGPoint(x: 6 * unit, y: 6 * unit))
                path.addLine(to: CGPoint(x: 18 * unit, y: 18 * unit))
                path.move(to: CGPoint(x: 18 * unit, y: 6 * unit))
                path.addLine(to: CGPoint(x: 6 * unit, y: 18 * unit))
            case .plus:
                path.move(to: CGPoint(x: 12 * unit, y: 5 * unit))
                path.addLine(to: CGPoint(x: 12 * unit, y: 19 * unit))
                path.move(to: CGPoint(x: 5 * unit, y: 12 * unit))
                path.addLine(to: CGPoint(x: 19 * unit, y: 12 * unit))
            }
            UIColor.black.setStroke()
            path.stroke()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}

/// The green-to-yellow loading bar.
final class GradientProgressView: UIView {
    private let fill = CAGradientLayer()
    var progress: CGFloat = 0 {
        didSet { setNeedsLayout() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        fill.colors = [Palette.green.cgColor, Palette.yellow.cgColor]
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(fill)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * min(max(progress, 0), 1), height: bounds.height)
        CATransaction.commit()
    }

    func set(progress: CGFloat, loading: Bool) {
        if loading {
            alpha = 1
            UIView.animate(withDuration: 0.2) {
                self.progress = max(progress, 0.05)
                self.layoutIfNeeded()
            }
        } else {
            self.progress = 1
            UIView.animate(withDuration: 0.3, delay: 0.2, options: [], animations: { self.alpha = 0 }, completion: { _ in
                if self.alpha == 0 { self.progress = 0 }
            })
        }
    }
}

/// Top view controller able to present something.
extension UIViewController {
    var topPresented: UIViewController {
        var top: UIViewController = self
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }
}
