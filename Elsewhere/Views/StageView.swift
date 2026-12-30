import SwiftUI

/// The sounds themselves: drag to move, tap for options, drag off the edge to remove.
struct StageView: View {
    @Environment(Field.self) private var field
    let geometry: StageGeometry
    let selected: UUID?
    let onSelect: (UUID) -> Void

    var body: some View {
        ZStack {
            Color.clear
            ForEach(field.items) { item in
                Token(item: item, accent: field.place.accentColor, isSelected: item.id == selected)
                    .position(geometry.point(deg: item.deg, r: item.held ?? item.shown))
                    .zIndex(item.held == nil ? 0 : 1)
                    .gesture(drag(item.id))
                    .onTapGesture { onSelect(item.id) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.sound.name)
                    .accessibilityValue(describe(item))
                    .accessibilityHint("Double tap for options. Swipe up or down to change how close it is.")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAdjustableAction { field.nudge(item.id, closer: $0 == .increment) }
            }
        }
        .coordinateSpace(.named("stage"))
    }

    private func drag(_ id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("stage"))
            .onChanged { value in
                let spot = geometry.spot(at: value.location)
                field.drag(id, deg: spot.deg, distance: spot.r)
            }
            .onEnded { _ in field.drop(id) }
    }

    private func describe(_ item: Field.Item) -> String {
        let distance = item.r < 0.3 ? String(localized: "close") : item.r < 0.7 ? String(localized: "nearby") : String(localized: "far away")
        let d = abs(item.deg)
        let side = d < 30 ? String(localized: "ahead") : d > 150 ? String(localized: "behind you")
            : item.deg < 0 ? String(localized: "to your left") : String(localized: "to your right")
        return "\(distance), \(side)"
    }
}

private struct Token: View {
    let item: Field.Item
    let accent: Color
    let isSelected: Bool

    private var leaving: Bool { (item.held ?? 0) > Field.removeAt }
    /// Labels sit on the outside, clear of you in the middle.
    private var labelAbove: Bool { cos(item.deg * .pi / 180) > 0.1 }

    var body: some View {
        Image(systemName: item.sound.symbol)
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(isSelected ? Color.black.opacity(0.85) : .white)
            .frame(width: 56, height: 56)
            .background(Circle().fill(isSelected ? accent : Color.black.opacity(0.5)))
            .overlay(Circle().strokeBorder(accent, lineWidth: 1.5))
            .background(Ripple(count: item.pings, color: accent))
            .overlay(alignment: labelAbove ? .top : .bottom) {
                Text(item.sound.name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
                    .fixedSize()
                    .offset(y: labelAbove ? -21 : 21)
            }
            .contentShape(Circle())
            .scaleEffect(1.04 - min(1, item.held ?? item.shown) * 0.22)
            .opacity(leaving ? 0.35 : 1)
            .sensoryFeedback(.impact(weight: .light), trigger: item.held != nil)
            .sensoryFeedback(.warning, trigger: leaving) { _, now in now }
    }
}

/// A ring that spreads out each time a sound fires.
private struct Ripple: View {
    let count: Int
    let color: Color
    @State private var spread = false

    var body: some View {
        Circle()
            .stroke(color, lineWidth: 2)
            .scaleEffect(spread ? 2.3 : 1)
            .opacity(spread || count == 0 ? 0 : 0.9)
            .onChange(of: count) { _, _ in
                spread = false
                withAnimation(.easeOut(duration: 1.8)) { spread = true }
            }
            .accessibilityHidden(true)
    }
}
