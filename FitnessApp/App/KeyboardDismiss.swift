import SwiftUI
import UIKit

struct KeyboardDismissInstaller: UIViewRepresentable {
    static let gestureName = "gymboy.dismissKeyboard"

    func makeUIView(context: Context) -> KeyboardDismissView {
        let view = KeyboardDismissView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: KeyboardDismissView, context: Context) {
        uiView.coordinator = context.coordinator
        context.coordinator.attach(to: uiView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class KeyboardDismissView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func attach(to view: UIView) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, let window = view.window else { return }
                if window.gestureRecognizers?.contains(where: { $0.name == KeyboardDismissInstaller.gestureName }) == true {
                    return
                }
                let tap = UITapGestureRecognizer(target: self, action: #selector(dismiss))
                tap.cancelsTouchesInView = false
                tap.delegate = self
                tap.name = KeyboardDismissInstaller.gestureName
                window.addGestureRecognizer(tap)
            }
        }

        @objc func dismiss() {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if current is UITextField || current is UITextView { return false }
                let name = String(describing: type(of: current))
                if name.contains("TextField") || name.contains("TextView") { return false }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
