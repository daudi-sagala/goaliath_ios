//
//  ProfilePhotoProcessor.swift
//  goaliath
//
//  Created by Daudi Sagala on 11/25/26.
//


import Foundation
import UIKit
import ImageIO

enum ProfilePhotoProcessor {

    enum ProcessingError: LocalizedError {
        case invalidImage
        case encodingFailed

        var errorDescription: String? {
            switch self {
            case .invalidImage:
                return "This photo could not be opened."
            case .encodingFailed:
                return "This photo could not be prepared."
            }
        }
    }

    static func process(_ data: Data) throws -> Data {

        let sourceOptions = [
            kCGImageSourceShouldCache: false
        ] as CFDictionary

        guard let source = CGImageSourceCreateWithData(
            data as CFData,
            sourceOptions
        ) else {
            throw ProcessingError.invalidImage
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ]

        guard let thumbnail =
                CGImageSourceCreateThumbnailAtIndex(
                    source,
                    0,
                    thumbnailOptions as CFDictionary
                ) else {
            throw ProcessingError.invalidImage
        }

        let image = UIImage(cgImage: thumbnail)

        guard let jpegData = image.jpegData(
            compressionQuality: 0.82
        ) else {
            throw ProcessingError.encodingFailed
        }

        return jpegData
    }
}