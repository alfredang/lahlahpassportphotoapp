import SwiftUI

@main
struct PassportPhotoApp: App {
    @AppStorage(SettingKey.appearance) private var appearance = Appearance.light

    var body: some Scene {
        WindowGroup {
            ContentView()
                .background(WindowAppearance(appearance: appearance))
        }
    }
}
