import UIKit

/// One photo being made or edited: its source, settings and finished result.
/// Results are kept in the library as they are made, unless that is turned off in Settings.
@MainActor
final class PhotoSession: ObservableObject {
    @Published private(set) var result: ProcessedPhoto?
    @Published private(set) var isProcessing = false
    @Published private(set) var spec: PhotoSpec
    @Published private(set) var replaceBackground: Bool
    @Published private(set) var edits = PhotoEdits()
    @Published var errorMessage: String?

    /// The photo's id in the library, once kept.
    private(set) var savedID: UUID?
    private(set) var source: UIImage?
    private(set) var prepared: PreparedPhoto?

    private let library: PhotoLibrary
    private let processor = PassportPhotoProcessor()
    private var task: Task<Void, Never>?

    private struct Choices {
        var spec: PhotoSpec
        var replaceBackground: Bool
        var edits: PhotoEdits
    }

    /// A new photo.
    init(library: PhotoLibrary, spec: PhotoSpec = .default) {
        self.library = library
        self.spec = spec
        replaceBackground = spec.allowsBackgroundReplacement
    }

    /// A photo from the library, ready to edit again.
    init(library: PhotoLibrary, photo: SavedPhoto) {
        self.library = library
        spec = photo.spec
        replaceBackground = photo.replaceBackground
        edits = photo.edits
        savedID = photo.id
        source = library.source(photo.id)
        result = library.image(photo).map { ProcessedPhoto(image: $0, checks: []) }
        run(Choices(spec: spec, replaceBackground: replaceBackground, edits: edits), save: false)
    }

    /// Makes a passport photo from a new picture.
    func start(_ image: UIImage) {
        let choices = Choices(spec: spec, replaceBackground: replaceBackground, edits: PhotoEdits())
        clear()
        source = image.limited(to: 3000)
        run(choices, save: true)
    }

    /// Back to the start screen. The kept photo stays in the library.
    func clear() {
        task?.cancel()
        task = nil
        isProcessing = false
        result = nil
        source = nil
        prepared = nil
        savedID = nil
        edits = PhotoEdits()
    }

    /// A new country has its own size and background rule, so the crop starts again.
    func choose(_ spec: PhotoSpec) {
        var edits = edits
        edits.resetCrop()
        run(Choices(spec: spec, replaceBackground: spec.allowsBackgroundReplacement, edits: edits), save: true)
    }

    func setReplaceBackground(_ replace: Bool) {
        run(Choices(spec: spec, replaceBackground: replace, edits: edits), save: true)
    }

    func apply(_ edits: PhotoEdits, replaceBackground: Bool) {
        guard edits != self.edits || replaceBackground != self.replaceBackground else { return }
        run(Choices(spec: spec, replaceBackground: replaceBackground, edits: edits), save: true)
    }

    private func set(_ choices: Choices) {
        spec = choices.spec
        replaceBackground = choices.replaceBackground
        edits = choices.edits
    }

    private func run(_ choices: Choices, save: Bool) {
        let previous = Choices(spec: spec, replaceBackground: replaceBackground, edits: edits)
        set(choices)
        guard let source else { return }
        task?.cancel()
        isProcessing = true
        errorMessage = nil
        task = Task {
            do {
                let ready: PreparedPhoto
                if let prepared, prepared.replacedBackground == choices.replaceBackground {
                    ready = prepared
                } else {
                    ready = try await processor.prepare(source, replaceBackground: choices.replaceBackground)
                }
                let finished = await processor.finish(ready, spec: choices.spec, edits: choices.edits)
                guard !Task.isCancelled else { return }
                prepared = ready
                result = finished
                if save { keep(finished.image, source: source, choices) }
            } catch {
                guard !Task.isCancelled else { return }
                // Keep showing the photo that worked, with the settings that made it.
                if result != nil { set(previous) }
                errorMessage = error.localizedDescription
            }
            isProcessing = false
        }
    }

    private func keep(_ image: UIImage, source: UIImage, _ choices: Choices) {
        if let savedID {
            library.update(savedID, result: image, spec: choices.spec,
                           replaceBackground: choices.replaceBackground, edits: choices.edits)
        } else if UserDefaults.standard.object(forKey: SettingKey.keepPhotos) as? Bool ?? true {
            savedID = library.add(source: source, result: image, spec: choices.spec,
                                  replaceBackground: choices.replaceBackground, edits: choices.edits)
        }
    }
}
