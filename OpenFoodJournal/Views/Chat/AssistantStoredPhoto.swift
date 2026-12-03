import SwiftUI

/// A temporary photo already has its original bytes in the current session.
enum AssistantPhotoSource {
    case stored(ChatAttachment)
    case temporary(ChatDraftAttachment)

    var id: UUID {
        switch self {
        case .stored(let attachment): attachment.id
        case .temporary(let attachment): attachment.id
        }
    }

    var isOffloaded: Bool {
        if case .stored(let attachment) = self { return attachment.photoOffloaded }
        return false
    }

    @MainActor func thumbnail(using service: ChatService) async -> Data? {
        switch self {
        case .temporary(let attachment): return attachment.data
        case .stored(let attachment):
            if let store = service.photoStore { return await store.thumbnail(attachment) }
            return attachment.data
        }
    }

    @MainActor func original(using service: ChatService) async throws -> Data {
        switch self {
        case .temporary(let attachment): return attachment.data
        case .stored(let attachment): return try await service.photoBytes(attachment)
        }
    }
}

/// Load a preview for scrolling. Opening the image explicitly requests the original.
struct AssistantStoredPhoto: View {
    let attachment: ChatAttachment
    var fill = false
    var opensOriginal = true
    @Environment(ChatService.self) private var service
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .task(id: attachment.photoOffloaded) {
            guard image == nil else { return }
            if let store = service.photoStore {
                if let data = await store.thumbnail(attachment) { image = UIImage(data: data) }
            } else { image = UIImage(data: attachment.data) }
        }
        .modifier(AssistantPhotoViewer(source: .stored(attachment), enabled: opensOriginal))
    }
}

struct AssistantPhotoViewer: ViewModifier {
    let source: AssistantPhotoSource
    var enabled = true
    @Environment(ChatService.self) private var service
    @State private var opened = false
    @State private var original: UIImage?
    @State private var errorText: String?

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content
                .onTapGesture { opened = true }
                .accessibilityAction { opened = true }
                .sheet(isPresented: $opened, onDismiss: { original = nil; errorText = nil }) {
                    NavigationStack {
                        Group {
                            if let original {
                                Image(uiImage: original).resizable().scaledToFit()
                            } else if let errorText {
                                ContentUnavailableView("Photo unavailable", systemImage: "icloud.slash", description: Text(errorText))
                            } else { ProgressView("Loading photo") }
                        }
                        .task {
                            do {
                                let bytes = try await source.original(using: service)
                                try Task.checkCancellation()
                                guard let image = UIImage(data: bytes) else { throw AssistantPhotoError.invalid }
                                original = image
                            } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
                        }
                        .toolbar { Button("Done") { opened = false } }
                    }
                }
        } else { content }
    }
}
