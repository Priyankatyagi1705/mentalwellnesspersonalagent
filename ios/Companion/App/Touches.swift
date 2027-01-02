#if os(iOS) && DEBUG
import SwiftUI
import UIKit

/// `-touches`: a soft dot under the finger, so a filmed run shows what is being pressed.
final class TouchDots: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private var dots: [UITouch: UIView] = [:]

    static func attach() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in scene.windows where !(w.gestureRecognizers ?? []).contains(where: { $0 is TouchDots }) {
                let g = TouchDots(); g.delegate = g; g.cancelsTouchesInView = false; g.delaysTouchesEnded = false
                w.addGestureRecognizer(g)
            }
        }
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches {
            let d = UIView(frame: CGRect(x: 0, y: 0, width: 46, height: 46))
            d.backgroundColor = UIColor(white: 0.25, alpha: 0.32); d.layer.cornerRadius = 23
            d.layer.borderColor = UIColor(white: 1, alpha: 0.9).cgColor; d.layer.borderWidth = 2
            d.isUserInteractionEnabled = false; d.center = t.location(in: view); d.layer.zPosition = 9999
            view?.addSubview(d); dots[t] = d
            d.transform = .init(scaleX: 1.5, y: 1.5); UIView.animate(withDuration: 0.15) { d.transform = .identity }
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { for t in touches { dots[t]?.center = t.location(in: view) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    private func lift(_ touches: Set<UITouch>) {
        for t in touches { if let d = dots.removeValue(forKey: t) { UIView.animate(withDuration: 0.35, delay: 0.12, animations: { d.alpha = 0 }) { _ in d.removeFromSuperview() } } }
        if dots.isEmpty { state = .failed }
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
#endif
