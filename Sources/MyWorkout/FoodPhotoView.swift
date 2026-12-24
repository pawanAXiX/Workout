#if os(iOS)
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import ImageIO
import UIKit
import WorkoutCore

/// Shared photo analysis entry point for Nutrition and Coach. Images are transient.
struct FoodPhotoView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    var date: Date = .now
    var initialPhoto: Data? = nil
    let receive: (NutritionEntry) -> Void
    @State private var selection: PhotosPickerItem?
    @State private var camera = false
    @State private var files = false
    @State private var preparing = false
    @State private var cameraDenied = false
    @State private var jpeg: Data?
    @State private var portion = ""
    @State private var failure: String?
    @State private var loading = false
    @State private var analysis: Task<Void, Never>?
    @State private var loadTask: Task<Void, Never>?

    var body: some View {
            Form {
                Section {
                    Button("Take Photo", systemImage: "camera") { openCamera() }
                        .disabled(loading || preparing)
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle")
                    }.disabled(loading || preparing)
                    Button("Choose from Files", systemImage: "folder") { files = true }
                        .disabled(loading || preparing)
                    if cameraDenied {
                        Text("Camera access is off. Enable it in Settings, or choose a photo from Photos or Files.")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    if let jpeg, let image = UIImage(data: jpeg) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                            .accessibilityLabel("Selected food photo")
                    }
                    WorkoutTextField(title: "Photo Details (Optional)", text: $portion, prompt: "Portion, ingredients or preparation", multiline: true)
                        .disabled(loading)
                } footer: {
                    Text("Photo estimates can miss portion sizes, oils and ingredients. Describe them for a better estimate. You can edit the result before saving.")
                }
                if let provider = store.log.activeProvider {
                    Section {
                        Text("Sends this photo and your description to \(provider.name) using \(provider.model). The photo is not kept in your app or backups.")
                        Button("Analyze Photo") { analyze(provider) }.disabled(jpeg == nil || loading || preparing)
                    }
                } else {
                    Text("Add an AI provider and a model that supports images in Profile → AI Coach settings.")
                }
                if preparing { ProgressView("Preparing Photo…") }
                if loading { ProgressView("Analyzing Food…") }
                if let failure { WorkoutIssue(message: failure) }
            }
            .workoutFormSurface()
            .navigationTitle("Food Photo")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .fullScreenCover(isPresented: $camera) {
                FoodCamera { image in
                    camera = false
                    guard let image else { return }
                    loadPhoto {
                        try await Task.detached(priority: .userInitiated) {
                            guard let bytes = image.jpegData(compressionQuality: 0.9) else { throw NetworkFailure.unreadable }
                            return bytes
                        }.value
                    }
                }.ignoresSafeArea()
            }
            .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url):
                    loadPhoto {
                        try await Task.detached(priority: .userInitiated) {
                            let access = url.startAccessingSecurityScopedResource()
                            defer { if access { url.stopAccessingSecurityScopedResource() } }
                            var bytes: Data?
                            var failure: (any Error)?
                            var coordinationError: NSError?
                            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
                                do {
                                    if let size = try readable.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 30_000_000 {
                                        throw FileFormatError.message("Choose a photo smaller than 30 MB.")
                                    }
                                    bytes = try Data(contentsOf: readable)
                                } catch { failure = error }
                            }
                            if let failure { throw failure }
                            if let coordinationError { throw coordinationError }
                            guard let bytes else { throw NetworkFailure.unreadable }
                            return bytes
                        }.value
                    }
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .onChange(of: selection) { _, item in
                guard let item else { return }
                loadPhoto {
                    guard let bytes = try await item.loadTransferable(type: Data.self) else { throw NetworkFailure.unreadable }
                    return bytes
                }
            }
            .onAppear { if jpeg == nil { jpeg = initialPhoto } }
            .onDisappear { analysis?.cancel(); loadTask?.cancel() }
    }

    private func loadPhoto(_ read: @escaping @MainActor () async throws -> Data) {
        loadTask?.cancel()
        preparing = true; jpeg = nil; failure = nil
        loadTask = Task {
            defer { if !Task.isCancelled { preparing = false } }
            do {
                let bytes = try await read()
                try Task.checkCancellation()
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try Task.checkCancellation()
                    return try FoodPhotoImage.prepare(bytes)
                }.value
                try Task.checkCancellation()
                jpeg = prepared
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            failure = "This device has no available camera. Choose a photo from Photos or Files."; return
        }
        failure = nil; cameraDenied = false
        loadTask = Task {
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            let allowed: Bool
            if status == .authorized { allowed = true }
            else if status == .notDetermined { allowed = await AVCaptureDevice.requestAccess(for: .video) }
            else { allowed = false }
            guard !Task.isCancelled else { return }
            if allowed { camera = true } else { cameraDenied = true }
        }
    }

    private func analyze(_ provider: AIProvider) {
        guard let jpeg else { return }
        guard (store.log.coachPrivacy ?? CoachPrivacy()).nutrition else {
            failure = "Enable Nutrition sharing in Coach settings to analyze a food photo."; return
        }
        guard let client = store.coachClient(provider) else {
            failure = store.error; store.error = nil; return
        }
        let catalog = store.log.nutrients
        loading = true; failure = nil
        analysis = Task {
            defer { loading = false }
            do {
                let text = try await client.send(system: FoodPhotoEstimate.prompt(catalog: catalog),
                    messages: [.init(role: .user, text: "Estimate this food serving. Portion details: " + String(portion.prefix(2000)), jpeg: jpeg)])
                let estimate = try FoodPhotoEstimate.parse(text, catalog: catalog)
                try Task.checkCancellation()
                guard (store.log.coachPrivacy ?? CoachPrivacy()).nutrition,
                      store.log.activeProvider?.id == provider.id, store.log.nutrients == catalog else {
                    throw FileFormatError.message("Nutrition sharing, provider or nutrients changed. Analyze the photo again.")
                }
                receive(estimate.entry(on: date)); dismiss()
            } catch { if !Task.isCancelled { failure = error.localizedDescription + " Use a model that supports images, or enter nutrition manually." } }
        }
    }
}

/// All input sources use the same thumbnail orientation, size and metadata handling.
enum FoodPhotoImage {
    static func prepare(_ bytes: Data) throws -> Data {
        guard !bytes.isEmpty, bytes.count <= 30_000_000,
              let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
              ] as CFDictionary),
              let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.8), jpeg.count <= 5_000_000 else {
            throw FileFormatError.message("Choose a readable image smaller than 30 MB. Try a JPEG, PNG or HEIC photo.")
        }
        return jpeg
    }
}

private struct FoodCamera: UIViewControllerRepresentable {
    let receive: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(receive: receive) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    @MainActor final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let receive: (UIImage?) -> Void
        init(receive: @escaping (UIImage?) -> Void) { self.receive = receive }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { receive(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            receive(info[.originalImage] as? UIImage)
        }
    }
}

struct NutrientCatalogView: View {
    let store: WorkoutStore
    @State private var name = ""
    @State private var key = ""
    @State private var unit = "mg"
    @State private var failure: String?
    var body: some View {
        Form {
            Section("Tracked Nutrients") {
                ForEach(store.log.nutrients) { nutrient in
                    if NutrientDefinition.builtins.contains(where: { $0.id == nutrient.id }) {
                        LabeledContent(nutrient.name, value: nutrient.unit)
                    } else {
                        NavigationLink { NutrientEditor(store: store, nutrient: nutrient) } label: { LabeledContent(nutrient.name, value: nutrient.unit) }
                    }
                }
            }
            Section("Add Nutrient") {
                WorkoutTextField(title: "Nutrient Name", text: $name, prompt: "e.g. Calcium")
                WorkoutTextField(title: "Unique Key", text: $key, prompt: "e.g. calcium", literal: true)
                Picker("Unit", selection: $unit) { ForEach(["g", "mg", "mcg"], id: \.self) { Text($0) } }
                Text("New entries and photo analyses will include this nutrient. Older entries keep unknown values.")
                Button("Add Nutrient") {
                    do {
                        var log = store.log
                        try log.addNutrient(.init(id: key, name: name, unit: unit))
                        if store.update({ $0.nutrientDefinitions = log.nutrientDefinitions }) { name = ""; key = ""; failure = nil }
                        else { failure = store.error }
                    } catch { failure = error.localizedDescription }
                }
                if let failure { WorkoutIssue(message: failure) }
            }
        }
        .workoutFormSurface()
        .navigationTitle("Nutrients")
    }
}
#endif
