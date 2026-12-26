import UIKit

/// One photo kept in the app: what it was made from and how, so it can be edited again.
struct SavedPhoto: Codable, Identifiable, Hashable {
    let id: UUID
    let created: Date
    var updated: Date
    var countryID: String
    var replaceBackground: Bool
    var edits: PhotoEdits

    var spec: PhotoSpec { PhotoSpec.all.first { $0.id == countryID } ?? .default }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.updated == b.updated }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The photos made in the app, newest first. Each has its own folder on this device:
/// the photo it was made from, the finished photo, and its settings.
@MainActor
final class PhotoLibrary: ObservableObject {
    @Published private(set) var photos: [SavedPhoto] = []

    private let root: URL
    private let thumbnails = NSCache<NSString, UIImage>()

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Photos", directoryHint: .isDirectory)) {
        var folder = root
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The app promises that photos never leave the device, so keep them out of iCloud backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        self.root = folder

        let folders = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        photos = folders.compactMap { url in
            guard let data = try? Data(contentsOf: url.appending(path: "info.json")) else { return nil }
            return try? JSONDecoder().decode(SavedPhoto.self, from: data)
        }
        .sorted { $0.created > $1.created }
    }

    func contains(_ id: UUID) -> Bool { photos.contains { $0.id == id } }

    /// Adds a new photo. Returns nil when it could not be written (for example, the device is full).
    func add(source: UIImage, result: UIImage, spec: PhotoSpec, replaceBackground: Bool, edits: PhotoEdits) -> UUID? {
        let now = Date()
        let photo = SavedPhoto(id: UUID(), created: now, updated: now, countryID: spec.id,
                               replaceBackground: replaceBackground, edits: edits)
        let folder = folder(photo.id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let data = source.jpegData(compressionQuality: 0.92) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: folder.appending(path: "source.jpg"), options: .atomic)
            try write(photo, result: result)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        photos.insert(photo, at: 0)
        return photo.id
    }

    /// Replaces the finished photo after an edit. Returns false when it could not be written.
    @discardableResult
    func update(_ id: UUID, result: UIImage, spec: PhotoSpec, replaceBackground: Bool, edits: PhotoEdits) -> Bool {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { return false }
        var photo = photos[index]
        photo.updated = Date()
        photo.countryID = spec.id
        photo.replaceBackground = replaceBackground
        photo.edits = edits
        guard (try? write(photo, result: result)) != nil else { return false }
        photos[index] = photo
        return true
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
        photos.removeAll { $0.id == id }
    }

    func deleteAll() {
        photos.map(\.id).forEach(delete)
    }

    func source(_ id: UUID) -> UIImage? {
        UIImage(contentsOfFile: folder(id).appending(path: "source.jpg").path)
    }

    /// The finished photo, cached until the photo is edited.
    func image(_ photo: SavedPhoto) -> UIImage? {
        let key = "\(photo.id)-\(photo.updated.timeIntervalSince1970)" as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        guard let image = UIImage(contentsOfFile: folder(photo.id).appending(path: "photo.jpg").path) else { return nil }
        thumbnails.setObject(image, forKey: key)
        return image
    }

    private func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func write(_ photo: SavedPhoto, result: UIImage) throws {
        guard let data = PhotoExport.jpegData(result) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: folder(photo.id).appending(path: "photo.jpg"), options: .atomic)
        try JSONEncoder().encode(photo).write(to: folder(photo.id).appending(path: "info.json"), options: .atomic)
    }
}
