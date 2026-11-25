//
//  ProfilePictureKind.swift
//  goaliath
//
//  Created by Daudi Sagala on 11/25/26.
//


import SwiftUI

enum ProfilePictureKind: String, Codable {
    case photo
    case avatar
    case initials
}

enum ProfilePictureSelection {
    case photo(Data)
    case avatar(ProfileAvatar)
    case initials
}

struct ProfileAvatar: Identifiable, Equatable {
    let id: String
    let name: String
    let emoji: String
    let backgroundHex: UInt32

    var background: Color {
        Color(
            red: Double((backgroundHex >> 16) & 255) / 255,
            green: Double((backgroundHex >> 8) & 255) / 255,
            blue: Double(backgroundHex & 255) / 255
        )
    }

    static let all: [ProfileAvatar] = [
        .init(id: "lion", name: "Lion",
              emoji: "🦁", backgroundHex: 0xF2DDB8),

        .init(id: "fox", name: "Fox",
              emoji: "🦊", backgroundHex: 0xF1D4C0),

        .init(id: "owl", name: "Owl",
              emoji: "🦉", backgroundHex: 0xE2D8C8),

        .init(id: "panda", name: "Panda",
              emoji: "🐼", backgroundHex: 0xD8E5DC),

        .init(id: "bear", name: "Bear",
              emoji: "🐻", backgroundHex: 0xE8D5CA),

        .init(id: "koala", name: "Koala",
              emoji: "🐨", backgroundHex: 0xDFDDEF),

        .init(id: "tiger", name: "Tiger",
              emoji: "🐯", backgroundHex: 0xF6E2BA),

        .init(id: "rabbit", name: "Rabbit",
              emoji: "🐰", backgroundHex: 0xEEDAE7),

        .init(id: "rocket", name: "Rocket",
              emoji: "🚀", backgroundHex: 0xD6DFF4),

        .init(id: "mountain", name: "Mountain",
              emoji: "🏔️", backgroundHex: 0xD8E8E5),

        .init(id: "sunflower", name: "Sunflower",
              emoji: "🌻", backgroundHex: 0xF3E9B5),

        .init(id: "star", name: "Star",
              emoji: "⭐", backgroundHex: 0xE7DDF1)
    ]

    static func find(_ id: String?) -> ProfileAvatar? {
        all.first { $0.id == id }
    }
}

enum ProfilePalette {
    static let background = Color(
        red: 237 / 255.0,
        green: 246 / 255.0,
        blue: 249 / 255.0
    )

    static let primary = Color(
        red: 38 / 255.0,
        green: 59 / 255.0,
        blue: 85 / 255.0
    )

    static let secondary = Color(
        red: 99 / 255.0,
        green: 125 / 255.0,
        blue: 145 / 255.0
    )

    static let accent = Color(
        red: 82 / 255.0,
        green: 111 / 255.0,
        blue: 165 / 255.0
    )
}