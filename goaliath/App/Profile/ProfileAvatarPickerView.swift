//
//  ProfileAvatarPickerView.swift
//  goaliath
//
//  Created by Daudi Sagala on 11/25/26.
//


import SwiftUI

struct ProfileAvatarPickerView: View {

    @Environment(\.dismiss) private var dismiss

    let currentAvatar: ProfileAvatar?
    let onSelect: (ProfileAvatar) -> Void

    @State private var selectedAvatar: ProfileAvatar?

    private let columns = [
        GridItem(.adaptive(minimum: 75), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {

                Text("Choose your avatar")
                    .font(.custom("Fredoka-Regular", size: 30))
                    .foregroundStyle(ProfilePalette.primary)

                Text("Pick something that feels like you.")
                    .font(.system(size: 16))
                    .foregroundStyle(ProfilePalette.secondary)

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(ProfileAvatar.all) { avatar in
                            avatarButton(avatar)
                        }
                    }
                    .padding(8)
                }

                Button {
                    guard let selectedAvatar else { return }

                    onSelect(selectedAvatar)
                    dismiss()
                } label: {
                    Text("Use this avatar")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .foregroundStyle(.white)
                        .background(
                            ProfilePalette.accent,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .disabled(selectedAvatar == nil)
                .opacity(selectedAvatar == nil ? 0.5 : 1)
            }
            .padding(24)
            .background(ProfilePalette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Cancel")
                    }
                }
            }
            .onAppear {
                selectedAvatar = currentAvatar
            }
        }
    }

    private func avatarButton(
        _ avatar: ProfileAvatar
    ) -> some View {

        let isSelected = selectedAvatar == avatar

        return Button {
            withAnimation(.spring(response: 0.3)) {
                selectedAvatar = avatar
            }
        } label: {
            VStack(spacing: 8) {

                ZStack(alignment: .bottomTrailing) {

                    Circle()
                        .fill(avatar.background)
                        .frame(width: 68, height: 68)
                        .overlay {
                            Text(avatar.emoji)
                                .font(.system(size: 36))
                        }
                        .padding(4)
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    isSelected
                                        ? ProfilePalette.accent
                                        : Color.clear,
                                    lineWidth: 3
                                )
                        }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(ProfilePalette.accent)
                            .background(.white, in: Circle())
                    }
                }

                Text(avatar.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ProfilePalette.primary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(avatar.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}