//
//  KeyboardViewController.swift
//  InstaReplyKeyboard
//
//  Main controller for the custom keyboard extension
//

import UIKit
import SwiftUI

// MARK: - NSLayoutConstraint Extension

extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}

// MARK: - KeyboardViewController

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

        // Use inputView instead of view to avoid constraint conflicts
        // This lets iOS handle system keyboard UI properly
        guard let inputView = inputView else {
            // Fallback to regular view if inputView is nil
            view.addSubview(hostingController.view)
            hostingController.didMove(toParent: self)

            hostingController.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
                hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])

            hostingController.view.backgroundColor = .clear
            view.backgroundColor = .clear
            return
        }

        inputView.addSubview(hostingController.view)
        hostingController.didMove(toParent: self)

        // Setup constraints with lower priority to avoid conflicts with system constraints
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false

        // Use very low priorities to let iOS manage the layout
        let topConstraint = hostingController.view.topAnchor.constraint(equalTo: inputView.topAnchor)
        topConstraint.priority = .defaultLow - 1 // Even lower priority

        let bottomConstraint = hostingController.view.bottomAnchor.constraint(equalTo: inputView.bottomAnchor)
        bottomConstraint.priority = .defaultLow - 1

        let heightConstraint = hostingController.view.heightAnchor.constraint(equalToConstant: 280)
        heightConstraint.priority = .defaultLow - 2 // Lowest priority

        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: inputView.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: inputView.trailingAnchor),
            topConstraint,
            bottomConstraint,
            heightConstraint
        ])

        // Use native keyboard background (transparent)
        hostingController.view.backgroundColor = .clear
        inputView.backgroundColor = .clear
        view.backgroundColor = .clear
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
}
