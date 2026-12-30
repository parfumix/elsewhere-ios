import SwiftUI
import UIKit

/// The bedside screen: black, with a dim clock. A tap shows the controls for a few seconds.
/// The screen stays on only while the phone is charging.
struct NightView: View {
    @Environment(Field.self) private var field
    let night: Night
    @State private var touched = false
    @State private var touches = 0

    private var isMorning: Bool { field.phase == .waking }
    private var showsControls: Bool { touched || isMorning }

    var body: some View {
        ZStack {
            Color.black
            if isMorning { Sunrise(night: night, place: field.place).transition(.opacity) }
            TimelineView(.everyMinute) { timeline in clock(timeline.date) }
            VStack(spacing: 10) {
                Spacer()
                if showsControls { controls.transition(.opacity) }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 48)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { touches += 1 }
        .animation(.easeInOut(duration: 0.5), value: showsControls)
        .task(id: touches) {
            guard touches > 0 else { return }
            touched = true
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { touched = false }
        }
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            stayAwake()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in stayAwake() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func stayAwake() {
        let state = UIDevice.current.batteryState
        UIApplication.shared.isIdleTimerDisabled = state == .charging || state == .full
    }

    private func clock(_ now: Date) -> some View {
        // It wanders a little each minute, so it can't mark the screen.
        let minute = (now.timeIntervalSinceReferenceDate / 60).rounded(.down)
        let dim = isMorning ? 0.95 : touched ? 0.6 : 0.28
        return VStack(spacing: 10) {
            Text(now, format: .dateTime.hour().minute())
                .font(.system(size: 84, weight: .light, design: .serif).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(status(now)).font(.body).multilineTextAlignment(.center)
        }
        .foregroundStyle(isMorning ? .white : Color(hex: "#d8a26a"))
        .shadow(color: .black.opacity(isMorning ? 0.45 : 0), radius: 8)
        .opacity(dim)
        .padding(.horizontal, 32)
        .offset(x: sin(minute) * 16, y: cos(minute * 0.7) * 26 - 40)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Double tap for controls")
        .accessibilityAction { touches += 1 }
    }

    private func status(_ now: Date) -> String {
        if let problem = field.problem { return problem }
        let wake = night.wakeAt.map(time)
        switch field.phase {
        case .falling:
            let until = String(localized: "\(field.place.name) until \(time(night.soundEndsAt))")
            return wake.map { until + "\n" + String(localized: "Waking you at \($0)") } ?? until
        case .quiet: return wake.map { String(localized: "Waking you at \($0)") } ?? String(localized: "Sleep well")
        case .waking, .over: return (night.wakeAt ?? now) > now ? String(localized: "Morning is on its way") : String(localized: "Good morning")
        }
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    @ViewBuilder private var controls: some View {
        if isMorning {
            button("I’m awake", "sun.max.fill", bright: true) { field.endNight() }
        } else {
            if let note = alarmNote { Text(note).font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center) }
            if field.phase == .quiet {
                button("Play again", "play.fill") { field.playAgain() }
            } else {
                button("Stop the sound now", "pause.fill") { field.pause() }
            }
            button("Close sleep mode", "xmark") { field.endNight() }
        }
    }

    private var alarmNote: String? {
        guard let alarmAt = night.alarmAt, let backup = field.backup else { return nil }
        return backup ? String(localized: "Backup alarm at \(time(alarmAt))") : String(localized: "No backup alarm. Set your usual one too.")
    }

    private func button(_ title: LocalizedStringKey, _ symbol: String, bright: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(bright ? Color.black.opacity(0.85) : .white.opacity(0.8))
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(bright ? field.place.accentColor : .white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}

/// The morning sky, brightening as the sounds arrive.
private struct Sunrise: View {
    let night: Night
    let place: Place

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { timeline in
            let risen = night.risen(at: timeline.date)
            LinearGradient(colors: place.skyColors, startPoint: .top, endPoint: .bottom)
                .opacity(risen * 0.85)
                .animation(.linear(duration: 2), value: risen)
        }
        .accessibilityHidden(true)
    }
}
