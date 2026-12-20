//
//  KeyboardChrome.swift
//  InstaReply
//
//  Keyboard toolbar, toasts and profile picker. Shared by the keyboard extension
//  and (in DEBUG builds) the in-app keyboard preview used by UI tests.
//

import SwiftUI
import UIKit

// MARK: - Haptic Feedback Helper

func triggerHaptic(style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    let generator = UIImpactFeedbackGenerator(style: style)
    generator.impactOccurred()
}

// MARK: - Toast

struct KeyboardToast: View {
    let systemImage: String
    let message: String
    let backgroundColor: Color

    var body: some View {
        VStack {
            Spacer()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundColor(.white)
                    .font(.caption)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.caption)
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .background(backgroundColor.opacity(0.95))
            .cornerRadius(20)
            .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
            .padding(.bottom, 16)
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Profile Picker View

struct ProfilePickerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let profiles: [UserProfile]
    let selectedProfile: UserProfile?
    @Binding var showPicker: Bool
    let onProfileSelected: (UserProfile?) -> Void
    let onManageProfiles: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture {
                    withMotionAnimation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) {
                        showPicker = false
                    }
                }
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    NoProfilePickerRowView(
                        isSelected: selectedProfile == nil,
                        onTap: {
                            onProfileSelected(nil)
                        }
                    )

                    if !profiles.isEmpty {
                        Divider()
                            .padding(.horizontal, 12)
                    }

                    if profiles.isEmpty {
                        HStack {
                            Text("No profiles available")
                                .font(.system(.subheadline))
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    } else {
                        ForEach(profiles) { profile in
                            ProfilePickerRowView(
                                profile: profile,
                                isSelected: profile.id == selectedProfile?.id,
                                onTap: {
                                    onProfileSelected(profile)
                                }
                            )

                            if profile.id != profiles.last?.id {
                                Divider()
                                    .padding(.horizontal, 12)
                            }
                        }
                    }

                    Divider()
                        .padding(.top, 4)

                    Button(action: {
                        withMotionAnimation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) {
                            showPicker = false
                        }
                        onManageProfiles()
                    }) {
                        HStack {
                            Image(systemName: "gearshape")
                                .font(.system(.subheadline))
                                .accessibilityHidden(true)
                            Text("Manage Profiles")
                                .font(.system(.subheadline, weight: .medium))
                            Spacer()
                            Image(systemName: "arrow.up.forward")
                                .font(.system(.caption))
                                .foregroundColor(.secondary)
                                .accessibilityHidden(true)
                        }
                        .foregroundColor(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .accessibilityHint("Opens InstaReply to manage your profiles")
                }
                .background(Color.keyboardLetterKey)
                .cornerRadius(12)
                .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                Spacer()
            }
        }
        .motionTransition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)), reduceMotion: reduceMotion)
    }
}

struct NoProfilePickerRowView: View {
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.rectangle")
                    .font(.system(.subheadline))
                    .foregroundColor(.keyboardKeyText)
                    .frame(width: 28, height: 28)
                    .background(Color(.systemGray5))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("No Profile")
                        .font(.system(.subheadline, weight: .medium))
                        .foregroundColor(.primary)
                    Text("Use general reply settings")
                        .font(.system(.caption))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(.brandPrimary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ProfilePickerRowView: View {
    let profile: UserProfile
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: profile.preset.icon)
                    .font(.system(.subheadline))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(
                        LinearGradient(
                            colors: [Color.brandPrimary, Color.brandMedium],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .font(.system(.subheadline, weight: .medium))
                            .foregroundColor(.primary)

                        if profile.isDefault {
                            Text("Default")
                                .font(.system(.caption2, weight: .medium))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(.systemGray5))
                                .cornerRadius(4)
                        }
                    }

                    Text(profile.preset.rawValue.capitalized)
                        .font(.system(.caption))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(.brandPrimary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Compact Toolbar

struct CompactToolbarView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selectedProfile: UserProfile?
    let profiles: [UserProfile]
    let isLoadingProfiles: Bool
    @Binding var isGenerating: Bool
    @Binding var showProfilePicker: Bool
    let onGenerateTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                Button(action: toggleProfilePicker) {
                    HStack(spacing: 6) {
                        profileIcon

                        if isLoadingProfiles && profiles.isEmpty {
                            ProgressView()
                                .scaleEffect(0.7)
                            Text("Loading")
                                .font(.system(.subheadline, weight: .regular))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        } else {
                            Text(selectedProfile?.name ?? "No Profile")
                                .font(.system(.subheadline, weight: .regular))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 84, alignment: .leading)
                        }
                    }
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selectedProfile?.name ?? "No Profile")
                .accessibilityValue(showProfilePicker ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows the list of reply profiles")

                Button(action: toggleProfilePicker) {
                    Image(systemName: "chevron.down")
                        .font(.system(.caption2, weight: .semibold))
                        .foregroundColor(Color.keyboardKeyText.opacity(0.7))
                        .frame(width: 24, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Choose profile")
                .accessibilityValue(showProfilePicker ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows the list of reply profiles")
                .buttonStyle(.plain)
            }

            Spacer()

            Button(action: onGenerateTap) {
                Group {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(0.7)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(.callout, weight: .semibold))
                    }
                }
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(isGenerating ? Color.brandMedium : Color.brandPrimary)
                .clipShape(Circle())
            }
            .accessibilityLabel(isGenerating ? "Generating reply" : "Generate reply")
            .accessibilityHint("Generates a reply to the text on your clipboard and inserts it")
            .disabled(isGenerating)
            .buttonStyle(.plain)
        }
    }

    private func toggleProfilePicker() {
        triggerHaptic()
        withMotionAnimation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) {
            showProfilePicker.toggle()
        }
    }

    private var profileIcon: some View {
        profileIconImage.accessibilityHidden(true)
    }

    @ViewBuilder
    private var profileIconImage: some View {
        if let profile = selectedProfile {
            Image(systemName: profile.preset.icon)
                .font(.system(.callout))
                .foregroundColor(.keyboardKeyText)
                .frame(width: 24, height: 32)
        } else {
            Image(systemName: "person.crop.rectangle")
                .font(.system(.callout))
                .foregroundColor(Color.keyboardKeyText.opacity(0.7))
                .frame(width: 24, height: 32)
        }
    }

}

// MARK: - Keyboard Colors

extension Color {
    // Native iOS keyboard colors - adaptive for light/dark mode.
    static let keyboardLetterKey = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor(red: 0.26, green: 0.26, blue: 0.28, alpha: 1.0)
        } else {
            return UIColor.white
        }
    })

    static let keyboardKeyText = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor.white
        } else {
            return UIColor.black
        }
    })
}

// MARK: - Overlays

/// Success/error toasts and the profile picker drawn above the keyboard.
struct KeyboardOverlays: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let showSuccess: Bool
    let errorMessage: String?
    let profiles: [UserProfile]
    let selectedProfile: UserProfile?
    @Binding var showProfilePicker: Bool
    let onProfileSelected: (UserProfile?) -> Void
    let onManageProfiles: () -> Void

    var body: some View {
        Group {
            if showSuccess {
                KeyboardToast(
                    systemImage: "checkmark.circle.fill",
                    message: "Reply inserted!",
                    backgroundColor: .green
                )
                .motionTransition(.move(edge: .bottom).combined(with: .opacity), reduceMotion: reduceMotion)
            }

            if let error = errorMessage {
                KeyboardToast(
                    systemImage: "exclamationmark.triangle.fill",
                    message: error,
                    backgroundColor: .red
                )
                .motionTransition(.move(edge: .bottom).combined(with: .opacity), reduceMotion: reduceMotion)
            }

            if showProfilePicker {
                ProfilePickerView(
                    profiles: profiles,
                    selectedProfile: selectedProfile,
                    showPicker: $showProfilePicker,
                    onProfileSelected: onProfileSelected,
                    onManageProfiles: onManageProfiles
                )
            }
        }
        .motionAnimation(.spring(response: 0.3), value: showSuccess)
        .motionAnimation(.spring(response: 0.3), value: errorMessage)
        .motionAnimation(.easeInOut(duration: 0.2), value: showProfilePicker)
    }
}
