import SwiftUI

/// LahLah Ember: warm paper, dark ink, white cards and one ember accent, with a warm dark version.
enum Theme {
    /// Page background.
    static let background = dynamic(0xF3F1EB, 0x1C1B19)
    /// Cards, rows and fields.
    static let surface = dynamic(0xFFFFFF, 0x2D2B28)
    static let primaryText = dynamic(0x1C1B19, 0xF3F1EB)
    static let secondaryText = dynamic(0x6B6961, 0xB3AFA5)
    static let hairline = dynamic(0xE4E0D6, 0x45423D)
    /// The brand ember (#E8743B), for fills. The same in light and dark.
    static let ember = dynamic(0xE8743B, 0xE8743B)
    /// Text and icons on an ember fill.
    static let onEmber = dynamic(0x1C1B19, 0x1C1B19)
    /// Ember for text, icons and controls: a deeper shade that stays readable at small sizes.
    static let accent = dynamic(0xB24A18, 0xF2935F)

    static let cornerRadius: CGFloat = 16
    static let buttonRadius: CGFloat = 14

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255,
                           green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// A large, prominent button used for primary actions.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.ember)
            .foregroundStyle(Theme.onEmber)
            .clipShape(RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.surface)
            .foregroundStyle(Theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// Keeps content a comfortable width and centred on iPad. No effect on iPhone.
    func readableWidth(_ width: CGFloat = 640) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}

// MARK: - Appearance

/// The theme chosen in Settings. Light (LahLah Ember) unless the user picks another.
enum Appearance: String, CaseIterable, Identifiable {
    case light, dark, system

    var id: Self { self }

    var title: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .system: return "System"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return .unspecified
        }
    }
}

/// Sets the theme on the window, so sheets, menus and the share sheet follow it and
/// going back to System takes effect at once (`preferredColorScheme(nil)` does not).
struct WindowAppearance: UIViewRepresentable {
    let appearance: Appearance

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.style = appearance.style
    }

    final class Probe: UIView {
        var style: UIUserInterfaceStyle = .light {
            didSet { window?.overrideUserInterfaceStyle = style }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.overrideUserInterfaceStyle = style
        }
    }
}

/// UserDefaults keys for the choices in Settings.
enum SettingKey {
    static let appearance = "appearance"
    static let defaultCountry = "defaultCountry"
    static let keepPhotos = "keepPhotos"
}
