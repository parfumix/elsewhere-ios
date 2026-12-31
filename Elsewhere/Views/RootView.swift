import SwiftUI

struct RootView: View {
    enum Panel: Identifiable, Equatable {
        case sounds, modes, make, options(UUID)
        var id: String {
            switch self {
            case .sounds: "sounds"
            case .modes: "modes"
            case .make: "make"
            case .options(let id): id.uuidString
            }
        }
    }

    @Environment(Field.self) private var field
    @Environment(\.scenePhase) private var scenePhase
    @State private var panel: Panel?
    @AppStorage("seenHint") private var seenHint = false

    private var selected: UUID? {
        if case .options(let id) = panel { return id }
        return nil
    }

    var body: some View {
        ZStack {
            // The scene is taken away, not covered, so nothing is drawn all night.
            if let night = field.night {
                NightView(night: night).transition(.opacity)
            } else if let session = field.session {
                SessionView(session: session).transition(.opacity)
            } else {
                stage.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 1.2), value: isOnStage)
        .onChange(of: isOnStage) { _, _ in panel = nil }
        .onChange(of: scenePhase) { _, now in if now == .active { field.returned() } }
    }

    private var isOnStage: Bool { field.night == nil && field.session == nil }

    private var stage: some View {
        GeometryReader { safe in
            GeometryReader { full in
                let geometry = StageGeometry(size: full.size, top: safe.safeAreaInsets.top, bottom: safe.safeAreaInsets.bottom)
                ZStack {
                    SceneView(place: field.place, geometry: geometry)
                        .id(field.place.id)
                        .transition(.opacity)
                    StageView(geometry: geometry, selected: selected) { panel = .options($0) }
                    hint
                        .position(x: full.size.width / 2, y: geometry.horizon - 26)
                        .allowsHitTesting(false)
                }
                .animation(.easeInOut(duration: 0.9), value: field.place.id)
            }
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 0)
                ControlBar(panel: $panel)
                PlaceStrip(panel: $panel).padding(.top, 10)
            }
            .padding(.bottom, 8)
        }
        .background(Color(hex: field.place.ground[1]).ignoresSafeArea())
        .tint(field.place.accentColor)
        .onChange(of: field.items.contains { $0.held != nil }) { _, dragging in if !dragging { seenHint = true } }
        .sheet(item: $panel) { panel in
            Group {
                switch panel {
                case .sounds: SoundsPanel()
                case .modes: ModesPanel()
                case .make: MakePanel()
                case .options(let id): OptionsPanel(id: id)
                }
            }
            .tint(field.place.accentColor)
            .presentationBackground(field.place.panelColor)
            .presentationCornerRadius(28)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 6) {
                Text(field.place.name)
                    .font(.system(size: 40, weight: .medium, design: .serif))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(field.place.line)
                    .font(.body)
                    .frame(maxWidth: 270, alignment: .leading)
            }
            Spacer()
            if let end = field.endsAt, end > .now {
                Text(timerInterval: Date.now...end, countsDown: true)
                    .font(.subheadline.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80, alignment: .trailing)
            }
        }
        .foregroundStyle(field.place.inkColor)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var hint: some View {
        if let text = hintText {
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.7), radius: 4)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private var hintText: String? {
        if let problem = field.problem { return problem }
        if let notice = field.notice { return notice }
        if let held = field.items.compactMap(\.held).first {
            return held > Field.removeAt ? String(localized: "Let go to remove") : nil
        }
        return field.playing && !seenHint ? String(localized: "Drag a sound. Closer is louder.") : nil
    }
}

struct ControlBar: View {
    @Environment(Field.self) private var field
    @Binding var panel: RootView.Panel?

    var body: some View {
        @Bindable var field = field
        HStack(spacing: 12) {
            Button {
                if field.items.isEmpty { panel = .sounds } else { field.togglePlay() }
            } label: {
                Image(systemName: field.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.black.opacity(0.85))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(field.place.accentColor))
            }
            .accessibilityLabel(field.playing ? "Pause" : "Play")
            .sensoryFeedback(.impact, trigger: field.playing)

            HStack(spacing: 8) {
                Text("Calm")
                Slider(value: $field.wild, in: 0...1, onEditingChanged: { if !$0 { field.save() } })
                    .accessibilityLabel("Weather, calm to wild")
                Text("Wild")
            }
            .font(.footnote)
            .foregroundStyle(.white)

            round("timer", "Sleep, focus and zen") { panel = .modes }
            round("plus", "Add sounds") { panel = .sounds }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func round(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Circle().fill(.black.opacity(0.45)))
        }
        .accessibilityLabel(label)
    }
}

struct PlaceStrip: View {
    @Environment(Field.self) private var field
    @Binding var panel: RootView.Panel?

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if PlaceMaker.isReady {
                        Button { panel = .make } label: { MakeCard() }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Describe a new place")
                    }
                    ForEach(field.places) { place in
                        Button {
                            field.go(to: place)
                            if place.mix.isEmpty { panel = .sounds }
                        } label: { PlaceCard(place: place, isOn: place.id == field.place.id) }
                            .buttonStyle(.plain)
                            .id(place.id)
                            .accessibilityAddTraits(place.id == field.place.id ? .isSelected : [])
                            .contextMenu {
                                if field.mine.contains(where: { $0.id == place.id }) {
                                    Button("Delete place", systemImage: "trash", role: .destructive) { field.deletePlace(place) }
                                }
                            }
                    }
                }
                .padding(.horizontal, 16)
            }
            .onChange(of: field.place.id) { _, id in withAnimation { reader.scrollTo(id, anchor: .center) } }
            .onAppear { reader.scrollTo(field.place.id, anchor: .center) }
        }
        .frame(height: 72)
    }
}

private struct MakeCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "sparkles").font(.system(size: 18, weight: .medium))
            Spacer(minLength: 0)
            Text("New place").font(.footnote.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(10)
        .frame(width: 104, height: 72, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.45)))
    }
}

private struct PlaceCard: View {
    let place: Place
    let isOn: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: place.skyColors, startPoint: .top, endPoint: .bottom)
            if let moon = place.moon {
                Circle()
                    .fill(Color(hex: moon.color))
                    .frame(width: 10 + moon.size * 80, height: 10 + moon.size * 80)
                    .position(x: moon.x * 104, y: 16)
            }
            Skyline(shape: place.shape).fill(place.panelColor)
            Text(place.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10)
                .padding(.bottom, 7)
        }
        .frame(width: 104, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white, lineWidth: isOn ? 2.5 : 0))
    }
}

private struct Skyline: Shape {
    let shape: Place.Shape

    /// Heights from 0 (bottom) to 1 (top); blocky shapes hold each height as a step.
    private var heights: [Double] {
        switch shape {
        case .pines: [0.36, 0.56, 0.38, 0.62, 0.36, 0.58, 0.38, 0.64, 0.38, 0.56, 0.36, 0.60, 0.38, 0.54, 0.36]
        case .peaks: [0.34, 0.68, 0.46, 0.84, 0.44, 0.62, 0.36]
        case .city: [0.5, 0.66, 0.44, 0.76, 0.5, 0.62, 0.42, 0.68]
        case .shelves: [0.56, 0.62, 0.54, 0.66, 0.58, 0.64, 0.52, 0.66, 0.58, 0.64, 0.56]
        case .hills, .dunes, .reef: [0.36, 0.52, 0.56, 0.44, 0.38, 0.48, 0.54]
        case .village: []
        }
    }

    /// Two houses with a church between them, as x and height.
    private static let village = [
        (0.0, 0.4), (0.1, 0.4), (0.1, 0.52), (0.08, 0.52), (0.19, 0.68), (0.3, 0.52), (0.28, 0.52), (0.28, 0.42),
        (0.46, 0.44), (0.46, 0.7), (0.5, 0.92), (0.54, 0.7), (0.54, 0.44),
        (0.7, 0.42), (0.7, 0.54), (0.68, 0.54), (0.81, 0.72), (0.94, 0.54), (0.92, 0.54), (0.92, 0.4), (1.0, 0.38),
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        let blocky = shape == .city || shape == .shelves
        let count = Double(blocky ? heights.count : heights.count - 1)
        if shape == .village {
            for (x, h) in Self.village { path.addLine(to: CGPoint(x: rect.minX + rect.width * x, y: rect.maxY - rect.height * h)) }
        }
        for (i, h) in heights.enumerated() {
            let x = rect.minX + rect.width * Double(i) / count, y = rect.maxY - rect.height * h
            path.addLine(to: CGPoint(x: x, y: y))
            if blocky { path.addLine(to: CGPoint(x: rect.minX + rect.width * Double(i + 1) / count, y: y)) }
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
