// SPDX-License-Identifier: MIT

import Foundation

/// Readable names for an installed voice, taken from the voice catalog
/// and stored with the install so the speech extension can name the
/// system voices without the catalog. All fields are optional: a voice
/// with none of them keeps the names from its model config.
public struct VoiceLabels: Codable, Equatable, Sendable {
    /// Name of a one-voice model, in place of the config's dataset name.
    public var name: String?
    /// Short pack name appended to each speaker of a multi-voice
    /// model, e.g. "Prudence (Semaine)".
    public var pack: String?
    /// Name per speaker key of a multi-voice model.
    public var speakers: [String: String]?
    /// System language per speaker key (BCP 47, e.g. "en-AU"), for a
    /// pack whose speakers don't all share the model's language. A
    /// speaker without one is registered under the model's language.
    public var speakerLanguages: [String: String]?
    /// Name of the group the app lists this voice under, in place of
    /// the model's language (e.g. "English, various").
    public var group: String?
    /// System language of a one-voice model (BCP 47, e.g. "en-IE"),
    /// when it differs from the language its model config states.
    public var language: String?
    /// Level correction in decibels, so voices play at a similar
    /// loudness (catalog field `gain_db`). For a pack this is the
    /// correction of a speaker that has none of its own.
    public var gainDb: Double?
    /// Level correction per speaker key of a multi-voice model
    /// (catalog field `speaker_gains`).
    public var speakerGains: [String: Double]?
    /// Pace correction (catalog field `speed`): 1.1 speaks 10% faster
    /// than asked, for a voice that is naturally slow.
    public var speed: Double?
    /// How lively the pitch is, against the model's own setting
    /// (catalog field `intonation`): 1.15 is a little livelier, 0.85 a
    /// little steadier.
    public var intonation: Double?
    /// How uneven the timing of sounds is, against the model's own
    /// setting (catalog field `rhythm`), in the same way.
    public var rhythm: Double?

    public init(name: String? = nil,
                pack: String? = nil,
                speakers: [String: String]? = nil,
                speakerLanguages: [String: String]? = nil,
                group: String? = nil,
                language: String? = nil,
                gainDb: Double? = nil,
                speakerGains: [String: Double]? = nil,
                speed: Double? = nil,
                intonation: Double? = nil,
                rhythm: Double? = nil) {
        self.name = name
        self.pack = pack
        self.speakers = speakers
        self.speakerLanguages = speakerLanguages
        self.group = group
        self.language = language
        self.gainDb = gainDb
        self.speakerGains = speakerGains
        self.speed = speed
        self.intonation = intonation
        self.rhythm = rhythm
    }

    public var isEmpty: Bool {
        name == nil && pack == nil && group == nil && language == nil && gainDb == nil && speed == nil
            && intonation == nil && rhythm == nil
            && (speakers?.isEmpty ?? true) && (speakerLanguages?.isEmpty ?? true)
            && (speakerGains?.isEmpty ?? true)
    }

    /// The system language of one speaker of a multi-voice model.
    public static func speakerLanguage(forKey key: String,
                                       labels: VoiceLabels?,
                                       modelLanguage: String) -> String {
        labels?.speakerLanguages?[key] ?? modelLanguage
    }

    /// The factor to multiply a speaker's samples by. `speakers` is the
    /// model's speaker key -> id map. 1 when the catalog gave no level.
    /// Kept within +/-20 dB whatever the stored value says.
    public static func gain(forSpeakerId speakerId: Int,
                            speakers: [String: Int],
                            labels: VoiceLabels?) -> Float {
        guard let labels else { return 1 }
        var decibels = labels.gainDb ?? 0
        if let gains = labels.speakerGains,
           let key = speakers.first(where: { $0.value == speakerId })?.key,
           let own = gains[key] {
            decibels = own
        }
        let limited = min(max(decibels, -20), 20)
        return Float(pow(10, limited / 20))
    }

    /// How much faster than asked the voice speaks. 1 when the catalog
    /// gave no correction; kept within 0.5...2 whatever is stored.
    public static func pace(labels: VoiceLabels?) -> Float {
        guard let speed = labels?.speed, speed > 0 else { return 1 }
        return Float(min(max(speed, 0.5), 2))
    }

    /// A variability correction (`intonation`, `rhythm`) as a factor. 1
    /// when the catalog gave none; kept within 0.5...1.5, beyond which a
    /// voice turns flat or unstable.
    public static func variability(_ value: Double?) -> Float {
        guard let value, value > 0 else { return 1 }
        return Float(min(max(value, 0.5), 1.5))
    }

    /// The system voice name of a one-voice model.
    public static func voiceName(for info: ModelInfo, labels: VoiceLabels?) -> String {
        labels?.name ?? info.name.voiceDisplayName
    }

    /// The system voice name of one speaker of a multi-voice model.
    public static func speakerName(forKey key: String, labels: VoiceLabels?) -> String {
        let name = labels?.speakers?[key] ?? key.voiceDisplayName
        guard let pack = labels?.pack, !pack.isEmpty else {
            return name
        }
        return "\(name) (\(pack))"
    }
}

extension String {
    /// A voice or speaker name from a model config, made readable:
    /// "northern_english_male" -> "Northern English Male".
    public var voiceDisplayName: String {
        replacingOccurrences(of: "_", with: " ").capitalized
    }
}
