import SwiftUI

private struct PanelTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 28, weight: .medium, design: .serif))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A large button that fills with the accent colour when on.
private struct Tile: ButtonStyle {
    let isOn: Bool
    let accent: Color
    var height: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(isOn ? Color.black.opacity(0.85) : .white)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(isOn ? accent : .white.opacity(0.1)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct SoundsPanel: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private let columns = [GridItem(.adaptive(minimum: 98), spacing: 8)]
    private var isFull: Bool { field.items.count >= Field.limit }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PanelTitle(text: "Sounds")
                if isFull {
                    Text("Nine at once is the most. Remove one to add another.").foregroundStyle(.white.opacity(0.85))
                }
                ForEach(Catalog.shared.groups, id: \.name) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(group.sounds) { sound in tile(sound) }
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Name this place", text: $name)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 50)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.1)))
                        .submitLabel(.done)
                    Button("Save place") {
                        field.savePlace(named: name)
                        dismiss()
                    }
                    .buttonStyle(Tile(isOn: false, accent: field.place.accentColor))
                    .frame(width: 120)
                    .disabled(field.items.isEmpty)
                }
                .padding(.top, 6)
            }
            .padding(20)
        }
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
    }

    private func tile(_ sound: Sound) -> some View {
        let isOn = field.items.contains { $0.sound.id == sound.id }
        return Button { field.toggle(sound) } label: {
            VStack(spacing: 8) {
                Image(systemName: sound.symbol).font(.system(size: 21, weight: .medium)).frame(height: 26)
                Text(sound.name).font(.footnote).multilineTextAlignment(.center).lineLimit(2)
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(Tile(isOn: isOn, accent: field.place.accentColor, height: 86))
        .disabled(isFull && !isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

struct TimerPanel: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    private let options = [15, 30, 45, 60, 90, 480]

    var body: some View {
        @Bindable var field = field
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PanelTitle(text: "Sleep timer")
                Text("Near the end, every sound drifts out to the horizon until it’s gone.").foregroundStyle(.white.opacity(0.85))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(options, id: \.self) { minutes in
                        Button(minutes == 480 ? "8 hours" : "\(minutes) min") {
                            field.sleep(in: minutes)
                            dismiss()
                        }
                        .buttonStyle(Tile(isOn: field.timerMinutes == minutes, accent: field.place.accentColor))
                    }
                }
                if field.timerMinutes > 0 {
                    Button("Turn off timer") { field.sleep(in: 0) }
                        .buttonStyle(Tile(isOn: false, accent: field.place.accentColor))
                }
                Text("Listening").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).padding(.top, 8)
                if field.headTrackingAvailable {
                    Toggle("Follow my head (AirPods)", isOn: $field.headTracking)
                }
                Toggle("Play alongside other apps", isOn: $field.alongsideOthers)
            }
            .foregroundStyle(.white)
            .padding(20)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

struct OptionsPanel: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let item = field.item(id) {
                PanelTitle(text: item.sound.name)
                if item.sound.kind == .event, !item.sound.isSteady {
                    HStack(spacing: 12) {
                        Text("Rarely")
                        Slider(value: Binding(get: { field.item(id)?.often ?? 0.5 }, set: { field.setOften(id, $0) }), in: 0...1)
                            .accessibilityLabel("How often")
                        Text("Often")
                    }
                    .font(.subheadline)
                }
                HStack(spacing: 8) {
                    Button("Wander around me") { field.setWander(id, !item.wander) }
                        .buttonStyle(Tile(isOn: item.wander, accent: field.place.accentColor))
                        .accessibilityAddTraits(item.wander ? .isSelected : [])
                    Button("Remove") {
                        field.remove(id)
                        dismiss()
                    }
                    .buttonStyle(Tile(isOn: false, accent: field.place.accentColor))
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(20)
        .presentationDetents([.height(210)])
        .presentationBackgroundInteraction(.enabled)
        .presentationDragIndicator(.visible)
    }
}
