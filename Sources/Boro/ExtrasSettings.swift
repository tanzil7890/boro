import SwiftUI

// MARK: feat/extras - Settings sections for the newer features.

/// The boro's colour for the current theme.
struct SkinPicker: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        let dark = settings.prefs.theme == .darkMatte
        let now = BoroSkin.active(settings.prefs)
        VStack(alignment: .leading, spacing: 8) {
            Text("Boro colour")
            HStack(spacing: 14) {
                ForEach(dark ? BoroSkin.dark : BoroSkin.light) { s in
                    Button { if dark { settings.prefs.extras.skin = s } else { settings.prefs.extras.lightSkin = s } } label: {
                        VStack(spacing: 4) {
                            Circle().fill(s.pill ?? (dark ? .black : Color(white: 0.97))).frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                                .padding(3)
                                .overlay(Circle().strokeBorder(now == s ? Color.accentColor : .clear, lineWidth: 2))
                            Text(L(s.title)).font(.caption2).foregroundStyle(now == s ? .primary : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L(s.title)).accessibilityAddTraits(now == s ? .isSelected : [])
                }
            }
        }
    }
}

struct BoroExtrasSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section("Colour and display") {
            SkinPicker()
            HStack {
                Text("Closed boro opacity")
                Slider(value: $settings.prefs.extras.closedOpacity, in: 40...100, step: 5)
                Text("\(Int(settings.prefs.extras.closedOpacity))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            }
            Picker("Show the boro on", selection: $settings.prefs.extras.display) {
                ForEach(BoroDisplay.allCases) { Text(L($0.title)).tag($0) }
            }
            if settings.prefs.extras.display == .pointer {
                Text("With more than one display, the closed boro moves to the display your pointer is on.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct GreetingSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section("Greeting") {
            Toggle("Greet me when I come back to my Mac", isOn: $settings.prefs.extras.greetings)
            Text("Good morning, afternoon or evening with your next event, once for each part of the day.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct TourSettingsSection: View {
    var body: some View {
        Section("Welcome tour") {
            HStack {
                Text("A short introduction to the boro.").foregroundStyle(.secondary)
                Spacer()
                Button("Show the Tour") { WelcomeTour.shared.show() }
            }
        }
    }
}
