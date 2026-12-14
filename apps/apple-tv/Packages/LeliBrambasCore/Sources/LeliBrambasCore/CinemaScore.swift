import Foundation

/// Stable keys for app preferences. The original theme remains in each host's
/// previous location so existing builds keep using the exact same recording.
public enum CinemaScore: String, CaseIterable, Identifiable, Codable, Sendable {
    case goldenHour = "golden-hour"
    case grandPremiere = "grand-premiere"
    case stardust, afterglow, monument
    case silverScreen = "silver-screen"
    case aurora
    case timeCapsule = "time-capsule"
    case overture, infinity, original, silent

    public var id: String { rawValue }
    public var title: String { text.0 }
    public var mood: String { text.1 }
    public var instruments: String { text.2 }

    private var text: (String, String, String) {
        switch self {
        case .goldenHour: ("Golden Hour", "The last light of a childhood summer.", "Grand piano, strings, French horns")
        case .grandPremiere: ("The Grand Premiere", "The moment the velvet curtain lifts.", "Brass, strings, timpani")
        case .stardust: ("Stardust", "A little magic after dark.", "Celesta, harp, voices")
        case .afterglow: ("Afterglow", "A quiet moment held close.", "Soft piano, solo cello")
        case .monument: ("Monument", "One bold strike, a slow release.", "Low strings, orchestral percussion")
        case .silverScreen: ("Silver Screen", "An evening in old Hollywood.", "Violins, woodwinds, brass")
        case .aurora: ("Aurora", "Light spilling across the night sky.", "Singing glass, voices, strings")
        case .timeCapsule: ("Time Capsule", "The first flicker of a family film.", "Film projector, piano, strings")
        case .overture: ("Overture", "A quick pulse of anticipation.", "Spiccato strings, brass, percussion")
        case .infinity: ("Infinity", "An opening into endless space.", "Bowed vibraphone, choir")
        case .original: ("Original", "The familiar opening theme.", "Classic family jingle")
        case .silent: ("Silent", "Let the pictures speak.", "Visual intro only")
        }
    }

    // The standalone app links Core statically. SwiftPM clients (including
    // Apple TV) use the processed resources in the package bundle.
    private static func resource(forResource name: String, withExtension ext: String) -> URL? {
        #if SWIFT_PACKAGE
        Bundle.module.url(forResource: name, withExtension: ext)
        #else
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Scores")
        #endif
    }

    public var url: URL? {
        guard self != .silent, self != .original else { return nil }
        return Self.resource(forResource: rawValue, withExtension: "m4a")
    }

    private struct Analysis: Decodable {
        let duration: Double
        let levels: [UInt8]
    }
    private static let analysis: [String: Analysis] = {
        guard let url = resource(forResource: "ScoreIndex", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let index = try? PropertyListDecoder().decode([String: Analysis].self, from: data)
        else { return [:] }
        return index
    }()
    public var seconds: Double { Self.analysis[id]?.duration ?? 0 }
    public var waveform: [Double] { Self.analysis[id]?.levels.map { Double($0) / 255 } ?? [] }
}
