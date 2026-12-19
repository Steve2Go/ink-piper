import Testing
@testable import piper_utils

@Suite("Pauses at punctuation")
struct PiperPausesTests {

    @Test("A sentence splits at commas and ellipses, in exact stretches")
    func clauses() {
        #expect(PiperPauses.clauses(of: "He put on his pants, picked up the plants, and waited... nothing.")
                == ["He put on his pants,", "picked up the plants,", "and waited...", "nothing."])
        #expect(PiperPauses.clauses(of: "Wait… what did you say?") == ["Wait…", "what did you say?"])
        #expect(PiperPauses.clauses(of: "One thing: do not stop.") == ["One thing:", "do not stop."])
        #expect(PiperPauses.clauses(of: "“Well then,” she said, “that is that.”")
                == ["“Well then,”", "she said,", "“that is that.”"])
    }

    @Test("Single words, numbers, times and abbreviations stay whole")
    func staysWhole() {
        #expect(PiperPauses.clauses(of: "Yes, sir.") == ["Yes, sir."])
        #expect(PiperPauses.clauses(of: "It cost 1,000 dollars at 10:30 today.") == ["It cost 1,000 dollars at 10:30 today."])
        #expect(PiperPauses.clauses(of: "Mr. Smith left.") == ["Mr. Smith left."])
        #expect(PiperPauses.clauses(of: "No punctuation here") == ["No punctuation here"])
    }

    @Test("The end of a text gives its pause, past closing quotes")
    func endingKind() {
        #expect(PiperPauses.kind(endingText: "Then he left.") == .sentence)
        #expect(PiperPauses.kind(endingText: "and waited...") == .sentence)
        #expect(PiperPauses.kind(endingText: "“Well then,” ") == .clause)
        #expect(PiperPauses.kind(endingText: "“Is that so?”") == .sentence)
        #expect(PiperPauses.kind(endingText: "carries on") == nil)
    }

    @Test("Pauses scale with speed, within bounds")
    func scale() {
        #expect(PiperPauses.scale(forLengthScale: 1) == 1)
        #expect(PiperPauses.scale(forLengthScale: 0.5) == 0.5)
        #expect(PiperPauses.scale(forLengthScale: 0.1) == Double(Float(0.4)))
        #expect(PiperPauses.scale(forLengthScale: 4) == 1.5)
    }

    private func group(_ scalar: Unicode.Scalar, id: Int32, samples: Int, before: Int) -> PiperAlignmentParser.PhonemeGroup {
        PiperAlignmentParser.PhonemeGroup(phoneme: scalar.value, codepoints: [scalar.value], ids: [id],
                                          alignments: [samples], sampleCount: samples,
                                          cumulativeOffsetBefore: before, isSpecial: id <= 2)
    }

    @Test("Timings: one silence per run of punctuation, later sounds moved on")
    func plan() {
        // ^ a , b . . $
        let groups = [
            group("^", id: 1, samples: 100, before: 0),
            group("a", id: 10, samples: 200, before: 100),
            group(",", id: 11, samples: 100, before: 300),
            group("b", id: 12, samples: 200, before: 400),
            group(".", id: 13, samples: 50, before: 600),
            group(".", id: 13, samples: 50, before: 650),
            group("$", id: 2, samples: 100, before: 700),
        ]
        let planned = PiperPauses.plan(groups: groups, sampleRate: 1000, scale: 1)
        let clause = Int(PiperPauses.clauseSeconds * 1000)
        let sentence = Int(PiperPauses.sentenceSeconds * 1000)
        #expect(planned.insertions == [
            PiperPauses.Insertion(offset: 350, length: clause),
            PiperPauses.Insertion(offset: 650, length: sentence),
        ])
        #expect(planned.groups.map(\.sampleCount) == [100, 200, 100 + clause, 200, 50 + sentence, 50, 100])
        #expect(planned.groups.map(\.cumulativeOffsetBefore)
                == [0, 100, 300, 400 + clause, 600 + clause, 650 + clause + sentence, 700 + clause + sentence])
        // Each sound still starts where the one before it ends.
        for (a, b) in zip(planned.groups, planned.groups.dropFirst()) {
            #expect(a.cumulativeOffsetAfter == b.cumulativeOffsetBefore)
        }
    }

    @Test("Silence goes into the audio at the planned place, across chunks")
    func apply() {
        let samples = [Float](repeating: 1, count: 1000)
        let insertions = [PiperPauses.Insertion(offset: 400, length: 50), PiperPauses.Insertion(offset: 1500, length: 70)]
        let first = samples.withUnsafeBufferPointer {
            PiperPauses.apply(insertions, to: $0, base: 0, sampleRate: 1000)
        }
        #expect(first?.count == 1050)
        #expect(first?[400..<450].allSatisfy { $0 == 0 } == true)
        #expect(first?[0] == 1)
        #expect(first?[1049] == 1)
        // The second chunk starts at sample 1000 of the piece.
        let second = samples.withUnsafeBufferPointer {
            PiperPauses.apply(insertions, to: $0, base: 1000, sampleRate: 1000)
        }
        #expect(second?.count == 1070)
        #expect(second?[500..<570].allSatisfy { $0 == 0 } == true)
        // Nothing to add: the chunk is passed on as it is.
        let none = samples.withUnsafeBufferPointer {
            PiperPauses.apply(insertions, to: $0, base: 5000, sampleRate: 1000)
        }
        #expect(none == nil)
    }
}
