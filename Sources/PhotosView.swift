import SwiftUI

/// The Photo tab: every photo made in the app, newest first.
struct PhotosView: View {
    @ObservedObject var library: PhotoLibrary
    /// The Create tab's photo. Opening the same photo here shares it, so both tabs stay in step.
    @ObservedObject var createSession: PhotoSession
    let onCreate: () -> Void

    @State private var open: SavedPhoto?
    @State private var deleting: SavedPhoto?

    @Environment(\.horizontalSizeClass) private var widthClass

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: widthClass == .regular ? 160 : 104), spacing: 12, alignment: .top)]
    }

    var body: some View {
        NavigationStack {
            Group {
                if library.photos.isEmpty { empty } else { grid }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Your Photos")
            .navigationDestination(item: $open) { photo in
                PhotoDetailView(
                    session: photo.id == createSession.savedID ? createSession : PhotoSession(library: library, photo: photo),
                    onDelete: { delete(photo) })
            }
        }
        .alert("Delete this photo?", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { photo in
            Button("Delete Photo", role: .destructive) { delete(photo) }
        } message: { _ in
            Text("Copies saved to your photo library stay there.")
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No photos yet", systemImage: "photo.on.rectangle")
        } description: {
            Text("Passport photos you create are kept here, on this device only.")
        } actions: {
            Button("Create a Photo", action: onCreate)
                .font(.headline)
                .foregroundStyle(Theme.accent)
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(library.photos) { photo in
                    Button { open = photo } label: { cell(photo) }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(photo.spec.country) photo, \(photo.created.formatted(date: .abbreviated, time: .shortened))")
                        .accessibilityAddTraits(.isButton)
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = photo }
                        }
                }
            }
            .padding()
        }
    }

    private func cell(_ photo: SavedPhoto) -> some View {
        VStack(spacing: 6) {
            Theme.surface
                .aspectRatio(35 / 45, contentMode: .fit)
                .overlay {
                    if let image = library.image(photo) {
                        Image(uiImage: image).resizable().scaledToFit()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
            Text("\(photo.spec.flag) \(photo.spec.country)")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
            Text(photo.created.formatted(date: .abbreviated, time: .omitted))
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func delete(_ photo: SavedPhoto) {
        open = nil
        if createSession.savedID == photo.id { createSession.clear() }
        library.delete(photo.id)
    }
}

/// One kept photo: the same screen as a new result, with Delete in place of Start Over.
private struct PhotoDetailView: View {
    @StateObject private var session: PhotoSession
    let onDelete: () -> Void

    init(session: @autoclosure @escaping () -> PhotoSession, onDelete: @escaping () -> Void) {
        _session = StateObject(wrappedValue: session())
        self.onDelete = onDelete
    }

    var body: some View {
        ResultView(session: session, ending: .delete(onDelete))
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Passport Photo")
            .navigationBarTitleDisplayMode(.inline)
    }
}
