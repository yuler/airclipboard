import SwiftUI

enum AppTheme: String, CaseIterable {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsLabel: View {
    let title: LocalizedStringKey
    let icon: String
    let color: Color

    init(_ title: LocalizedStringKey, _ icon: String, _ color: Color = .blue) {
        self.title = title
        self.icon = icon
        self.color = color
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            Text(title)
        }
    }
}

struct AppearanceSettings: View {
    @AppStorage("appLanguage") private var language = AppLanguage.system
    @AppStorage("appTheme") private var theme = AppTheme.system

    var body: some View {
        Section("Appearance") {
            LabeledContent {
                HStack(spacing: 2) {
                    option(.system, $language, "Follow System", icon: "circle.lefthalf.filled")
                    option(.chinese, $language, "简体中文", text: "🇨🇳 中")
                    option(.english, $language, "English", text: "🇺🇸 EN")
                }
                .optionGroup()
            } label: {
                SettingsLabel("Language", "globe")
            }
            LabeledContent {
                HStack(spacing: 2) {
                    option(.system, $theme, "Follow System", icon: "circle.lefthalf.filled")
                    option(.light, $theme, "Light", icon: "sun.max")
                    option(.dark, $theme, "Dark", icon: "moon.fill")
                }
                .optionGroup()
            } label: {
                SettingsLabel("Theme", "sun.max.fill", .indigo)
            }
        }
    }

    private func option<T: Equatable>(
        _ value: T, _ selection: Binding<T>, _ label: LocalizedStringKey,
        icon: String? = nil, text: String = ""
    ) -> some View {
        let selected = selection.wrappedValue == value
        return Button {
            selection.wrappedValue = value
        } label: {
            Group {
                if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                } else {
                    Text(verbatim: text).font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(selected ? Color.accentColor : .secondary)
            .frame(width: 52, height: 34)
            .background {
                if selected { Capsule().fill(.clear).airGlassSurface(in: Capsule()) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    func optionGroup() -> some View {
        padding(3).background(Color(.tertiarySystemFill), in: Capsule())
    }
}

// Resolve the navigation title again while the settings screen is already pushed.
struct SettingsTitle: ViewModifier {
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let title = LocalizedStringResource("Settings", locale: locale)
        content.navigationTitle(Text(verbatim: String(localized: title)))
    }
}
