import SwiftUI
import PhotosUI
import ImageIO

struct OFFLabelContributionView: View {
    let code: String
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: PhotosPickerItem?
    @State private var jpeg: Data?
    @State private var showCamera = false
    @State private var username = ""
    @State private var password = ""
    @State private var uploading = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                if let jpeg, let image = UIImage(data: jpeg) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        .accessibilityLabel("Photo to share")
                }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take label photo") { showCamera = true }
                }
                PhotosPicker("Choose label photo", selection: $selected, matching: .images)
            } footer: {
                Text("Use a clear photo of the nutrition label on package \(code).")
            }
            Section("Open Food Facts account") {
                TextField("Username", text: $username).textContentType(.username)
                    .ofjEditableField()
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $password).textContentType(.password)
                    .ofjEditableField()
            }
            Section {
                Button(uploading ? "Sharing…" : "Share label photo") { Task { await share() } }
                    .disabled(jpeg == nil || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                if let error { Text(error).foregroundStyle(.secondary) }
            } footer: {
                Text(OFJBuildEnvironment.current == .release
                     ? "Shares this photo publicly on Open Food Facts."
                     : "Sends this photo to the Open Food Facts test server. Use a test-server account.")
            }
        }
        .disabled(uploading)
        .navigationTitle("Share label photo")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(uploading)
        .interactiveDismissDisabled(uploading)
        .task(id: selected) {
            guard let selected else { return }
            jpeg = nil
            error = nil
            let data = try? await selected.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            setPhoto(data)
        }
        .fullScreenCover(isPresented: $showCamera) {
            AssistantCameraPicker(onCapture: { image in
                showCamera = false
                selected = nil
                setPhoto(image.jpegData(compressionQuality: 0.95))
            }, onCancel: { showCamera = false })
        }
    }

    private func setPhoto(_ data: Data?) {
        // Encode pixels from an oriented thumbnail so the shared file carries no original EXIF/GPS.
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2000]
        jpeg = data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
            .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
            .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.85) }
        error = jpeg == nil ? "Couldn’t read that photo. Choose another." : nil
    }

    private func share() async {
        guard !uploading, let jpeg else { return }
        uploading = true
        defer { uploading = false }
        do {
            try await OFFLabelUpload.send(code: code, jpeg: jpeg, username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            password = ""
            onSuccess()
            dismiss()
        } catch {
            self.error = (error as? OFFLabelUpload.Failure)?.errorDescription ?? OFFLabelUpload.Failure.unconfirmed.errorDescription
        }
    }
}
