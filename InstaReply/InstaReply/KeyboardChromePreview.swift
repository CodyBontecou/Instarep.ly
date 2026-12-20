//
//  KeyboardChromePreview.swift
//  Instarep.ly
//
//  DEBUG-only screen (launch argument -keyboardChromePreview) that hosts the real keyboard
//  toolbar, toasts and profile picker with sample profiles, so UI tests can exercise them
//  without enabling the keyboard extension in system Settings.
//

#if DEBUG
import SwiftUI

struct KeyboardChromePreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGenerating = false
    @State private var showProfilePicker = false
    @State private var showSuccess = false
    @State private var errorMessage: String?
    @State private var selectedProfile: UserProfile?

    private let profiles = [
        UserProfile(id: "sample-friends", name: "Sample Friends", isDefault: true),
        UserProfile(id: "sample-work", name: "Sample Work", preset: .professionalBrief)
    ]

    var body: some View {
        ZStack {
            Color.keyboardLetterKey.ignoresSafeArea()

            VStack(spacing: 16) {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier(reduceMotion ? "reduce-motion-on" : "reduce-motion-off")

                CompactToolbarView(
                    selectedProfile: selectedProfile,
                    profiles: profiles,
                    isLoadingProfiles: false,
                    isGenerating: $isGenerating,
                    showProfilePicker: $showProfilePicker,
                    onGenerateTap: {}
                )
                .padding(.horizontal, 8)

                Button("Toggle generating") { isGenerating.toggle() }
                Button("Show success toast") { showSuccess = true }
                Button("Hide success toast") { showSuccess = false }
                Button("Show error toast") { errorMessage = "Sample error" }
                Button("Hide error toast") { errorMessage = nil }

                Spacer()
            }
            .padding(.top, 60)

            KeyboardOverlays(
                showSuccess: showSuccess,
                errorMessage: errorMessage,
                profiles: profiles,
                selectedProfile: selectedProfile,
                showProfilePicker: $showProfilePicker,
                onProfileSelected: { profile in
                    selectedProfile = profile
                    withMotionAnimation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) {
                        showProfilePicker = false
                    }
                },
                onManageProfiles: {}
            )
        }
    }
}
#endif
