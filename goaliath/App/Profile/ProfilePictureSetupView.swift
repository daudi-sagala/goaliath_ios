//
//  ProfilePictureSetupView.swift
//  goaliath
//
//  Created by Daudi Sagala on 11/25/26.
//


import SwiftUI
import PhotosUI
import UIKit

struct ProfilePictureSetupView: View {

    let firstName: String
    let lastName: String

    let onComplete: (ProfilePictureSelection) async throws -> Void

    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var selectedImage: UIImage?
    @State private var selectedAvatar: ProfileAvatar?

    @State private var showAvatarPicker = false
    @State private var isLoadingPhoto = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var fullName: String {
        "\(firstName) \(lastName)"
    }

    private var hasSelection: Bool {
        photoData != nil || selectedAvatar != nil
    }

    private var isBusy: Bool {
        isSaving || isLoadingPhoto
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {

                header

                introduction

                profilePreview

                photoPicker

                avatarSection

                if hasSelection {
                    continueButton
                }

                skipButton

                footer
            }
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 28)
        }
        .background {
            ProfilePalette.background
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showAvatarPicker) {

            ProfileAvatarPickerView(
                currentAvatar: selectedAvatar
            ) { avatar in

                photoItem = nil
                photoData = nil
                selectedImage = nil

                selectedAvatar = avatar
            }
            .presentationDetents([.large])
        }
        .task(id: photoItem) {

            guard let photoItem else {
                isLoadingPhoto = false
                return
            }

            await loadPhoto(photoItem)
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .interactiveDismissDisabled(isSaving)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 8) {

            Text("Goaliath")
                .font(.custom("Fredoka-Regular", size: 38))
                .foregroundStyle(ProfilePalette.primary)

            Text("One last step")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ProfilePalette.secondary)
        }
    }

    // MARK: - Introduction

    private var introduction: some View {

        VStack(spacing: 12) {

            Text("Put a face to your name.")
                .font(.custom("Fredoka-Regular", size: 32))
                .foregroundStyle(ProfilePalette.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(
                "People are more likely to connect with you " +
                "when you have a profile picture."
            )
            .font(.system(size: 17))
            .foregroundStyle(ProfilePalette.secondary)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
        }
    }

    // MARK: - Profile preview

    private var profilePreview: some View {

        ZStack(alignment: .bottomTrailing) {

            Group {

                if hasSelection {

                    ProfilePictureView(
                        name: fullName,
                        localImage: selectedImage,
                        avatarID: selectedAvatar?.id,
                        size: 150
                    )

                } else {

                    Circle()
                        .fill(
                            ProfilePalette.secondary.opacity(0.13)
                        )
                        .frame(width: 150, height: 150)
                        .overlay {
                            Image(systemName: "person.fill")
                                .font(.system(size: 76))
                                .foregroundStyle(
                                    ProfilePalette.secondary.opacity(0.6)
                                )
                        }
                }
            }
            .padding(7)
            .overlay {
                Circle()
                    .strokeBorder(
                        ProfilePalette.secondary.opacity(0.4),
                        style: StrokeStyle(
                            lineWidth: 1.5,
                            dash: [5, 5]
                        )
                    )
            }

            PhotosPicker(
                selection: $photoItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(
                        ProfilePalette.accent,
                        in: Circle()
                    )
                    .overlay {
                        Circle()
                            .stroke(
                                ProfilePalette.background,
                                lineWidth: 4
                            )
                    }
            }
            .disabled(isBusy)
            .accessibilityLabel("Choose profile photo")

            if isLoadingPhoto {
                Circle()
                    .fill(.black.opacity(0.25))
                    .frame(width: 164, height: 164)
                    .overlay {
                        ProgressView()
                            .tint(.white)
                    }
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - Photo picker

    private var photoPicker: some View {

        PhotosPicker(
            selection: $photoItem,
            matching: .images,
            photoLibrary: .shared()
        ) {

            Label(
                photoData == nil
                    ? "Upload a profile picture"
                    : "Change profile picture",
                systemImage: "photo.on.rectangle"
            )
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(17)
            .foregroundStyle(
                hasSelection ? ProfilePalette.accent : .white
            )
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(
                        hasSelection
                            ? ProfilePalette.accent.opacity(0.10)
                            : ProfilePalette.accent
                    )
            }
        }
        .disabled(isBusy)
    }

    // MARK: - Avatar selection

    private var avatarSection: some View {

        VStack(spacing: 15) {

            HStack(spacing: 12) {

                Rectangle()
                    .fill(ProfilePalette.secondary.opacity(0.2))
                    .frame(height: 1)

                Text("or")
                    .font(.system(size: 14))
                    .foregroundStyle(ProfilePalette.secondary)

                Rectangle()
                    .fill(ProfilePalette.secondary.opacity(0.2))
                    .frame(height: 1)
            }

            Text("Express yourself with an avatar")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ProfilePalette.secondary)

            HStack(spacing: 8) {

                ForEach(
                    Array(ProfileAvatar.all.prefix(5))
                ) { avatar in

                    Button {

                        withAnimation(.spring(response: 0.3)) {

                            photoItem = nil
                            photoData = nil
                            selectedImage = nil
                            selectedAvatar = avatar
                        }

                    } label: {

                        Circle()
                            .fill(avatar.background)
                            .frame(width: 46, height: 46)
                            .overlay {
                                Text(avatar.emoji)
                                    .font(.system(size: 26))
                            }
                            .padding(3)
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        selectedAvatar == avatar
                                            ? ProfilePalette.accent
                                            : Color.clear,
                                        lineWidth: 2
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(avatar.name)
                    .accessibilityAddTraits(
                        selectedAvatar == avatar ? .isSelected : []
                    )
                }
            }

            Button {
                showAvatarPicker = true
            } label: {

                HStack(spacing: 6) {

                    Text("Explore avatars")

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ProfilePalette.accent)
            }
        }
        .disabled(isBusy)
    }

    // MARK: - Continue

    private var continueButton: some View {

        Button {
            _Concurrency.Task {
                await completeOnboarding()
            }
        } label: {

            HStack {

                if isSaving {

                    ProgressView()
                        .tint(.white)

                } else {

                    Text("Continue")
                        .font(.system(size: 17, weight: .semibold))

                    Image(systemName: "arrow.right")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(17)
            .foregroundStyle(.white)
            .background(
                ProfilePalette.accent,
                in: RoundedRectangle(cornerRadius: 16)
            )
        }
        .disabled(isBusy)
    }

    // MARK: - Skip

    private var skipButton: some View {

        Button {
            _Concurrency.Task {
                await save(.initials)
            }
        } label: {
            Text("Maybe later")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(ProfilePalette.secondary)
                .padding(.vertical, 6)
        }
        .disabled(isBusy)
    }

    private var footer: some View {

        Text("You can always change your profile picture later.")
            .font(.system(size: 13))
            .foregroundStyle(ProfilePalette.secondary)
            .multilineTextAlignment(.center)
    }

    // MARK: - Load photo
    @MainActor
    private func loadPhoto(
        _ item: PhotosPickerItem
    ) async {

        isLoadingPhoto = true

        defer {
            if photoItem == item {
                isLoadingPhoto = false
            }
        }

        do {

            guard let data = try await item.loadTransferable(
                type: Data.self
            ) else {
                throw ProfilePhotoProcessor
                    .ProcessingError.invalidImage
            }

            let processed = try await _Concurrency.Task.detached(
                priority: .userInitiated
            ) {
                try ProfilePhotoProcessor.process(data)
            }.value

            guard !_Concurrency.Task.isCancelled,
                  photoItem == item else {
                return
            }

            guard let image = UIImage(data: processed) else {
                throw ProfilePhotoProcessor
                    .ProcessingError.invalidImage
            }

            photoData = processed
            selectedImage = image
            selectedAvatar = nil

        } catch {

            guard !_Concurrency.Task.isCancelled,
                  photoItem == item else {
                return
            }

            errorMessage = error.localizedDescription
            photoItem = nil
            isLoadingPhoto = false
        }
    }

    // MARK: - Save

    @MainActor
    private func completeOnboarding() async {

        if let photoData {

            await save(.photo(photoData))

        } else if let selectedAvatar {

            await save(.avatar(selectedAvatar))

        } else {

            await save(.initials)
        }
    }

    @MainActor
    private func save(
        _ selection: ProfilePictureSelection
    ) async {

        guard !isBusy else { return }

        isSaving = true

        defer {
            isSaving = false
        }

        do {
            try await onComplete(selection)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
