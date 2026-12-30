import SwiftUI
import UIKit

/// Focus and zen: one calm shape in the middle of a darkened sky.
struct SessionView: View {
    @Environment(Field.self) private var field
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: Session

    private var place: Place { field.place }

    var body: some View {
        ZStack {
            LinearGradient(colors: place.skyColors, startPoint: .top, endPoint: .bottom)
                .overlay(.black.opacity(0.62))
            Group {
                if let breath = session.breath { breathing(breath) } else { focusing }
            }
            .offset(y: -50)
            VStack {
                Spacer()
                controls
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 48)
        }
        .foregroundStyle(.white)
        .ignoresSafeArea()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            stayAwake()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in stayAwake() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// Zen needs its circle in view. Focus keeps the screen on only while charging.
    private func stayAwake() {
        let state = UIDevice.current.batteryState
        UIApplication.shared.isIdleTimerDisabled = session.isZen || state == .charging || state == .full
    }

    // MARK: Focus

    private var focusing: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let step = session.step(at: timeline.date)
            let isRest = if case .rest = step.phase { true } else { false }
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 6)
                if let left = step.left, let length = step.length {
                    Circle()
                        .trim(from: 0, to: left / length)
                        .stroke(place.accentColor.opacity(isRest ? 0.5 : 1), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: left)
                }
                VStack(spacing: 8) {
                    Text(amount(step, at: timeline.date))
                        .font(.system(size: 46, weight: .light, design: .serif).monospacedDigit())
                    Text(caption(step)).font(.body).foregroundStyle(.white.opacity(0.85))
                }
                .multilineTextAlignment(.center)
            }
            .frame(width: 260, height: 260)
            .accessibilityElement(children: .combine)
        }
    }

    /// Whole minutes until the last one, so nothing ticks at you while you work.
    private func amount(_ step: Session.Step, at now: Date) -> String {
        guard let left = step.left else { return String(localized: "\(Int(session.elapsed(at: now) / 60)) min") }
        return left > 60 ? String(localized: "\(Int((left / 60).rounded(.up))) min") : String(localized: "\(Int(left.rounded(.up))) s")
    }

    private func caption(_ step: Session.Step) -> String {
        if session.pausedAt != nil { return String(localized: "Paused") }
        switch step.phase {
        case .active(let round): return step.left == nil ? String(localized: "In flow") : String(localized: "Focus, round \(round)")
        case .rest: return String(localized: "Break. Stand up, look far away.")
        case .done: return String(localized: "Done")
        }
    }

    // MARK: Zen

    private func breathing(_ breath: Breath) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: session.pausedAt != nil)) { timeline in
            let step = session.step(at: timeline.date)
            let isDone = step.phase == .done
            let now = breath.moment(at: session.elapsed(at: timeline.date))
            let full = isDone ? 0 : now.full
            VStack(spacing: 40) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 2)
                    Circle()
                        .fill(place.accentColor.opacity(reduceMotion ? 0.2 + full * 0.6 : 0.55))
                        .scaleEffect(reduceMotion ? 0.8 : 0.4 + full * 0.6)
                }
                .frame(width: 260, height: 260)
                VStack(spacing: 6) {
                    Text(isDone ? String(localized: "Well done") : session.pausedAt == nil ? now.cue.text : String(localized: "Paused"))
                        .font(.system(size: 28, weight: .medium, design: .serif))
                    Text(isDone ? " " : String(localized: "\(Int(((step.left ?? 0) / 60).rounded(.up))) min left"))
                        .font(.body).foregroundStyle(.white.opacity(0.7))
                }
            }
            // A soft tap at each turn, so you can close your eyes.
            .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: now.cue) { _, _ in !isDone }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 10) {
            button(field.playing ? "Pause" : "Resume", field.playing ? "pause.fill" : "play.fill") { field.togglePlay() }
            if !session.isZen, session.step(at: .now).left != nil {
                button("Skip", "forward.end.fill") { field.skipPhase() }
            }
            button("End", "xmark") { field.endSession() }
        }
    }

    private func button(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
