//
//  KeyboardViewController.swift
//  InstaReplyKeyboard
//
//  Main controller for the custom keyboard extension
//

import UIKit
import SwiftUI
import KeyboardKit

// MARK: - KeyboardViewController

class KeyboardViewController: KeyboardInputViewController {

    override func viewDidLoad() {
        super.viewDidLoad()
        checkAndRecordFullAccessStatus()
    }

    override func viewWillSetupKeyboardView() {
        super.viewWillSetupKeyboardView()
        checkAndRecordFullAccessStatus()

        setupKeyboardView { controller in
            InstaReplyKeyboardView(controller: controller)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        checkAndRecordFullAccessStatus()
        print("🔑 KeyboardViewController.viewDidAppear() called")
    }

    private func checkAndRecordFullAccessStatus() {
        // Check if we have "Allow Full Access" enabled.
        // Without full access, the keyboard cannot use UIPasteboard.
        KeyboardPermissionsChecker.shared.updateFullAccessStatus(hasAccess: hasFullAccess)
    }

    func clearText() {
        // Move the cursor to the end, then delete everything before it.
        if let textAfter = textDocumentProxy.documentContextAfterInput {
            for _ in textAfter {
                adjustTextPosition(by: 1)
            }
        }

        var deletedCharacters = 0
        while textDocumentProxy.documentContextBeforeInput?.isEmpty == false,
              deletedCharacters < 10_000 {
            deleteBackward()
            deletedCharacters += 1
        }
    }

    func getText() -> String? {
        textDocumentProxy.documentContextBeforeInput
    }

    func getSelectedText() -> String? {
        // iOS doesn't provide easy access to selected text in keyboard extensions.
        // Users should copy the comment they want to reply to, then generate from clipboard.
        textDocumentProxy.documentContextBeforeInput
    }
}
