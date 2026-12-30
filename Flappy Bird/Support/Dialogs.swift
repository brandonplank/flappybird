//
//  Dialogs.swift
//  Flappy Bird
//
//  The system's dialogs, for typing. Apple Watch does without.
//

#if !os(watchOS)
import SpriteKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Dialogs {

    enum NameAnswer {
        case name(String)
        case delete
    }

    /// - Parameters:
    ///   - confirm: The button that takes the name.
    ///   - delete: The button that deletes the player. Nil to leave it out.
    static func askName(
        title: String,
        message: String,
        name: String,
        confirm: String,
        delete: String?,
        from view: SKView,
        then answer: @escaping (NameAnswer) -> Void
    ) {
        #if os(macOS)
        let field = NSTextField(string: name)
        field.frame.size = NSSize(width: 230, height: 24)

        let alert = makeAlert(title, message, buttons: [confirm, localized("Cancel")])
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        if let delete {
            alert.addButton(withTitle: delete).hasDestructiveAction = true
        }

        switch alert.runModal() {
        case .alertFirstButtonReturn: answer(.name(field.stringValue))
        case .alertThirdButtonReturn: answer(.delete)
        default: break
        }
        #else
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField {
            $0.text = name
            $0.autocapitalizationType = .allCharacters
            $0.autocorrectionType = .no
            $0.clearButtonMode = .always
            $0.returnKeyType = .done
        }
        alert.addAction(UIAlertAction(title: confirm, style: .default) { [weak alert] _ in
            answer(.name(alert?.textFields?.first?.text ?? ""))
        })

        if let delete {
            alert.addAction(UIAlertAction(title: delete, style: .destructive) { _ in
                answer(.delete)
            })
        }

        alert.addAction(UIAlertAction(title: localized("Cancel"), style: .cancel))
        present(alert, from: view)
        #endif
    }

    static func confirm(
        title: String,
        message: String,
        delete: String,
        from view: SKView,
        then confirmed: @escaping () -> Void
    ) {
        #if os(macOS)
        let alert = makeAlert(title, message, buttons: [localized("Cancel")])
        alert.addButton(withTitle: delete).hasDestructiveAction = true

        if alert.runModal() == .alertSecondButtonReturn {
            confirmed()
        }
        #else
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: delete, style: .destructive) { _ in confirmed() })
        alert.addAction(UIAlertAction(title: localized("Cancel"), style: .cancel))
        present(alert, from: view)
        #endif
    }

    static func tell(title: String, message: String, from view: SKView) {
        #if os(macOS)
        _ = makeAlert(title, message, buttons: [localized("OK")]).runModal()
        #else
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localized("OK"), style: .default))
        present(alert, from: view)
        #endif
    }

    #if os(macOS)
    private static func makeAlert(_ title: String, _ message: String, buttons: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }
    #else
    private static func present(_ controller: UIViewController, from view: SKView) {
        var top = view.window?.rootViewController

        while let next = top?.presentedViewController, !next.isBeingDismissed {
            top = next
        }

        top?.present(controller, animated: true)
    }
    #endif
}
#endif
