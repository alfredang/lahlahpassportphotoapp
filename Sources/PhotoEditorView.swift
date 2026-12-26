import SwiftUI

/// Crop, filters and background for one photo. Nothing changes until Done.
struct PhotoEditorView: View {
    @ObservedObject var session: PhotoSession
    @Environment(\.dismiss) private var dismiss

    enum Tool: String, CaseIterable, Identifiable {
        case crop = "Crop"
        case filters = "Filters"
        case background = "Background"
        var id: Self { self }
    }

    @State private var tool = Tool.crop
    @State private var edits: PhotoEdits
    @State private var replaceBackground: Bool
    @State private var prepared: PreparedPhoto?
    @State private var isPreparing = false
    @State private var errorMessage: String?
    /// Gesture values at the last update, to turn totals into steps.
    @State private var lastDrag = CGSize.zero
    @State private var lastPinch = 1.0

    init(session: PhotoSession) {
        self.session = session
        _edits = State(initialValue: session.edits)
        _replaceBackground = State(initialValue: session.replaceBackground)
        _prepared = State(initialValue: session.prepared)
    }

    private var spec: PhotoSpec { session.spec }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                preview
                Picker("Tool", selection: $tool) {
                    ForEach(Tool.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .readableWidth()
                ScrollView {
                    switch tool {
                    case .crop: cropTools
                    case .filters: filterTools
                    case .background:
                        BackgroundToggle(replaceBackground: Binding(
                            get: { replaceBackground },
                            set: { changeBackground($0) }
                        ), spec: spec)
                    }
                }
                .frame(height: 190)
                .readableWidth()
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding()
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Edit Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        session.apply(edits, replaceBackground: replaceBackground)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(isPreparing || prepared == nil)
                }
            }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled()
        .alert("Couldn't Process Photo", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Preview

    private var preview: some View {
        GeometryReader { geo in
            let size = fitted(in: geo.size)
            ZStack {
                if let prepared {
                    Image(uiImage: PassportPhotoProcessor.render(prepared, spec: spec, edits: edits))
                        .resizable()
                        .accessibilityLabel("Photo preview")
                } else {
                    Theme.surface
                }
                if tool == .crop { HeadGuide(spec: spec).allowsHitTesting(false).accessibilityHidden(true) }
                if isPreparing { ProgressView().controlSize(.large) }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(tool == .crop ? drag(in: size).simultaneously(with: pinch) : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: 200)
    }

    private func fitted(in space: CGSize) -> CGSize {
        let height = min(space.height, space.width / spec.aspectRatio)
        return CGSize(width: height * spec.aspectRatio, height: height)
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                edits.move(x: (value.translation.width - lastDrag.width) / size.width,
                           y: (value.translation.height - lastDrag.height) / size.height)
                lastDrag = value.translation
            }
            .onEnded { _ in lastDrag = .zero }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let range = PhotoEdits.zoomRange
                edits.zoom = min(max(edits.zoom * value.magnification / lastPinch, range.lowerBound), range.upperBound)
                lastPinch = value.magnification
            }
            .onEnded { _ in lastPinch = 1 }
    }

    // MARK: Tools

    private var cropTools: some View {
        VStack(spacing: 12) {
            slider("Zoom", value: $edits.zoom, in: PhotoEdits.zoomRange, text: "\(Int((edits.zoom * 100).rounded()))%")
            slider("Straighten", value: $edits.straighten, in: PhotoEdits.straightenRange,
                   text: "\(Int(edits.straighten.rounded()))°")
            HStack {
                Text("Drag to move, pinch to zoom. Fit your head in the oval.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button("Reset crop") { withAnimation { edits.resetCrop() } }
                    .font(.subheadline.weight(.medium))
                    .disabled(!edits.changesCrop)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, text: String) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.subheadline.weight(.medium)).frame(width: 82, alignment: .leading)
            Slider(value: value, in: range) { Text(title) }
            Text(text).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                .frame(width: 48, alignment: .trailing)
        }
    }

    private var filterTools: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(PhotoFilter.allCases) { filter in
                        Button { edits.filter = filter } label: { filterCell(filter) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(filter.title)
                            .accessibilityAddTraits(edits.filter == filter ? .isSelected : [])
                    }
                }
                .padding(2)
            }
            if edits.filter != .original {
                Label(spec.allowsBackgroundReplacement
                      ? "Passport offices expect natural colours. Original is the safe choice."
                      : "\(spec.country) does not accept digitally altered photos. A filter may get this one rejected.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func filterCell(_ filter: PhotoFilter) -> some View {
        VStack(spacing: 6) {
            Group {
                if let prepared {
                    FilterThumbnail(prepared: prepared, spec: spec, edits: edits, filter: filter)
                } else {
                    Theme.surface
                }
            }
            .frame(width: 68, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(edits.filter == filter ? Theme.ember : Theme.hairline, lineWidth: edits.filter == filter ? 3 : 1))
            Text(filter.title)
                .font(.caption.weight(edits.filter == filter ? .semibold : .regular))
                .foregroundStyle(edits.filter == filter ? Theme.accent : Theme.secondaryText)
        }
    }

    private func changeBackground(_ replace: Bool) {
        guard let source = session.source, !isPreparing else { return }
        replaceBackground = replace
        isPreparing = true
        Task {
            do {
                prepared = try await PassportPhotoProcessor().prepare(source, replaceBackground: replace)
            } catch {
                replaceBackground = !replace
                errorMessage = error.localizedDescription
            }
            isPreparing = false
        }
    }
}

/// The photo with one filter, drawn once per crop.
private struct FilterThumbnail: View {
    let prepared: PreparedPhoto
    let spec: PhotoSpec
    let edits: PhotoEdits
    let filter: PhotoFilter
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.white
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: prepared.replacedBackground) {
            var edits = edits
            edits.filter = filter
            image = PassportPhotoProcessor.render(prepared, spec: spec, edits: edits)
                .preparingThumbnail(of: CGSize(width: 204, height: 204 / spec.aspectRatio))
        }
    }
}

/// Where the country's rules put the head: an oval centred on the eye line.
private struct HeadGuide: View {
    let spec: PhotoSpec

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height * spec.headHeightFraction
            Ellipse()
                .stroke(Theme.ember, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                .frame(width: height * 0.72, height: height)
                .position(x: geo.size.width / 2, y: geo.size.height * (1 - spec.eyeLineFromBottom))
        }
    }
}
