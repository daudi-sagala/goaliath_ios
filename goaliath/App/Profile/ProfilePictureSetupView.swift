import SwiftUI
import PhotosUI
import UIKit

/// Required final signup step for every authenticated account, irrespective of provider.
@MainActor
struct ProfilePictureSetupView: View {
    let profile: UserProfile
    let onComplete: (GoaliathSignupPicture, GoaliathSignupCity) async throws -> Void
    @EnvironmentObject private var auth: GoaliathAuthStore
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var selectedImage: UIImage?
    @State private var selectedAvatar: ProfileAvatar?
    @State private var city = ""
    @State private var region = ""
    @State private var country = ""
    @State private var showCountryPicker = false
    @State private var replaceCity = false
    @State private var showAvatarPicker = false
    @State private var loadingPhoto = false
    @State private var saving = false
    @State private var errorMessage: String?

    private var busy: Bool { loadingPhoto || saving }
    private var hasExistingPicture: Bool {
        guard profile.profilePictureOnboardingCompleted == true else { return false }
        if profile.profilePictureKind == "avatar" { return ProfileAvatar.find(profile.avatarID) != nil }
        if profile.profilePictureKind == "photo" { return URL(string: profile.userImageURL)?.scheme == "https" }
        return false
    }
    private var useExistingCity: Bool { !replaceCity && !(profile.cityKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var picture: GoaliathSignupPicture? {
        if let photoData { return .photo(photoData) }
        if let selectedAvatar { return .avatar(selectedAvatar) }
        return hasExistingPicture ? .existing : nil
    }
    private var chosenCity: GoaliathSignupCity? {
        if useExistingCity { return .existing }
        guard GoaliathSignupCity.validPlace(city, required: true),
              GoaliathSignupCity.validPlace(region, required: false),
              GoaliathSignupCity.countryCodes.contains(country),
              [city, region, country].filter { !$0.isEmpty }.joined(separator: ", ").utf16.count <= 120 else { return nil }
        return .new(city: city, region: region, countryCode: country)
    }
    private func countryName(_ code: String) -> String { Locale.current.localizedString(forRegionCode: code) ?? code }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Goaliath").font(.custom("Fredoka-Regular", size: 38))
                    Text("Finish setting up your account").font(.title2.bold())
                    Text("Help people connect with you and discover the networks in your city.")
                        .font(.subheadline).foregroundStyle(ProfilePalette.secondary)
                        .multilineTextAlignment(.center)
                }
                pictureSection
                citySection
                continueButton
                Button("Sign out", role: .cancel) {
                    _Concurrency.Task { await auth.signOut() }
                }
                .disabled(busy)
                .font(.subheadline)
                .foregroundStyle(ProfilePalette.secondary)
            }
            .foregroundStyle(ProfilePalette.primary)
            .padding(24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .background(ProfilePalette.background.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showAvatarPicker) {
            ProfileAvatarPickerView(currentAvatar: selectedAvatar) { avatar in
                chooseAvatar(avatar)
            }
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showCountryPicker) {
            GoaliathSignupCountryPicker(selection: $country)
        }
        .task(id: photoItem) {
            guard let item = photoItem else { loadingPhoto = false; return }
            await loadPhoto(item)
        }
        .alert("Couldn't finish signup", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "Please try again.") }
    }

    private var pictureSection: some View {
        VStack(spacing: 14) {
            Text("Your profile picture").font(.headline)
            ProfilePictureView(name: profile.fullName,
                               imageURL: selectedAvatar == nil && selectedImage == nil && hasExistingPicture ? profile.userImageURL : nil,
                               localImage: selectedImage,
                               avatarID: selectedAvatar?.id ?? (hasExistingPicture ? profile.avatarID : nil),
                               size: 112)
                .overlay {
                    if loadingPhoto { Circle().fill(.black.opacity(0.25)).overlay { ProgressView().tint(.white) } }
                }
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                Label("Choose a photo", systemImage: "photo.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(12)
            }
            .buttonStyle(.bordered)
            .tint(ProfilePalette.accent)
            Text("Or choose an avatar").font(.subheadline).foregroundStyle(ProfilePalette.secondary)
            HStack(spacing: 8) {
                ForEach(Array(ProfileAvatar.all.prefix(5))) { avatar in
                    Button { chooseAvatar(avatar) } label: {
                        Text(avatar.emoji).font(.system(size: 25))
                            .frame(width: 44, height: 44).background(avatar.background, in: Circle())
                            .overlay { Circle().strokeBorder(selectedAvatar?.id == avatar.id ? ProfilePalette.accent : .clear, lineWidth: 2) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(avatar.name)
                    .accessibilityAddTraits(selectedAvatar?.id == avatar.id ? .isSelected : [])
                }
            }
            Button("Explore avatars") { showAvatarPicker = true }
                .font(.subheadline.weight(.semibold)).tint(ProfilePalette.accent)
            Text("Photos are stored using publicly accessible image links. Choose an avatar if you prefer not to upload a personal photo.")
                .font(.caption).foregroundStyle(ProfilePalette.secondary).multilineTextAlignment(.center)
        }
        .padding(16).frame(maxWidth: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
        .disabled(busy)
    }

    private var citySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Your city", systemImage: "building.2").font(.headline)
            Text("Find people and opportunities around you. Your city also helps us understand where Goaliath is growing.")
                .font(.subheadline).foregroundStyle(ProfilePalette.secondary)
            if useExistingCity {
                HStack {
                    Text(profile.location.isEmpty ? (profile.cityKey ?? "") : profile.location)
                    Spacer()
                    Button("Change") { replaceCity = true }
                }
            } else {
                TextField("City", text: $city)
                    .textContentType(.addressCity).textInputAutocapitalization(.words)
                    .padding(12).background(ProfilePalette.background, in: RoundedRectangle(cornerRadius: 12))
                TextField("State / region (if applicable)", text: $region)
                    .textContentType(.addressState).textInputAutocapitalization(.words)
                    .padding(12).background(ProfilePalette.background, in: RoundedRectangle(cornerRadius: 12))
                Button { showCountryPicker = true } label: {
                    HStack {
                        Text(country.isEmpty ? "Choose country" : countryName(country))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .padding(12).background(ProfilePalette.background, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            Text("Only your city is requested, not your street address or current GPS location. Your city may appear with your profile and contributions; joining does not automatically make you discoverable.")
                .font(.caption).foregroundStyle(ProfilePalette.secondary)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
        .disabled(busy)
    }

    private var continueButton: some View {
        Button {
            _Concurrency.Task { await complete() }
        } label: {
            HStack {
                if saving { ProgressView().tint(.white) }
                else { Text("Join Goaliath").fontWeight(.semibold); Image(systemName: "arrow.right") }
            }
            .frame(maxWidth: .infinity).padding(16).foregroundStyle(.white)
            .background(ProfilePalette.accent.opacity(picture != nil && chosenCity != nil ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 16))
        }
        .disabled(busy || picture == nil || chosenCity == nil)
    }

    private func chooseAvatar(_ avatar: ProfileAvatar) {
        photoItem = nil; photoData = nil; selectedImage = nil; selectedAvatar = avatar
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        loadingPhoto = true
        defer { if photoItem == item { loadingPhoto = false } }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ProfilePhotoProcessor.ProcessingError.invalidImage }
            let processed = try await _Concurrency.Task.detached(priority: .userInitiated) {
                try ProfilePhotoProcessor.process(data)
            }.value
            guard !_Concurrency.Task.isCancelled, photoItem == item else { return }
            guard let image = UIImage(data: processed) else { throw ProfilePhotoProcessor.ProcessingError.invalidImage }
            photoData = processed; selectedImage = image; selectedAvatar = nil
        } catch {
            guard !_Concurrency.Task.isCancelled, photoItem == item else { return }
            errorMessage = error.localizedDescription; photoItem = nil; loadingPhoto = false
        }
    }

    private func complete() async {
        guard !busy, let picture, let chosenCity else { return }
        saving = true
        defer { saving = false }
        do { try await onComplete(picture, chosenCity) }
        catch { errorMessage = error.localizedDescription }
    }
}

@MainActor
private struct GoaliathSignupCountryPicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var countries: [String] {
        GoaliathSignupCity.countryCodes.filter { code in
            search.isEmpty || name(code).localizedCaseInsensitiveContains(search) || code.localizedCaseInsensitiveContains(search)
        }.sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
    }
    private func name(_ code: String) -> String { Locale.current.localizedString(forRegionCode: code) ?? code }
    var body: some View {
        NavigationStack {
            List(countries, id: \.self) { code in
                Button {
                    selection = code
                    dismiss()
                } label: {
                    HStack {
                        Text(name(code))
                        Spacer()
                        if selection == code { Image(systemName: "checkmark").foregroundStyle(ProfilePalette.accent) }
                    }
                }.buttonStyle(.plain)
            }
            .navigationTitle("Choose your country")
            .searchable(text: $search, prompt: "Search countries")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
