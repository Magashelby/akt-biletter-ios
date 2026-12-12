import SwiftUI
import UIKit

// MARK: - JSON Data Models

struct ExamDataset: Codable, Sendable {
    let meta: ExamMeta
    let skeleton: UniversalSkeleton
    let blocks: [TopicBlock]
    let tickets: [ExamTicket]
    let qa: [String: QAItem]
}

struct ExamMeta: Codable, Sendable {
    let course: String
    let program: String
    let author: String
    let ticketCount: Int
    let uniqueQaCount: Int
}

struct UniversalSkeleton: Codable, Sendable {
    let acronym: String
    let title: String
    let desc: String
    let steps: [SkeletonStep]
}

struct SkeletonStep: Codable, Sendable, Identifiable {
    var id: String { letter }
    let letter: String
    let name: String
    let detail: String
}

struct TopicBlock: Codable, Sendable, Identifiable {
    let id: Int
    let title: String
    let subtitle: String
    let icon: String
    let color: String
    let shortTip: String
    let audio: String
    let duration: Double
    let qaIds: [String]
    let chapters: [AudioChapter]
}

struct AudioChapter: Codable, Sendable, Identifiable {
    var id: String { qaId }
    let qaId: String
    let qStart: Double
    let qEnd: Double
    let thinkStart: Double
    let thinkEnd: Double
    let aStart: Double
    let aEnd: Double
    let end: Double
}

struct ExamTicket: Codable, Sendable, Identifiable {
    var id: Int { num }
    let num: Int
    let q1: String
    let q2: String
    let q1Text: String?
    let q2Text: String?
    let q1DupOf: String?
    let q2DupOf: String?
}

struct QAItem: Codable, Sendable, Identifiable {
    let id: String
    let block: Int
    let tickets: [String]
    let question: String
    let mnemonic: String
    let bullets: [String]
    let example: String
    let qAudio: String
    let aAudio: String
    let qDuration: Double
    let aDuration: Double
}

// MARK: - App State & Persistence

enum AppTheme: String, CaseIterable {
    case system, dark, light

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

@MainActor
final class ExamStore: ObservableObject {
    @Published private(set) var dataset: ExamDataset?
    @Published private(set) var loadError: String?
    @Published var learnedIds: Set<String> = []
    @Published var theme: AppTheme = .system
    @Published var autoHideAnswer: Bool = true

    private let learnedKey = "akt_learned_v1"
    private let themeKey = "akt_theme_v1"
    private let autoHideKey = "akt_autohide_v1"

    init() {
        loadPrefs()
        loadBundledDataset()
    }

    private func loadPrefs() {
        let ud = UserDefaults.standard
        if let arr = ud.stringArray(forKey: learnedKey) {
            learnedIds = Set(arr)
        }
        if let rawTheme = ud.string(forKey: themeKey), let t = AppTheme(rawValue: rawTheme) {
            theme = t
        }
        if ud.object(forKey: autoHideKey) != nil {
            autoHideAnswer = ud.bool(forKey: autoHideKey)
        }
    }

    private func loadBundledDataset() {
        guard let url = Self.resourceURL(relativePath: "data/tickets.json") else {
            loadError = "data/tickets.json файлы табылмады."
            return
        }
        do {
            let data = try Data(contentsOf: url)
            dataset = try JSONDecoder().decode(ExamDataset.self, from: data)
        } catch {
            loadError = "Деректерді оқу қатесі: \(error.localizedDescription)"
        }
    }

    nonisolated static func resourceURL(relativePath: String) -> URL? {
        guard let base = Bundle.main.resourceURL else { return nil }
        let direct = base.appendingPathComponent("BundleData").appendingPathComponent(relativePath)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        let fallback = base.appendingPathComponent(relativePath)
        if FileManager.default.fileExists(atPath: fallback.path) {
            return fallback
        }
        return nil
    }

    func toggleLearned(_ qaId: String) {
        if learnedIds.contains(qaId) {
            learnedIds.remove(qaId)
        } else {
            learnedIds.insert(qaId)
        }
        UserDefaults.standard.set(Array(learnedIds), forKey: learnedKey)
        Haptics.light()
    }

    func markLearned(_ qaId: String) {
        if !learnedIds.contains(qaId) {
            learnedIds.insert(qaId)
            UserDefaults.standard.set(Array(learnedIds), forKey: learnedKey)
        }
        Haptics.success()
    }

    func resetProgress() {
        learnedIds.removeAll()
        UserDefaults.standard.removeObject(forKey: learnedKey)
    }

    func cycleTheme() {
        switch theme {
        case .system: theme = .dark
        case .dark: theme = .light
        case .light: theme = .system
        }
        UserDefaults.standard.set(theme.rawValue, forKey: themeKey)
        Haptics.light()
    }

    func toggleAutoHide() {
        autoHideAnswer.toggle()
        UserDefaults.standard.set(autoHideAnswer, forKey: autoHideKey)
        Haptics.light()
    }

    func block(for id: Int) -> TopicBlock? {
        dataset?.blocks.first(where: { $0.id == id })
    }

    func qa(for id: String) -> QAItem? {
        dataset?.qa[id]
    }

    var totalUniqueCount: Int {
        dataset?.qa.count ?? 46
    }
}

// MARK: - Formatting & Helpers

enum TimeFmt {
    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func minSecLabel(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let m = total / 60
        let s = total % 60
        return m > 0 ? "\(m) мин \(s) с" : "\(s) с"
    }
}

enum Haptics {
    @MainActor static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    @MainActor static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    @MainActor static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
