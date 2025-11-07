//
//  KeyboardViewController.swift
//  InstaReplyKeyboard
//
//  Main controller for the custom keyboard extension
//

import UIKit
import SwiftUI

class KeyboardViewController: UIInputViewController {

    private var keyboardView: KeyboardView!
    private var hostingController: UIHostingController<KeyboardView>!

    override func viewDidLoad() {
        super.viewDidLoad()

        // Check and record full access status
        checkAndRecordFullAccessStatus()

        // Create SwiftUI keyboard view
        keyboardView = KeyboardView(controller: self)
        hostingController = UIHostingController(rootView: keyboardView)

        // Add as child view controller
        addChild(hostingController)
        view.addSubview(hostingController.view)
        hostingController.didMove(toParent: self)

        // Setup constraints
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func checkAndRecordFullAccessStatus() {
        // Check if we have "Allow Full Access" enabled
        // Without full access, we cannot use UIPasteboard or make network requests
        let hasFullAccess = self.hasFullAccess
        KeyboardPermissionsChecker.shared.updateFullAccessStatus(hasAccess: hasFullAccess)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // Debug: Log that viewDidAppear was called
        print("🔑 KeyboardViewController.viewDidAppear() called")

        // Note: We no longer auto-trigger here because iOS requires user interaction
        // before allowing clipboard access in keyboard extensions. The user will
        // tap the "Auto-Paste & Generate Reply" banner instead.
    }

    // MARK: - Keyboard Actions

    func insertText(_ text: String) {
        textDocumentProxy.insertText(text)
    }

    func deleteBackward() {
        textDocumentProxy.deleteBackward()
    }

    func handleReturn() {
        textDocumentProxy.insertText("\n")
    }

    func switchToNextKeyboard() {
        advanceToNextInputMode()
    }

    func getText() -> String? {
        // Try to get text before cursor
        if let textBefore = textDocumentProxy.documentContextBeforeInput {
            return textBefore
        }
        return nil
    }

    func clearText() {
        // Strategy: Move cursor to the end, then delete everything backwards

        // First, move cursor to the end of the text field
        // by moving forward for each character after the cursor
        if let textAfter = textDocumentProxy.documentContextAfterInput {
            for _ in 0..<textAfter.count {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
            }
        }

        // Now delete all text backwards (everything is before cursor now)
        while textDocumentProxy.documentContextBeforeInput?.isEmpty == false {
            textDocumentProxy.deleteBackward()
        }
    }

    func getSelectedText() -> String? {
        // iOS doesn't provide easy access to selected text in keyboard extensions
        // Users will need to paste the comment they want to reply to
        return textDocumentProxy.documentContextBeforeInput
    }

    func openURL(_ url: URL) {
        // Keyboard extensions can open URLs via the extension context
        var responder: UIResponder? = self
        while let r = responder {
            if let application = r as? UIApplication {
                application.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = r.next
        }

        // Fallback: Try using the selector-based approach
        let selector = #selector(openURL(_:))
        var responder2: UIResponder? = self
        while let r = responder2 {
            if r.responds(to: selector) {
                r.perform(selector, with: url)
                return
            }
            responder2 = r.next
        }
    }
}
