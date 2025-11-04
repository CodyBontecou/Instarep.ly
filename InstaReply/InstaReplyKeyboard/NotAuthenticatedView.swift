//
//  NotAuthenticatedView.swift
//  InstaReplyKeyboard
//
//  View shown when user needs to sign in
//

import SwiftUI

struct NotAuthenticatedView: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "person.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.blue)

            Text("Sign In Required")
                .font(.headline)
                .fontWeight(.semibold)

            Text("Please open the Instarep.ly app and sign in to use the keyboard.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
