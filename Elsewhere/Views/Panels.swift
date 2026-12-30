import SwiftUI

private struct PanelTitle: View {
    let text: LocalizedStringKey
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
            .multilineTextAlignment(.center)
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

/// Describe a place in words, and have it made from the sounds in the app.
struct MakePanel: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    @AppStorage("wish") private var wish = ""
    @State private var work: Task<Void, Never>?
    @State private var trouble: String?
    @FocusState private var writing: Bool

    private let ideas = [
        String(localized: "Rowing across a lake at dawn, fog on the water"),
        String(localized: "Snowed in at a mountain hut, wolves far away"),
        String(localized: "Writing in a quiet library while it rains"),
    ]
    private var clean: String { wish.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PanelTitle(text: "Describe a place")
                TextField("Where do you want to be?", text: $wish, axis: .vertical)
                    .lineLimit(3...6)
                    .focused($writing)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.1)))
                    .onChange(of: wish) { _, now in
                        if now.count > PlaceMaker.longest { wish = String(now.prefix(PlaceMaker.longest)) }
                    }
                if clean.isEmpty {
                    ForEach(ideas, id: \.self) { idea in
                        Button { wish = idea } label: {
                            Text(idea).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                        .buttonStyle(Tile(isOn: false, accent: field.place.accentColor))
                    }
                }
                if let trouble { Text(trouble) }
                Button(action: make) {
                    HStack(spacing: 10) {
                        if work != nil { ProgressView().tint(.black) } else { Image(systemName: "sparkles") }
                        Text(work != nil ? "Making your place" : "Make this place")
                    }
                    .font(.body.weight(.semibold))
                }
                .buttonStyle(Tile(isOn: true, accent: field.place.accentColor, height: 56))
                .disabled(clean.count < 2 || work != nil)
                .opacity(clean.count < 2 ? 0.5 : 1)
                Text("Made only from the sounds in this app. Your description is sent to DeepSeek, an AI service.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
        .onDisappear { work?.cancel() }
    }

    private func make() {
        writing = false
        trouble = nil
        work = Task {
            defer { work = nil }
            do {
                let made = try await PlaceMaker.make(clean)
                guard !Task.isCancelled else { return }
                field.welcome(made)
                wish = ""
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                trouble = (error as? PlaceMaker.Trouble ?? .failed).text
            }
        }
    }
}

/// Sleep, focus and zen share one panel.
struct ModesPanel: View {
    enum Mode: String, CaseIterable {
        case sleep = "Sleep", focus = "Focus", zen = "Zen"

        var title: LocalizedStringKey {
            switch self {
            case .sleep: "Sleep"
            case .focus: "Focus"
            case .zen: "Zen"
            }
        }
    }

    @Environment(Field.self) private var field
    @AppStorage("mode") private var mode = Mode.sleep

    var body: some View {
        @Bindable var field = field
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .padding(.top, 8)
                switch mode {
                case .sleep: SleepOptions()
                case .focus: FocusOptions()
                case .zen: ZenOptions()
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
        .presentationDetents([.fraction(0.78), .large])
        .presentationDragIndicator(.visible)
    }
}

private struct FocusOptions: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    @AppStorage("focusWork") private var work = 25
    private let options = [(work: 25, rest: 5), (work: 50, rest: 10), (work: 90, rest: 15), (work: 0, rest: 0)]

    var body: some View {
        PanelTitle(text: "Focus")
        Text("A bowl rings and the sounds drift away for each break, then come back for the next round.")
            .foregroundStyle(.white.opacity(0.85))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(options, id: \.work) { option in
                Button { work = option.work } label: {
                    VStack(spacing: 2) {
                        Text(option.work == 0 ? "Flow" : "\(option.work) min").fontWeight(.semibold)
                        Text(option.work == 0 ? "No breaks" : "\(option.rest) min break").font(.footnote)
                    }
                }
                .buttonStyle(Tile(isOn: work == option.work, accent: field.place.accentColor, height: 62))
                .accessibilityAddTraits(work == option.work ? .isSelected : [])
            }
        }
        Button {
            let rest = options.first { $0.work == work }?.rest ?? 5
            field.startSession(.focus(work: work, rest: rest))
            dismiss()
        } label: { Label("Start focus", systemImage: "scope").fontWeight(.semibold) }
            .buttonStyle(Tile(isOn: true, accent: field.place.accentColor, height: 56))
            .disabled(field.items.isEmpty)
    }
}

private struct ZenOptions: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    @AppStorage("zenMinutes") private var minutes = 10
    @AppStorage("zenBreath") private var breath = "calm"

    var body: some View {
        PanelTitle(text: "Zen")
        Text("Breathe with the circle. The sounds come closer as you breathe in and drift back as you breathe out.")
            .foregroundStyle(.white.opacity(0.85))
        HStack(spacing: 8) {
            ForEach([5, 10, 20, 30], id: \.self) { option in
                Button("\(option) min") { minutes = option }
                    .buttonStyle(Tile(isOn: minutes == option, accent: field.place.accentColor))
                    .accessibilityAddTraits(minutes == option ? .isSelected : [])
            }
        }
        HStack(spacing: 8) {
            ForEach(Breath.all) { option in
                Button(option.name) { breath = option.id }
                    .buttonStyle(Tile(isOn: breath == option.id, accent: field.place.accentColor))
                    .accessibilityAddTraits(breath == option.id ? .isSelected : [])
            }
        }
        .font(.subheadline)
        Button {
            field.startSession(.zen(minutes: minutes, breath: Breath.all.first { $0.id == breath } ?? Breath.all[0]))
            dismiss()
        } label: { Label("Begin", systemImage: "circle.circle").fontWeight(.semibold) }
            .buttonStyle(Tile(isOn: true, accent: field.place.accentColor, height: 56))
            .disabled(field.items.isEmpty)
    }
}

private struct SleepOptions: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sleepMinutes") private var minutes = 45
    @AppStorage("sleepWakes") private var wakes = false
    @AppStorage("sleepWakeMinute") private var wakeMinute = 420
    @AppStorage("sleepWakePlace") private var wakePlace = "moss"
    private let options = [15, 30, 45, 60, 90, Night.allNight]

    private var accent: Color { field.place.accentColor }
    private var mornings: [Place] { field.places.filter { !$0.mix.isEmpty } }

    var body: some View {
        PanelTitle(text: "Sleep")
        Text("Near the end, every sound drifts out to the horizon until it’s gone.").foregroundStyle(.white.opacity(0.85))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(options, id: \.self) { option in
                Button { minutes = option } label: {
                    Text(option == Night.allNight ? "All night" : "\(option) min")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                }
                    .buttonStyle(Tile(isOn: minutes == option, accent: accent))
                    .accessibilityAddTraits(minutes == option ? .isSelected : [])
            }
        }
        Toggle("Wake me gently", isOn: $wakes.animation()).padding(.top, 4)
        if wakes { morning }
        Button { start() } label: { Label("Start sleep mode", systemImage: "moon.zzz.fill").fontWeight(.semibold) }
            .buttonStyle(Tile(isOn: true, accent: accent, height: 56))
            .disabled(field.items.isEmpty)
        Button(field.timerMinutes > 0 ? "Turn off timer" : "Only set the timer") {
            field.sleep(in: field.timerMinutes > 0 ? 0 : minutes)
            dismiss()
        }
        .buttonStyle(Tile(isOn: false, accent: accent))
    }

    @ViewBuilder private var morning: some View {
        DatePicker("Wake at", selection: wakeTime, displayedComponents: .hourAndMinute)
        HStack {
            Text("Wake to")
            Spacer()
            Picker("Wake to", selection: $wakePlace) {
                ForEach(mornings) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
        }
        if let wake = Night.next(minuteOfDay: wakeMinute) {
            Text("It drifts in over ten minutes. If you haven’t stopped it by \(wake.addingTimeInterval(Night.grace).formatted(date: .omitted, time: .shortened)), a normal alarm rings.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var wakeTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: wakeMinute / 60, minute: wakeMinute % 60, second: 0, of: .now) ?? .now
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            wakeMinute = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        }
    }

    private func start() {
        // A place that was deleted since falls back to the first morning in the list.
        let place = mornings.contains { $0.id == wakePlace } ? wakePlace : mornings.first?.id ?? ""
        field.startNight(minutes: minutes, wakeAt: wakes ? Night.next(minuteOfDay: wakeMinute) : nil, wakePlace: place)
        dismiss()
    }
}

struct OptionsPanel: View {
    @Environment(Field.self) private var field
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let item = field.item(id) {
                PanelTitle(text: LocalizedStringKey(item.sound.name))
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
