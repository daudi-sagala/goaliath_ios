import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated enum GoaliathComposerCameraMode: String, Identifiable, Sendable {
    case photo, video
    var id: String { rawValue }
    var mediaType: String { self == .photo ? UTType.image.identifier : UTType.movie.identifier }
}

/// These values are consumed synchronously on the main actor before UIKit
/// dismisses its camera or releases a temporary captured movie.
enum GoaliathComposerCapture {
    case photo(UIImage)
    case video(URL)
}

@MainActor
struct GoaliathComposerCamera: UIViewControllerRepresentable {
    let mode: GoaliathComposerCameraMode
    let onCapture: (Result<GoaliathComposerCapture, Error>) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIViewController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        // Availability and permissions are checked by the presenting form.
        // Keep a defensive fallback if camera availability changes before presentation.
        guard UIImagePickerController.isSourceTypeAvailable(.camera),
              UIImagePickerController.availableMediaTypes(for: .camera)?.contains(mode.mediaType) == true else {
            // Do not present a library picker in place of a requested camera.
            _Concurrency.Task { @MainActor in
                onCapture(.failure(GoaliathComposerMediaError.cameraUnavailable))
            }
            return UIViewController()
        }
        picker.sourceType = .camera
        picker.mediaTypes = [mode.mediaType]
        if mode == .video {
            picker.videoQuality = .typeMedium
            picker.videoMaximumDuration = 15
            picker.cameraCaptureMode = .video
        } else {
            picker.cameraCaptureMode = .photo
        }
        return picker
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.parent = self
    }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: GoaliathComposerCamera
        init(parent: GoaliathComposerCamera) { self.parent = parent }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            switch parent.mode {
            case .photo:
                guard let image = info[.originalImage] as? UIImage else {
                    parent.onCapture(.failure(GoaliathComposerMediaError.unreadable)); return
                }
                parent.onCapture(.success(.photo(image)))
            case .video:
                guard let url = info[.mediaURL] as? URL else {
                    parent.onCapture(.failure(GoaliathComposerMediaError.unreadable)); return
                }
                parent.onCapture(.success(.video(url)))
            }
        }
    }
}
