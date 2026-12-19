import Foundation

/// Extra silence at punctuation.
///
/// The voices make their own pauses very short (measured: about 0.1 s at a
/// comma, 0.2 s at a full stop), and sentences are synthesized one after
/// another with nothing between them. This adds a fixed amount on top of
/// whatever the voice produced, scaled with the speaking speed.
public enum PiperPauses {

    public enum Kind: Int, Comparable {
        case clause = 1
        case sentence = 2

        public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }

        /// Seconds added at normal speed.
        public var seconds: Double {
            switch self {
            case .clause: return PiperPauses.clauseSeconds
            case .sentence: return PiperPauses.sentenceSeconds
            }
        }
    }

    /// Added at a comma, semicolon, colon or dash.
    public static var clauseSeconds: Double = 0.12
    /// Added at a full stop, question mark, exclamation mark or ellipsis.
    public static var sentenceSeconds: Double = 0.30

    private static let clauseMarks: Set<UInt32> = Set(",;:—–،؛，、；：".unicodeScalars.map(\.value))
    private static let sentenceMarks: Set<UInt32> = Set(".!?…؟。！？".unicodeScalars.map(\.value))
    /// Closing marks that may follow the punctuation that ends a text.
    private static let closers: Set<UInt32> = Set("\"'’”»)]}›".unicodeScalars.map(\.value))

    /// The pause a punctuation phoneme calls for; nil for a speech sound.
    public static func kind(ofPhoneme codepoint: UInt32) -> Kind? {
        if sentenceMarks.contains(codepoint) { return .sentence }
        if clauseMarks.contains(codepoint) { return .clause }
        return nil
    }

    /// The pause the end of a text calls for, from its last punctuation
    /// mark (closing quotes and brackets are looked past). Nil when it ends
    /// in a word: the text may carry on in the next piece.
    public static func kind(endingText text: String) -> Kind? {
        for scalar in text.unicodeScalars.reversed() {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            if closers.contains(scalar.value) { continue }
            return kind(ofPhoneme: scalar.value)
        }
        return nil
    }

    /// Splits a sentence into clauses at commas, semicolons, colons,
    /// dashes and ellipses, for a voice that reports no timings: each
    /// clause is then spoken as its own piece with the pause after it.
    /// The clauses are exact stretches of the sentence, in order.
    ///
    /// A mark only splits when it is followed by a space ("1,000" and
    /// "10:30" stay whole) and both sides keep at least `minWords` words:
    /// a single word spoken on its own sounds clipped. An ellipsis
    /// splits with one word either side.
    public static func clauses(of sentence: String, minWords: Int = 2) -> [String] {
        func wordCount(_ text: Substring) -> Int {
            text.split(whereSeparator: { $0.isWhitespace }).count
        }
        func isMark(_ scalar: UInt32) -> Bool {
            clauseMarks.contains(scalar) || sentenceMarks.contains(scalar) || closers.contains(scalar)
        }

        var pieces: [String] = []
        var start = sentence.startIndex
        var index = start
        let end = sentence.endIndex
        while index < end {
            let character = sentence[index]
            guard let first = character.unicodeScalars.first?.value else { break }
            var next = sentence.index(after: index)
            let isDot = character == "."
            let isEllipsis = character == "…"
                || (isDot && next < end && sentence[next] == ".")
            guard clauseMarks.contains(first) || isEllipsis else {
                index = next
                continue
            }
            // Take the rest of the punctuation with it: "...", ",”".
            while next < end, let value = sentence[next].unicodeScalars.first?.value, isMark(value) {
                next = sentence.index(after: next)
            }
            if next < end, sentence[next].isWhitespace {
                let head = sentence[start..<next]
                let tail = sentence[next..<end]
                // An ellipsis is a pause the writer asked for: one word
                // either side is enough.
                let needed = isEllipsis ? 1 : minWords
                if wordCount(head) >= needed, wordCount(tail) >= needed {
                    pieces.append(head.trimmingCharacters(in: .whitespacesAndNewlines))
                    start = next
                }
            }
            index = next
        }
        let rest = sentence[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { pieces.append(rest) }
        return pieces
    }

    /// The speed scale for pauses, from Piper's length scale (1 is normal,
    /// 0.5 is double speed). Kept within bounds so a pause never vanishes
    /// at high speed nor drags at low speed.
    public static func scale(forLengthScale lengthScale: Float) -> Double {
        Double(min(max(lengthScale, 0.4), 1.5))
    }

    public static func sampleCount(for kind: Kind, sampleRate: Int, scale: Double) -> Int {
        max(0, Int(kind.seconds * scale * Double(sampleRate)))
    }

    /// Silence to put into a piece of audio: `length` samples at `offset`
    /// (counted in the audio as the voice produced it).
    public struct Insertion: Equatable {
        public let offset: Int
        public let length: Int

        public init(offset: Int, length: Int) {
            self.offset = offset
            self.length = length
        }
    }

    /// Plans the silences for one piece of audio from its phoneme timings.
    ///
    /// Each run of punctuation phonemes gets one silence, in the middle of
    /// the time the voice gave that run (the quietest point). The returned
    /// groups are the same phonemes with the added time counted in, so
    /// word timings made from them stay in step with the audio.
    public static func plan(
        groups: [PiperAlignmentParser.PhonemeGroup],
        sampleRate: Int,
        scale: Double
    ) -> (insertions: [Insertion], groups: [PiperAlignmentParser.PhonemeGroup]) {
        var insertions: [Insertion] = []
        var adjusted: [PiperAlignmentParser.PhonemeGroup] = []
        adjusted.reserveCapacity(groups.count)
        var shift = 0
        var index = 0

        func append(_ group: PiperAlignmentParser.PhonemeGroup, extra: Int) {
            var alignments = group.alignments
            if extra > 0 {
                if alignments.isEmpty {
                    alignments = [extra]
                } else {
                    alignments[alignments.count - 1] += extra
                }
            }
            adjusted.append(PiperAlignmentParser.PhonemeGroup(
                phoneme: group.phoneme,
                codepoints: group.codepoints,
                ids: group.ids,
                alignments: alignments,
                sampleCount: group.sampleCount + extra,
                cumulativeOffsetBefore: group.cumulativeOffsetBefore + shift,
                isSpecial: group.isSpecial
            ))
            shift += extra
        }

        while index < groups.count {
            let group = groups[index]
            guard !group.isSpecial, var kind = kind(ofPhoneme: group.phoneme) else {
                append(group, extra: 0)
                index += 1
                continue
            }
            // A run of punctuation ("...", "?!") is one pause.
            var end = index + 1
            while end < groups.count, !groups[end].isSpecial,
                  let next = self.kind(ofPhoneme: groups[end].phoneme) {
                kind = max(kind, next)
                end += 1
            }
            let length = sampleCount(for: kind, sampleRate: sampleRate, scale: scale)
            let runStart = group.cumulativeOffsetBefore
            let runEnd = groups[end - 1].cumulativeOffsetAfter
            if length > 0 {
                insertions.append(Insertion(offset: runStart + (runEnd - runStart) / 2, length: length))
            }
            append(group, extra: length)
            for rest in groups[(index + 1)..<end] {
                append(rest, extra: 0)
            }
            index = end
        }
        return (insertions, adjusted)
    }

    /// The samples with the silences put in. Offsets are counted from
    /// `base` (the position of `samples[0]` in the whole piece); insertions
    /// outside this stretch are left for another call. The audio is faded
    /// out and back in around each silence so the cut makes no click.
    public static func apply(
        _ insertions: [Insertion],
        to samples: UnsafeBufferPointer<Float>,
        base: Int,
        sampleRate: Int
    ) -> [Float]? {
        let count = samples.count
        let mine = insertions
            .filter { $0.length > 0 && $0.offset > base && $0.offset <= base + count }
            .sorted { $0.offset < $1.offset }
        guard !mine.isEmpty else { return nil }

        let fade = max(1, sampleRate / 250) // 4 ms
        var out: [Float] = []
        out.reserveCapacity(count + mine.reduce(0) { $0 + $1.length })
        var cursor = 0
        for insertion in mine {
            let cut = insertion.offset - base
            let segmentStart = out.count
            out.append(contentsOf: samples[cursor..<cut])
            // Fade out into the silence.
            let outLength = min(fade, out.count - segmentStart)
            for step in 0..<outLength {
                out[out.count - 1 - step] *= Float(step) / Float(fade)
            }
            out.append(contentsOf: repeatElement(0, count: insertion.length))
            // Fade back in after it.
            let inLength = min(fade, count - cut)
            let resume = out.count
            out.append(contentsOf: samples[cut..<(cut + inLength)])
            for step in 0..<inLength {
                out[resume + step] *= Float(step) / Float(fade)
            }
            cursor = cut + inLength
        }
        out.append(contentsOf: samples[cursor..<count])
        return out
    }
}
