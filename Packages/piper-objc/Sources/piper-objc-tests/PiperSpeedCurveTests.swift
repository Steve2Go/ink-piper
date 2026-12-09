import Foundation
import Testing
@testable import piper_objc
@testable import piper_utils

/// The rate a request carries is a speed multiplier (prosody "50%" = half
/// speed, "200%" = double). Values under 1 were once read as an
/// AVSpeechUtterance rate, which made every slower-than-normal speed fast.
@Suite("Piper Speed Tests")
struct PiperSpeedCurveTests {

    @Test("Normal speed is length 1")
    func testNormal() {
        #expect(Piper.lengthScale(forRate: 1.0) == 1.0)
    }

    @Test("Slower than normal is slower, never faster")
    func testSlowerIsSlower() {
        var previous: Float = 1.0
        for rate in stride(from: Float(0.95), through: 0.2, by: -0.05) {
            let length = Piper.lengthScale(forRate: rate)
            #expect(length > 1.0, "Rate \(rate) must speak slower than normal, length was \(length)")
            #expect(length > previous, "Rate \(rate) must be slower than the rate above it")
            previous = length
        }
        #expect(abs(Piper.lengthScale(forRate: 0.9) - 1.1111) < 0.001)
        #expect(abs(Piper.lengthScale(forRate: 0.5) - 2.0) < 0.001)
    }

    @Test("Faster than normal is the inverse")
    func testFaster() {
        #expect(abs(Piper.lengthScale(forRate: 1.5) - 0.6667) < 0.001)
        #expect(abs(Piper.lengthScale(forRate: 2.0) - 0.5) < 0.001)
    }

    @Test("Out of range values stay within what the engine accepts")
    func testLimits() {
        #expect(Piper.lengthScale(forRate: 0) == 1.0)
        #expect(Piper.lengthScale(forRate: -1) == 1.0)
        #expect(Piper.lengthScale(forRate: 100) == 0.1)
        #expect(Piper.lengthScale(forRate: 0.01) == 10.0)
    }

    @Test("A request's slower speed reaches the engine as slower")
    func testFromSSML() {
        var nodes: [SSMLNode] = []
        SSMLParser().parse(ssml: "<speak><prosody rate=\"80%\">Slow</prosody> plain</speak>") { nodes.append($0) }
        #expect(nodes.count == 2)
        #expect(abs(Piper.lengthScale(forRate: nodes[0].lengthScale) - 1.25) < 0.001)
        #expect(Piper.lengthScale(forRate: nodes[1].lengthScale) == 1.0)
    }

    @Test("Alignment markers monotonic with speed changes")
    func testAlignmentMonotonic() {
        // Simulate groups with cumulative offsets
        let groups = [
            PiperAlignmentParser.PhonemeGroup(phoneme: 100, codepoints: [100], ids: [10], alignments: [50], sampleCount: 50, cumulativeOffsetBefore: 0, isSpecial: false),
            PiperAlignmentParser.PhonemeGroup(phoneme: 101, codepoints: [101], ids: [11], alignments: [100], sampleCount: 100, cumulativeOffsetBefore: 50, isSpecial: false),
            PiperAlignmentParser.PhonemeGroup(phoneme: 102, codepoints: [102], ids: [12], alignments: [150], sampleCount: 150, cumulativeOffsetBefore: 150, isSpecial: false),
        ]
        let markers = PiperSpeechMarker.generateMarkersWithAlignment(
            for: "One two three",
            sentenceNSRange: NSRange(location: 0, length: 13),
            startByteOffset: 0,
            groups: groups
        )
        // Sentence marker + 3 word markers
        #expect(markers.count >= 3)
        // Byte offsets monotonic increasing
        for i in 1..<markers.count {
            let prev = markers[i-1].byteOffset
            let curr = markers[i].byteOffset
            #expect(curr >= prev)
        }
    }
}
