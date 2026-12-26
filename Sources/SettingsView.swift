import SwiftUI

/// Settings: theme, photo defaults, kept photos, and about the app.
struct SettingsView: View {
    @ObservedObject var library: PhotoLibrary
    let onDeleteAll: () -> Void

    @AppStorage(SettingKey.appearance) private var appearance = Appearance.light
    @AppStorage(SettingKey.defaultCountry) private var defaultCountry = PhotoSpec.default.id
    @AppStorage(SettingKey.keepPhotos) private var keepPhotos = true
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Appearance") {
                        Picker("Theme", selection: $appearance) {
                            ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    Section {
                        Picker("Default country", selection: $defaultCountry) {
                            ForEach(PhotoSpec.all) { Text($0.displayName).tag($0.id) }
                        }
                        Toggle("Keep photos in the Photo tab", isOn: $keepPhotos)
                        Button("Delete All Photos", role: .destructive) { confirmDelete = true }
                            .foregroundStyle(library.photos.isEmpty ? Theme.secondaryText : .red)
                            .disabled(library.photos.isEmpty)
                            .confirmationDialog("Delete all photos?", isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete \(count)", role: .destructive, action: onDeleteAll)
                            } message: {
                                Text("This can't be undone. Copies saved to your photo library stay there.")
                            }
                    } header: {
                        Text("Photos")
                    } footer: {
                        Text("\(count) kept on this device only. They are not included in iCloud backups and are removed if you delete the app.")
                    }

                    Section {
                        Link(destination: URL(string: "https://www.tertiaryinfotech.com/privacy")!) {
                            Label("Privacy Policy", systemImage: "hand.raised")
                        }
                        Link(destination: URL(string: "https://www.tertiaryinfotech.com/terms")!) {
                            Label("Terms of Use", systemImage: "doc.text")
                        }
                    } header: {
                        Text("Privacy")
                    } footer: {
                        Text("Your photos never leave your device. There are no accounts and no data is collected: capture, checks, background removal and editing all happen on this device.")
                    }

                    Section {
                        LabeledContent("App", value: "LahLah Passport Photo")
                        LabeledContent("Version", value: Bundle.appVersion)
                        LabeledContent("Developer", value: "Tertiary Infotech Academy Pte Ltd")
                        Link(destination: URL(string: "https://www.tertiaryinfotech.com/")!) {
                            Label("tertiaryinfotech.com", systemImage: "globe")
                        }
                    } header: {
                        Text("About")
                    } footer: {
                        Text("Turn a selfie into a passport photo, cropped to the official size for your country and checked against its rules.")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .readableWidth(760)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Settings")
        }
    }

    private var count: String {
        library.photos.count == 1 ? "1 photo" : "\(library.photos.count) photos"
    }
}
