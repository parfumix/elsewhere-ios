import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// A real system alarm behind the gentle one. It rings through Silent mode and Focus,
/// and still rings if iOS closes the app overnight. Needs iOS 26.
enum WakeAlarm {
    private static let key = "wakeAlarm"

    static var isSet: Bool { UserDefaults.standard.string(forKey: key) != nil }

    /// Returns false when there is no alarm to rely on: an older iOS, or permission refused.
    static func set(for date: Date) async -> Bool {
        cancel()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                guard try await AlarmManager.shared.requestAuthorization() == .authorized else { return false }
                let id = UUID()
                let attributes = AlarmAttributes<Morning>(presentation: AlarmPresentation(alert: alert), tintColor: .orange)
                _ = try await AlarmManager.shared.schedule(id: id, configuration: .alarm(schedule: .fixed(date), attributes: attributes))
                UserDefaults.standard.set(id.uuidString, forKey: key)
                return true
            } catch { return false }
        }
        #endif
        return false
    }

    static func cancel() {
        guard let id = UserDefaults.standard.string(forKey: key).flatMap(UUID.init) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { try? AlarmManager.shared.cancel(id: id) }
        #endif
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private struct Morning: AlarmMetadata {}

    @available(iOS 26.0, *)
    private static var alert: AlarmPresentation.Alert {
        if #available(iOS 26.1, *) { return .init(title: "Good morning") }
        return .init(title: "Good morning", stopButton: AlarmButton(text: "I’m awake", textColor: .white, systemImageName: "sun.max.fill"))
    }
    #endif
}
