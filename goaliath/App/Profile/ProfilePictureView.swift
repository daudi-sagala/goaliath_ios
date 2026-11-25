//
//  ProfilePictureView.swift
//  goaliath
//
//  Created by Daudi Sagala on 11/25/26.
//


import SwiftUI
import UIKit

struct UserProfilePicture: Codable {

    var userImageURL: String?
    var avatarID: String?

    var profilePictureKind: ProfilePictureKind

    var profilePictureOnboardingCompleted: Bool

    var profilePictureUpdatedAt: String?
}

struct ProfilePictureView: View {

    let name: String

    var imageURL: String? = nil
    var localImage: UIImage? = nil
    var avatarID: String? = nil
    var size: CGFloat = 48

    var body: some View {
        ZStack {

            if let localImage {

                Image(uiImage: localImage)
                    .resizable()
                    .scaledToFill()

            } else if let imageURL,
                      let url = URL(string: imageURL),
                      url.scheme == "https" {

                AsyncImage(url: url) { phase in
                    switch phase {

                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()

                    case .empty:
                        fallbackView
                            .overlay {
                                ProgressView()
                                    .tint(ProfilePalette.primary)
                            }

                    case .failure:
                        fallbackView

                    @unknown default:
                        fallbackView
                    }
                }

            } else {
                fallbackView
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityLabel("\(name)'s profile picture")
    }

    @ViewBuilder
    private var fallbackView: some View {

        if let avatar = ProfileAvatar.find(avatarID) {

            ZStack {
                Circle()
                    .fill(avatar.background)

                Text(avatar.emoji)
                    .font(.system(size: size * 0.52))
            }

        } else {

            ZStack {
                Circle()
                    .fill(initialsBackground)

                Text(initials)
                    .font(.system(
                        size: size * 0.34,
                        weight: .semibold,
                        design: .rounded
                    ))
                    .foregroundStyle(ProfilePalette.primary)
            }
        }
    }

    private var initials: String {
        let value = name
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(2)
            .compactMap { $0.first }
            .map { String($0).uppercased() }
            .joined()

        return value.isEmpty ? "?" : value
    }

    private var initialsBackground: Color {

        let colors: [Color] = [
            Color.blue.opacity(0.18),
            Color.orange.opacity(0.18),
            Color.green.opacity(0.18),
            Color.purple.opacity(0.18),
            Color.pink.opacity(0.18),
            Color.teal.opacity(0.18)
        ]

        let hash = name.utf8.reduce(UInt32(2166136261)) {
            ($0 ^ UInt32($1)) &* 16777619
        }

        return colors[Int(hash % UInt32(colors.count))]
    }
}
