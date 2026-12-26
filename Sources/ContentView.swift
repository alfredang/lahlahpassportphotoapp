import PhotosUI
import SwiftUI

/// Root tab bar: Create, Photo, Feedback and Settings.
struct ContentView: View {
    enum Tab: Hashable { case create, photo, feedback, settings }

    @State private var tab = Tab.create
    @StateObject private var library: PhotoLibrary
    @StateObject private var session: PhotoSession

    init() {
        let library = PhotoLibrary()
        let country = UserDefaults.standard.string(forKey: SettingKey.defaultCountry)
        let spec = PhotoSpec.all.first { $0.id == country } ?? .default
        _library = StateObject(wrappedValue: library)
        _session = StateObject(wrappedValue: PhotoSession(library: library, spec: spec))
    }

    var body: some View {
        TabView(selection: $tab) {
            CreateView(session: session)
                .tabItem { Label("Create", systemImage: "camera.viewfinder") }
                .tag(Tab.create)
            PhotosView(library: library, createSession: session, onCreate: { tab = .create })
                .tabItem { Label("Photo", systemImage: "photo.on.rectangle") }
                .tag(Tab.photo)
            FeedbackView()
                .tabItem { Label("Feedback", systemImage: "message") }
                .tag(Tab.feedback)
            SettingsView(library: library, onDeleteAll: {
                if session.savedID != nil { session.clear() }
                library.deleteAll()
            })
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(Tab.settings)
        }
        .tint(Theme.accent)
    }
}

/// The main passport-photo creation flow.
struct CreateView: View {
    @ObservedObject var session: PhotoSession
    @AppStorage(SettingKey.defaultCountry) private var defaultCountry = PhotoSpec.default.id
    @State private var showCamera = false
    @State private var pickerItem: PhotosPickerItem?
    @Environment(\.horizontalSizeClass) private var widthClass

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                if session.result != nil {
                    ResultView(session: session, ending: .startOver(session.clear))
                } else {
                    startScreen
                }
            }
            .navigationTitle(session.result == nil ? "" : "Your Passport Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(session.result == nil ? .hidden : .visible, for: .navigationBar)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CaptureView(
                onCapture: { image in
                    showCamera = false
                    session.start(image)
                },
                onPickLibrary: { showCamera = false }
            )
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    session.start(image)
                } else {
                    session.errorMessage = ProcessingError.invalidImage.localizedDescription
                }
                pickerItem = nil
            }
        }
        .onChange(of: defaultCountry) { _, id in
            // A new default applies to the next photo, not to one already on screen.
            if session.source == nil, let spec = PhotoSpec.all.first(where: { $0.id == id }) { session.choose(spec) }
        }
        #if DEBUG
        .task {
            if let image = DemoPortrait.takeOnce() { session.start(image) }
        }
        #endif
        .processingAlert(session)
    }

    private var startScreen: some View {
        ScrollView {
            VStack(spacing: 28) {
                HeroBanner()
                if widthClass == .regular {
                    HStack(alignment: .top, spacing: 28) {
                        VStack(spacing: 28) { countryPicker; backgroundToggle }
                        VStack(spacing: 28) { actionButtons; tips }
                    }
                } else {
                    countryPicker
                    backgroundToggle
                    actionButtons
                    tips
                }
            }
            .padding()
            .readableWidth(900)
        }
        .overlay {
            if session.isProcessing { ProcessingOverlay() }
        }
    }

    private var backgroundToggle: some View {
        BackgroundToggle(replaceBackground: Binding(
            get: { session.replaceBackground },
            set: { session.setReplaceBackground($0) }
        ), spec: session.spec)
    }

    private var countryPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Country")
                .font(.headline)
            Menu {
                Picker("Country", selection: Binding(get: { session.spec }, set: { session.choose($0) })) {
                    ForEach(PhotoSpec.all) { option in
                        Text("\(option.flag)  \(option.country) · \(option.detail)").tag(option)
                    }
                }
            } label: {
                HStack {
                    Text(session.spec.flag).font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.spec.country).font(.body.weight(.medium))
                        Text("Passport photo · \(session.spec.detail)")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .foregroundStyle(Theme.primaryText)
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            Button {
                showCamera = true
            } label: {
                Label("Take a Selfie", systemImage: "camera.fill")
            }
            .buttonStyle(PrimaryButtonStyle())

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Choose from Library", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 8) {
            tip("Stand in front of a plain white or light wall")
            tip("Face the camera with a neutral expression")
            tip("Use even lighting and avoid shadows")
            tip("Keep your whole head and shoulders in frame")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func tip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.accent)
            Text(text).font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
    }
}

/// Dims the screen while a photo is being made.
struct ProcessingOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Creating your passport photo…")
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(Theme.primaryText)
            .padding(28)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

extension View {
    /// Says why a photo could not be made.
    func processingAlert(_ session: PhotoSession) -> some View {
        alert("Couldn't Process Photo", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.errorMessage ?? "")
        }
    }
}

/// "Replace background with white" switch, shared by the start and result screens.
/// It defaults to the country's rule and warns when the country rejects altered photos.
struct BackgroundToggle: View {
    @Binding var replaceBackground: Bool
    let spec: PhotoSpec

    private var warns: Bool { replaceBackground && !spec.allowsBackgroundReplacement }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $replaceBackground) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Replace background with white").font(.body.weight(.medium))
                    Text(replaceBackground
                         ? "Removes the background and puts you on plain white."
                         : "No digital edits: your photo is only cropped and resized. Take it against a \(spec.backgroundRule) wall.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .tint(Theme.accent)

            if warns {
                Label("\(spec.country) does not accept digitally altered photos. An edited background may be rejected.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension Bundle {
    static var appVersion: String {
        let v = main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}

#Preview {
    ContentView()
}
