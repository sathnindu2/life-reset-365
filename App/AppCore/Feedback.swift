import AudioToolbox
import SwiftUI
import UIKit

/// Short sounds and haptics. Sounds are iOS's own system sounds, so they follow the
/// ring/silent switch. Every kind can be turned off in Profile > Sound and haptics.
@MainActor
enum Feedback {
    enum Kind: String, CaseIterable {
        case tap, complete, xp, levelUp, achievement

        var label: String {
            switch self {
            case .tap: return "Buttons"
            case .complete: return "Task completion"
            case .xp: return "XP collected"
            case .levelUp: return "Level-ups"
            case .achievement: return "Achievements"
            }
        }

        fileprivate var soundID: SystemSoundID {
            switch self {
            case .tap: return 1104
            case .complete: return 1057
            case .xp: return 1103
            case .levelUp: return 1025
            case .achievement: return 1026
            }
        }
    }

    static let masterKey = "sound.master"
    static let hapticsKey = "haptics.on"
    static func soundKey(_ kind: Kind) -> String { "sound.\(kind.rawValue)" }

    private static var lastPlayed: [Kind: Date] = [:]

    static func isOn(_ key: String, default value: Bool = true) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }

    static func play(_ kind: Kind) {
        // Several awards can land together; play each kind at most once a second.
        if let last = lastPlayed[kind], Date.now.timeIntervalSince(last) < 1 { return }
        lastPlayed[kind] = .now

        let defaultOn = kind != .tap
        if isOn(masterKey), isOn(soundKey(kind), default: defaultOn) {
            AudioServicesPlaySystemSound(kind.soundID)
        }
        guard isOn(hapticsKey) else { return }
        switch kind {
        case .tap:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .complete, .xp:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .levelUp, .achievement:
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }
}

struct SoundSettingsView: View {
    @AppStorage(Feedback.masterKey) private var master = true
    @AppStorage(Feedback.hapticsKey) private var haptics = true

    var body: some View {
        Form {
            Section {
                Toggle("Sounds", isOn: $master)
                Toggle("Haptics", isOn: $haptics)
            } footer: {
                Text("Sounds are quiet system sounds and stay off when your iPhone is on silent.")
            }
            if master {
                Section("Play a sound for") {
                    ForEach(Feedback.Kind.allCases, id: \.self) { kind in
                        KindToggle(kind: kind)
                    }
                }
            }
        }
        .themedForm()
        .navigationTitle("Sound and haptics")
    }

    private struct KindToggle: View {
        var kind: Feedback.Kind
        @AppStorage private var isOn: Bool

        init(kind: Feedback.Kind) {
            self.kind = kind
            _isOn = AppStorage(wrappedValue: kind != .tap, Feedback.soundKey(kind))
        }

        var body: some View {
            Toggle(kind.label, isOn: $isOn)
        }
    }
}
