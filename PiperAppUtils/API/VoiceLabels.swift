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

    public init(name: String? = nil,
                pack: String? = nil,
                speakers: [String: String]? = nil,
                speakerLanguages: [String: String]? = nil,
                group: String? = nil,
                language: String? = nil,
                gainDb: Double? = nil,
                speakerGains: [String: Double]? = nil) {
        self.name = name
        self.pack = pack
        self.speakers = speakers
        self.speakerLanguages = speakerLanguages
        self.group = group
        self.language = language
        self.gainDb = gainDb
        self.speakerGains = speakerGains
    }

    public var isEmpty: Bool {
        name == nil && pack == nil && group == nil && language == nil && gainDb == nil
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
