// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import Foundation
import PiperAppUtils

class Voice: Decodable {
    let key: String
    let name: String
    let quality: String
    let language: PiperAppUtils.Language
    let files: [String: VoiceFile]
    /// Effective license shown to the user: the most restrictive of the model
    /// license and the training-data license. Optional so catalog entries
    /// written before per-voice licenses were added still decode.
    let license: String?
    let modelLicense: String?
    let trainingData: TrainingData?
    /// Alternative model builds from the catalog's `variants` field,
    /// keyed by format ("int8"). Optional so older catalog entries
    /// still decode, and deliberately excluded from Equatable and
    /// Hashable: a voice's identity stays on the original fields,
    /// whichever build ends up downloaded.
    let variants: [String: VoiceVariant]?
    /// Split (encoder/decoder) build of this voice from the catalog's
    /// top-level `split` field, following the `variants` precedent:
    /// optional so older catalog entries still decode, and deliberately
    /// excluded from Equatable and Hashable. It must not live inside
    /// `files`: `modelPath` picks an `.onnx` key from `files` and
    /// `voiceSize` sums `files`, so two extra `.onnx` entries there
    /// would corrupt both.
    let split: VoiceSplit?
    /// The name shown in the voice list in place of `name` + `quality`,
    /// from the catalog's `display_name` field (e.g. a pack of several
    /// voices named as a pack). Optional: most entries have none.
    let displayName: String?
    /// The speakers inside a multi-speaker model (catalog field
    /// `speaker_id_map`, speaker key -> id). Each one is installed as
    /// its own system voice. Optional and, like `variants`, excluded
    /// from Equatable and Hashable.
    let speakers: [String: Int]?
    /// Readable labels for speakers, keyed like `speakers` (catalog
    /// field `speaker_names`). A speaker without one shows its key.
    let speakerNames: [String: String]?
    /// Short pack name added to each speaker's system voice name
    /// (catalog field `pack_name`), e.g. "Prudence (Semaine)".
    let packName: String?
    /// Name of the group this voice is listed under in place of its
    /// language (catalog field `language_group`), for a pack whose
    /// voices span several language variants.
    let languageGroup: String?
    /// System language per speaker key, BCP 47 (catalog field
    /// `speaker_languages`).
    let speakerLanguages: [String: String]?
    /// Extra description per speaker key, shown after its name in the
    /// app's lists only (catalog field `speaker_details`).
    let speakerDetails: [String: String]?
    /// System language of a one-voice model (catalog field
    /// `system_language`, BCP 47), when the speaker's accent is not the
    /// language the model is filed under.
    let systemLanguage: String?
    /// Where to download a file from when it is not on the catalog's
    /// usual host: catalog path -> full address (catalog field
    /// `file_urls`). Used for voices published elsewhere.
    let fileURLs: [String: String]?
    /// A sample to play before download, when the voice has no
    /// `sample.mp3` beside its model (catalog field `sample_url`).
    let sampleURL: String?
    /// Marks a voice the catalog recommends (field `recommended`): its
    /// title says so and it is listed first in its language. Shown in
    /// the app only - system voice names are unaffected.
    let recommended: Bool?
    /// Level correction in decibels so voices play at a similar
    /// loudness (catalog field `gain_db`), applied by the speech
    /// extension. Measured by Scripts/measure_levels.py.
    let gainDb: Double?
    /// Level correction per speaker key (catalog field `speaker_gains`).
    let speakerGains: [String: Double]?
    /// Pace correction (catalog field `speed`): 1.1 speaks 10% faster
    /// than asked. Applied by the speech extension.
    let speed: Double?
    /// Livelier or steadier pitch and timing than the model's own
    /// setting (catalog fields `intonation`, `rhythm`): 1.15 a little
    /// more, 0.85 a little less. Applied by the speech extension.
    let intonation: Double?
    let rhythm: Double?
    /// Further languages (BCP 47) a one-voice model is listed under,
    /// beside its own (catalog field `also_languages`).
    let alsoLanguages: [String]?

    /// Builds a voice without decoding a catalog entry. Used for
    /// installed-only voices, which have a model config but no
    /// catalog row. This does not replace the synthesized
    /// `init(from:)`: catalog entries still decode as before.
    init(key: String,
         name: String,
         quality: String,
         language: PiperAppUtils.Language,
         files: [String: VoiceFile],
         license: String? = nil,
         modelLicense: String? = nil,
         trainingData: TrainingData? = nil,
         variants: [String: VoiceVariant]? = nil,
         split: VoiceSplit? = nil,
         displayName: String? = nil,
         speakers: [String: Int]? = nil,
         speakerNames: [String: String]? = nil,
         packName: String? = nil,
         languageGroup: String? = nil,
         speakerLanguages: [String: String]? = nil,
         speakerDetails: [String: String]? = nil,
         systemLanguage: String? = nil,
         fileURLs: [String: String]? = nil,
         sampleURL: String? = nil,
         recommended: Bool? = nil,
         gainDb: Double? = nil,
         speakerGains: [String: Double]? = nil,
         speed: Double? = nil,
         intonation: Double? = nil,
         rhythm: Double? = nil,
         alsoLanguages: [String]? = nil) {
        self.key = key
        self.name = name
        self.quality = quality
        self.language = language
        self.files = files
        self.license = license
        self.modelLicense = modelLicense
        self.trainingData = trainingData
        self.variants = variants
        self.split = split
        self.displayName = displayName
        self.speakers = speakers
        self.speakerNames = speakerNames
        self.packName = packName
        self.languageGroup = languageGroup
        self.speakerLanguages = speakerLanguages
        self.speakerDetails = speakerDetails
        self.systemLanguage = systemLanguage
        self.fileURLs = fileURLs
        self.sampleURL = sampleURL
        self.recommended = recommended
        self.gainDb = gainDb
        self.speakerGains = speakerGains
        self.speed = speed
        self.intonation = intonation
        self.rhythm = rhythm
        self.alsoLanguages = alsoLanguages
    }

    struct VoiceVariant: Decodable {
        let model: String
        let sizeBytes: Int

        enum CodingKeys: String, CodingKey {
            case model
            case sizeBytes = "size_bytes"
        }
    }

    enum CodingKeys: String, CodingKey {
        case key
        case name
        case quality
        case language
        case files
        case license
        case modelLicense = "model_license"
        case trainingData = "training_data"
        case variants
        case split
        case displayName = "display_name"
        case speakers = "speaker_id_map"
        case speakerNames = "speaker_names"
        case packName = "pack_name"
        case languageGroup = "language_group"
        case speakerLanguages = "speaker_languages"
        case speakerDetails = "speaker_details"
        case systemLanguage = "system_language"
        case fileURLs = "file_urls"
        case sampleURL = "sample_url"
        case recommended
        case gainDb = "gain_db"
        case speakerGains = "speaker_gains"
        case speed
        case intonation
        case rhythm
        case alsoLanguages = "also_languages"
    }

    var isRecommended: Bool {
        recommended ?? false
    }

    /// The names this voice's system voices should carry, stored with
    /// the install. Nil when the catalog gives none, so the names from
    /// the model config are used. A one-voice model takes its
    /// `display_name`; a pack names its speakers instead.
    var systemLabels: VoiceLabels? {
        let isPack = (speakers?.count ?? 0) > 1
        let labels = VoiceLabels(name: isPack ? nil : displayName,
                                 pack: isPack ? packName : nil,
                                 speakers: isPack ? speakerNames : nil,
                                 speakerLanguages: isPack ? speakerLanguages : nil,
                                 group: languageGroup,
                                 language: isPack ? nil : systemLanguage,
                                 gainDb: gainDb,
                                 speakerGains: isPack ? speakerGains : nil,
                                 speed: speed,
                                 intonation: intonation,
                                 rhythm: rhythm)
        return labels.isEmpty ? nil : labels
    }

    /// The name shown for this voice in lists.
    var title: String {
        let title = displayName ?? (name.voiceDisplayName + " " + quality)
        return isRecommended ? title + " (Recommended)" : title
    }

    /// The voices inside a multi-speaker model, in speaker-id order,
    /// labelled for display. Empty for an ordinary one-voice model.
    var speakerLabels: [String] {
        speakerLabels(inLanguage: nil)
    }

    /// The same, narrowed to the speakers registered under one
    /// language variant ("en_AU") when the pack spans several and has
    /// any there; otherwise every speaker.
    func speakerLabels(inLanguage languageCode: String?) -> [String] {
        guard let speakers, speakers.count > 1 else {
            return []
        }
        var keys = speakers.sorted { $0.value < $1.value }.map(\.key)
        if let languageCode, let speakerLanguages {
            let matching = keys.filter { key in
                speakerLanguages[key].map(Self.groupCode) == languageCode
            }
            if !matching.isEmpty {
                keys = matching
            }
        }
        return keys.map { key in
            let name = speakerNames?[key] ?? key.voiceDisplayName
            guard let detail = speakerDetails?[key], !detail.isEmpty else {
                return name
            }
            return "\(name) · \(detail)"
        }
    }

    /// Number of voices inside a multi-speaker model (0 for an
    /// ordinary one-voice model).
    var speakerCount: Int {
        guard let speakers, speakers.count > 1 else {
            return 0
        }
        return speakers.count
    }

    /// The language groups this voice is also listed under, besides
    /// its own: one per language variant its speakers are registered
    /// under, so a pack of mixed accents can be found from each, and
    /// any the catalog names for it (`also_languages`).
    var additionalLanguageGroups: Set<String> {
        Set(((speakerLanguages ?? [:]).values + (alsoLanguages ?? [])).map(Self.groupCode))
    }

    /// "en-AU" -> "en_AU": the form the catalog's language groups use.
    private static func groupCode(_ language: String) -> String {
        language.replacingOccurrences(of: "-", with: "_")
    }

    /// The INT8 build of this voice, when the catalog offers one.
    var compactVariant: VoiceVariant? {
        variants?["int8"]
    }

    /// Whether downloads and sizes currently follow the Compact
    /// setting for this voice: the setting is on and a variant exists.
    private var compactSelected: Bool {
        ModelFormat.current == .compact && compactVariant != nil
    }

    /// The split build downloads and sizes currently follow for this
    /// voice, if any: the Streaming voices setting is on and the
    /// catalog offers a split build. The setting gates downloads
    /// only - an installed split voice keeps streaming whatever the
    /// setting says.
    var selectedSplit: VoiceSplit? {
        StreamingVoices.isEnabled ? split : nil
    }

    var voiceSize: Int {
        if let split = selectedSplit {
            // Split downloads fetch the encoder+decoder parts instead
            // of the full model: the displayed size is the pair plus
            // the config file every layout shares.
            let configSize = jsonPath.flatMap { files[$0]?.size_bytes } ?? 0
            return split.encoder.sizeBytes + split.decoder.sizeBytes + configSize
        }
        let total = files.values.reduce(into: 0) { $0 += $1.size_bytes }
        if compactSelected,
           let variant = compactVariant,
           let modelPath = Array(files.keys).model,
           let modelFile = files[modelPath] {
            return total - modelFile.size_bytes + variant.sizeBytes
        }
        return total
    }
    var voiceSizeString: String {
        ByteCountFormatter.string(fromByteCount: Int64(voiceSize), countStyle: .binary)
    }
    /// The catalog path of the full model file. For split entries
    /// this stays the standard model path (the parts live next to it
    /// and installs derive the anchor from it), but it is not a
    /// download target then: the loader fetches `split`'s parts.
    var modelPath: String? {
        if compactSelected, let variant = compactVariant {
            return variant.model
        }
        return Array(files.keys).model
    }
    var jsonPath: String? {
        Array(files.keys).json
    }
    /// The catalog's standard (FP16) model file entry, whatever the
    /// current format setting selects for download: update detection
    /// always compares against the builds the catalog describes.
    var catalogModelFile: VoiceFile? {
        guard let modelPath = Array(files.keys).model else {
            return nil
        }
        return files[modelPath]
    }
    /// The catalog's config file entry (shared by every format).
    var catalogJSONFile: VoiceFile? {
        guard let jsonPath else {
            return nil
        }
        return files[jsonPath]
    }
}

extension Voice: Equatable {
    static func == (lhs: Voice, rhs: Voice) -> Bool {
        lhs.key == rhs.key &&
        lhs.name == rhs.name &&
        lhs.quality == rhs.quality &&
        lhs.language == rhs.language &&
        lhs.files == rhs.files
    }
}

extension Voice: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(name)
        hasher.combine(quality)
        hasher.combine(language)
        hasher.combine(files)
    }
}

extension Voice {
    static var unsupportedVoices: Set<String> = {
        return Set<String>([])
    }()
    var isSupported: Bool {
        return !Voice.unsupportedVoices.contains(name)
    }
}

/// Split (encoder/decoder) build of a voice, from the catalog's
/// top-level `split` field. File-scope like `VoiceFile`, so the
/// per-part key mapping does not nest inside `Voice`.
struct VoiceSplit: Decodable {
    let encoder: VoiceSplitPart
    let decoder: VoiceSplitPart
}

struct VoiceSplitPart: Decodable {
    let model: String
    let sizeBytes: Int
    /// Part digest for download verification and update detection,
    /// in the same format as `VoiceFile.md5Digest`.
    let md5Digest: String?

    enum CodingKeys: String, CodingKey {
        case model
        case sizeBytes = "size_bytes"
        case md5Digest = "md5_digest"
    }
}
