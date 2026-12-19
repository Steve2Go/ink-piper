import Foundation
import piper_utils
import piper
import libespeak_ng

@objc public protocol PiperDelegate: AnyObject {
    func piperDidReceiveSamples(_ samples: UnsafePointer<Float>, withSize count: Int)
    func piperDidGenerateMarkers(_ markers: [PiperSpeechMarker])
}

// Swift-only extension – alignment callback is optional via default impl (keeps @objc compat)
public extension PiperDelegate {
    func piperDidReceiveAlignment(groups: [PiperAlignmentParser.PhonemeGroup]) {
        // default no-op; implementors can override for highlighting
    }
}

@objc public enum PiperStatus: Int {
    case created
    case rendering
    case completed
    case error
    case canceled
}

@objcMembers
public class Piper: NSObject {
    private var synthesizer: OpaquePointer?
    private let modelPath: String
    private let configPath: String
    private let espeakData: String
    private let dataDir: String?
    private let g2pwModelDir: String?
    private let openjtalkDictDir: String?

    private let dispatchQueue: DispatchQueue = {
        DispatchQueue(label: "\(Piper.self).main", qos: .userInteractive)
    }()
    private lazy var operationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        queue.underlyingQueue = self.dispatchQueue
        return queue
    }()
    public var memoryThresholdBytes: UInt64? = nil
    private var totalSSMLBytesGenerated = 0
    /// Whether this voice's model reports how long each sound lasts. Not
    /// known until it has spoken once.
    private var voiceReportsTimings: Bool?
    private let ssmlParser = SSMLParser()
    private var _status: PiperStatus = .created
    private let statusLock = NSLock()
    private var memoryPressureSource: DispatchSourceMemoryPressure?

    public weak var delegate: PiperDelegate?

    /// How much faster than asked this voice speaks: 1.1 is 10% faster
    /// at every requested rate. For a voice that is naturally slow.
    public var paceFactor: Float = 1
    /// How lively the pitch and how uneven the timing are, against the
    /// model's own settings: 1.15 a little more, 0.85 a little less.
    public var intonationFactor: Float = 1
    public var rhythmFactor: Float = 1

    public var status: PiperStatus {
        get {
            statusLock.lock()
            defer { statusLock.unlock() }
            return _status
        }
        set {
            statusLock.lock()
            defer { statusLock.unlock() }
            _status = newValue
        }
    }

    private static let espeakOnce: Void = {
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first!
        let root = URL(fileURLWithPath: documentsPath)
        let fm = FileManager.default
        let dataRoot = root.appendingPathComponent("espeak-ng-data")
        // If already installed, nothing to do
        if fm.fileExists(atPath: dataRoot.path) { return }

        // EspeakLib only searches bundleWithPath:@"espeak-ng_data.bundle" and mainBundle.
        // If those fail it throws NSException (bundleWithURL:nil). We must not call it in that case.
        let espeakLibWillFind: Bool = {
            if fm.fileExists(atPath: "espeak-ng_data.bundle") { return true }
            if Bundle.main.url(forResource: "espeak-ng_data", withExtension: "bundle") != nil { return true }
            return false
        }()

        guard espeakLibWillFind else {
            // Bundle may exist in test bundle / allBundles but EspeakLib wouldn't find it.
            // Skip calling it to avoid crash – Piper init will fail gracefully later if data needed,
            // or integration tests will have swizzled mainBundle to make the above true.
            return
        }

        // EspeakLib.ensureBundleInstalled can still throw NSException if its internal lookup fails
        // despite our check (race / swizzle timing). try? doesn't catch NSException, but the pre-check
        // above prevents the known nil-URL throw. If it still throws, the process would abort – we
        // accept that as a bug in EspeakLib, but our guard makes it extremely unlikely.
        _ = try? EspeakLib.ensureBundleInstalled(inRoot: root)
    }()

    private static func ensureEspeakLibDataInstalled() -> String {
        _ = espeakOnce
        return NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first!
    }

    /// Validates creation inputs before touching the native engine.
    /// Throws ``PiperError`` describing the first problem found.
    private static func validateCreationInputs(modelPath: String, configPath: String?) throws {
        if modelPath.isEmpty {
            throw PiperError(code: .modelPathMissing)
        }
        if !FileManager.default.fileExists(atPath: modelPath) {
            // Splits-only voices (issue #94): libpiper derives
            // <stem>.encoder.onnx / <stem>.decoder.onnx from the model
            // path and loads those instead, so the full model file may
            // be absent when both parts exist.
            let stem = (modelPath as NSString).deletingPathExtension
            let fm = FileManager.default
            if !fm.fileExists(atPath: stem + ".encoder.onnx") ||
                !fm.fileExists(atPath: stem + ".decoder.onnx") {
                throw PiperError(code: .modelFileMissing, path: modelPath)
            }
        }
        guard let configPath, !configPath.isEmpty else { return }
        if !FileManager.default.fileExists(atPath: configPath) {
            throw PiperError(code: .configFileMissing, path: configPath)
        }
        // Guard against empty config – piper C++ throws on empty config
        // (nlohmann::json parse_error) and would abort the process.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: configPath),
           let size = attrs[.size] as? UInt64, size == 0 {
            throw PiperError(code: .configFileInvalid, path: configPath)
        }
    }

    private static func makeSynthesizer(modelPath: String, configPath: String?, espeakData: String, dataDir: String? = nil, g2pwDir: String? = nil, openjtalkDir: String? = nil) throws -> OpaquePointer {
        try validateCreationInputs(modelPath: modelPath, configPath: configPath)

        var opts = piper_create_options()
        opts.struct_size = MemoryLayout<piper_create_options>.size
        opts.model_path = nil
        opts.config_path = nil
        opts.espeak_data_path = nil
        opts.g2pw_model_dir = nil
        opts.data_dir = nil
        opts.openjtalk_dict_dir = nil

        func withOptionalCString<T>(_ str: String?, _ body: (UnsafePointer<CChar>?) -> T) -> T {
            guard let s = str, !s.isEmpty else { return body(nil) }
            return s.withCString { body($0) }
        }

        let synthesizer = withOptionalCString(modelPath) { modelC in
            withOptionalCString(configPath) { configC in
                withOptionalCString(espeakData) { espeakC in
                    withOptionalCString(dataDir) { dataDirC in
                        withOptionalCString(g2pwDir) { g2pwC in
                            withOptionalCString(openjtalkDir) { openjtalkC in
                                var mutableOpts = opts
                                mutableOpts.model_path = modelC
                                mutableOpts.config_path = configC
                                mutableOpts.espeak_data_path = espeakC
                                mutableOpts.data_dir = dataDirC
                                mutableOpts.g2pw_model_dir = g2pwC
                                mutableOpts.openjtalk_dict_dir = openjtalkC
                                return piper_create_with_options(&mutableOpts)
                            }
                        }
                    }
                }
            }
        }
        guard let synthesizer else {
            throw PiperError(code: .engineCreationFailed, path: modelPath)
        }
        return synthesizer
    }

    private static func makeSynthesizer(options: PiperCreateOptions) throws -> OpaquePointer {
        // Early exit for missing model – avoid triggering espeak bundle installation (which can
        // throw NSException in test runners) when we already know we will fail.
        try validateCreationInputs(modelPath: options.modelPath, configPath: options.configPath)

        // Resolve espeak path via same logic as init – ensure bundled data if nil/empty
        let espeakPath: String
        if let p = options.espeakDataPath, !p.isEmpty {
            espeakPath = p
        } else {
            espeakPath = Piper.ensureEspeakLibDataInstalled()
        }
        let configPath = options.configPath?.isEmpty == false ? options.configPath : nil
        return try makeSynthesizer(modelPath: options.modelPath,
                                   configPath: configPath,
                                   espeakData: espeakPath,
                                   dataDir: options.dataDir,
                                   g2pwDir: options.g2pwModelDir,
                                   openjtalkDir: options.openjtalkDictDir)
    }

    func recreateSynthesizer() {
        dispatchPrecondition(condition: .onQueue(dispatchQueue))
        releaseSynthesizer()
        synthesizer = try? Self.makeSynthesizer(modelPath: modelPath,
                                                configPath: configPath.isEmpty ? nil : configPath,
                                                espeakData: espeakData,
                                                dataDir: dataDir,
                                                g2pwDir: g2pwModelDir,
                                                openjtalkDir: openjtalkDictDir)
    }
    
    private func releaseSynthesizer() {
        dispatchPrecondition(condition: .onQueue(dispatchQueue))

        guard let syn = synthesizer else { return }

        piper_free(syn)
        synthesizer = nil
    }

    public convenience init(modelPath: String, andConfigPath modelConfigPath: String) throws {
        try self.init(modelPath: modelPath,
                      configPath: modelConfigPath,
                      espeakNGData: "",
                      dataDir: nil,
                      g2pwModelDir: nil)
    }

    /// Designated initializer using options object – preferred path for piper_create_with_options migration.
    /// This is the ObjC-friendly entry point that mirrors piper_create_options versioning.
    /// Throws ``PiperError`` (bridged to `NSError` with domain `PiperError/domain`) on failure.
    /// In Objective-C this imports as `initWithOptions:error:`.
    @objc public init(options: PiperCreateOptions) throws {
        // Fail fast for missing model – avoids triggering espeak bundle installation (which can
        // throw NSException in test runners) when we know init will fail anyway.
        try Self.validateCreationInputs(modelPath: options.modelPath, configPath: options.configPath)

        let espeakResolved = options.espeakDataPath?.isEmpty == false ? options.espeakDataPath! : Piper.ensureEspeakLibDataInstalled()
        self.modelPath = options.modelPath
        self.configPath = options.configPath ?? ""
        self.espeakData = espeakResolved
        self.dataDir = options.dataDir
        self.g2pwModelDir = options.g2pwModelDir
        self.openjtalkDictDir = options.openjtalkDictDir
        super.init()
        self.operationQueue.name = "\(type(of: self))Queue"

        self.synthesizer = try Self.makeSynthesizer(options: options)
        self.status = .created
        setupMemoryPressureMonitoring()
    }

    public init(modelPath: String, configPath: String, espeakNGData: String, dataDir: String? = nil, g2pwModelDir: String? = nil, openjtalkDictDir: String? = nil) throws {
        // Fail fast for missing model – mirrors options path and avoids espeak bundle work when doomed
        try Self.validateCreationInputs(modelPath: modelPath, configPath: configPath.isEmpty ? nil : configPath)

        let opts = PiperCreateOptions(modelPath: modelPath,
                                      configPath: configPath.isEmpty ? nil : configPath,
                                      espeakDataPath: espeakNGData.isEmpty ? nil : espeakNGData,
                                      dataDir: dataDir,
                                      g2pwModelDir: g2pwModelDir,
                                      openjtalkDictDir: openjtalkDictDir)
        self.modelPath = modelPath
        self.configPath = configPath
        self.espeakData = espeakNGData.isEmpty ? Piper.ensureEspeakLibDataInstalled() : espeakNGData
        self.dataDir = dataDir
        self.g2pwModelDir = g2pwModelDir
        self.openjtalkDictDir = openjtalkDictDir
        super.init()
        self.operationQueue.name = "\(type(of: self))Queue"

        self.synthesizer = try Self.makeSynthesizer(options: opts)
        self.status = .created
        setupMemoryPressureMonitoring()
    }

    deinit {
        cancel()
        if let syn = synthesizer {
            piper_free(syn)
            synthesizer = nil
        }
        memoryPressureSource?.cancel()
    }

    public func completed() -> Bool {
        return status == .completed
    }

    public func cancel() {
        status = .canceled
        totalSSMLBytesGenerated = 0
        operationQueue.cancelAllOperations()
        // Don't block if we're already on the queue – avoids potential deadlock
        if OperationQueue.current != operationQueue {
            operationQueue.waitUntilAllOperationsAreFinished()
        }
    }

    // MARK: - Synthesis

    public func synthesize(_ text: String) {
        addClearBeforeStartingOperation()
        totalSSMLBytesGenerated = 0
        
        operationQueue.addOperation { [weak self] in
            guard let self = self else { return }
            let options = piper_default_synthesize_options(self.synthesizer)
            // Create a dummy SSMLNode to represent the plain text.
            // This unifies the synthesis pipeline for marker generation.
            let ssmlFragment = SSMLNode(text: text, lengthScale: options.length_scale, ssmlRange: NSRange(location: 0, length: (text as NSString).length))
            self.doSynthesize(text: text, options: options, ssmlFragment: ssmlFragment, onChunkReady: { chunk in
                self.delegate?.piperDidReceiveSamples(chunk.samples, withSize: Int(chunk.num_samples))
            }, onMarkers: { markers in
                if !markers.isEmpty {
                    self.delegate?.piperDidGenerateMarkers(markers)
                }
            })
        }
        addMarkAsCompleteOperation(nil)
    }

    public func synthesize(_ text: String, toFileAtPath path: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.synthesize(text, toFileAtPath: path) {
                continuation.resume()
            }
        }
    }

    public func synthesize(_ text: String, toFileAtPath path: String, completion: (() -> Void)? = nil) {
        addClearBeforeStartingOperation()
        
        operationQueue.addOperation { [weak self] in
            guard let self = self, let syn = self.synthesizer else { return }
            let options = piper_default_synthesize_options(syn)
            let pathURL = URL(fileURLWithPath: path)
            FileManager.default.createFile(atPath: path, contents: nil)
            guard let fileHandle = try? FileHandle(forWritingTo: pathURL) else { return }
            defer { try? fileHandle.close() }
            
            var isHeaderWritten = false
            self.doSynthesize(text: text, options: options, ssmlFragment: nil, onChunkReady: { chunk in
                self.writeWavChunk(to: fileHandle, chunk: chunk, isHeaderWritten: &isHeaderWritten)
            })
        }
        addMarkAsCompleteOperation(completion)
    }

    public func synthesizeSSML(_ ssml: String, speakerId: Int32) {
        addClearBeforeStartingOperation()
        totalSSMLBytesGenerated = 0
        
        operationQueue.addOperation { [weak self] in
            guard let self = self else { return }
            self.ssmlParser.parse(ssml: ssml) { [weak self] fragment in
                guard let self = self, self.status == .rendering else { return }
                autoreleasepool {
                    let options = self.getOptions(for: fragment, speakerId: speakerId)
                    self.doSynthesize(text: fragment.text, options: options, ssmlFragment: fragment, onChunkReady: { chunk in
                        self.delegate?.piperDidReceiveSamples(chunk.samples, withSize: Int(chunk.num_samples))
                    }, onMarkers: { markers in
                        if !markers.isEmpty {
                            self.delegate?.piperDidGenerateMarkers(markers)
                        }
                    })
                }
            }
        }
        
        addMarkAsCompleteOperation(nil)
    }

    public func synthesizeSSML(_ ssml: String, speakerId: Int32, toFileAtPath path: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.synthesizeSSML(ssml, speakerId: speakerId, toFileAtPath: path) {
                continuation.resume()
            }
        }
    }

    public func synthesizeSSML(_ ssml: String, speakerId: Int32, toFileAtPath path: String, completion: (() -> Void)? = nil) {
        addClearBeforeStartingOperation()
        
        operationQueue.addOperation { [weak self] in
            guard let self = self else { return }
            
            let pathURL = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(at: pathURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: path, contents: nil)
            
            guard let fileHandle = try? FileHandle(forWritingTo: pathURL) else { return }
            defer { try? fileHandle.close() }

            var isHeaderWritten = false
            self.parseAndSynthesizeSSML(ssml: ssml, speakerId: speakerId) { [weak self] chunk in
                self?.writeWavChunk(to: fileHandle, chunk: chunk, isHeaderWritten: &isHeaderWritten)
            }
        }
        
        addMarkAsCompleteOperation(completion)
    }
    
    public static var piperVersion: String? {
        return piper_version().map { String(cString: $0) }
    }

    // MARK: - Private

    func getMemoryUsage() -> UInt64? {
        return MemoryInfo.getMemoryUsage()
    }

    private func setupMemoryPressureMonitoring() {
        // This works in both the main app and app extensions.
        memoryPressureSource = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: dispatchQueue)
        memoryPressureSource?.setEventHandler { [weak self] in
            guard let self = self else { return }

            guard let event = self.memoryPressureSource?.data else {
                return
            }
            if event.contains(.critical) {
                self.releaseSynthesizer()
            } else if event.contains(.warning) {
                self.recreateSynthesizer()
            }
        }
        memoryPressureSource?.resume()
    }

    /// Piper's length scale (how long each sound lasts) for a speed
    /// multiplier: the inverse, within what the engine accepts. Nothing
    /// usable (zero, negative) is normal speed.
    internal static func lengthScale(forRate rate: Float) -> Float {
        rate > 0 ? max(0.1, min(1.0 / rate, 10.0)) : 1.0
    }

    private func getOptions(for fragment: SSMLNode, speakerId: Int32) -> piper_synthesize_options {
        var options = piper_default_synthesize_options(synthesizer)

        // The rate is a speed multiplier: 1 is normal, 0.5 half speed, 2
        // double. That is what a prosody rate of "50%" or "200%" means, and
        // what the system sends for the speed asked of it.
        //
        // Values under 1 used to be read as an AVSpeechUtterance rate (0 to 1,
        // with 0.5 as normal), so "90%" — a little slower — came out at
        // more than twice the normal speed.
        let lengthScale = Piper.lengthScale(forRate: fragment.lengthScale)

        options.length_scale = max(0.1, lengthScale / max(paceFactor, 0.1))
        // The defaults are the model's own (from its config).
        options.noise_scale *= min(max(intonationFactor, 0.5), 1.5)
        options.noise_w_scale *= min(max(rhythmFactor, 0.5), 1.5)
        options.speaker_id = speakerId

        return options
    }

    private func doSynthesize(text: String, options: piper_synthesize_options, ssmlFragment: SSMLNode? = nil, onChunkReady: (piper_audio_chunk) -> Void, onMarkers: (([PiperSpeechMarker]) -> Void)? = nil) {
        var sentences = Array(PiperSentencesExtractor.extract(from: text))
        var currentOptions = options
        // A voice that reports no timings cannot have a pause put inside
        // a sentence, so its sentences are spoken clause by clause.
        var splitsClauses = voiceReportsTimings == false
        if splitsClauses {
            sentences = sentences.flatMap { PiperPauses.clauses(of: $0) }
        }
        
        var searchStartIndex = text.startIndex

        var sentenceIndex = 0
        while sentenceIndex < sentences.count {
            let sentence = sentences[sentenceIndex]
            sentenceIndex += 1
            autoreleasepool {
                if let memoryThresholdBytes,
                   let memory = getMemoryUsage(),
                   memory > memoryThresholdBytes {
                    recreateSynthesizer()
                }
                
                if synthesizer == nil {
                    synthesizer = try? Self.makeSynthesizer(modelPath: modelPath,
                                                            configPath: configPath.isEmpty ? nil : configPath,
                                                            espeakData: espeakData,
                                                            dataDir: dataDir,
                                                            g2pwDir: g2pwModelDir,
                                                            openjtalkDir: openjtalkDictDir)
                }

                guard synthesizer != nil else {
                    status = .error
                    return
                }
                if status != .rendering { return }

                let nsRange: NSRange
                if let ssmlFragment, ssmlFragment.ssmlRange.location != NSNotFound {
                    if let sentenceRange = text.range(of: sentence, options: [], range: searchStartIndex..<text.endIndex) {
                        let locationInFragment = text.distance(from: text.startIndex, to: sentenceRange.lowerBound)
                        let length = text.distance(from: sentenceRange.lowerBound, to: sentenceRange.upperBound)
                        nsRange = NSRange(location: ssmlFragment.ssmlRange.location + locationInFragment, length: length)
                        searchStartIndex = sentenceRange.upperBound
                    } else {
                        nsRange = NSRange(location: NSNotFound, length: 0)
                    }
                } else {
                    nsRange = NSRange(location: NSNotFound, length: 0)
                }

                let sentenceStartByteOffset = self.totalSSMLBytesGenerated
                
                if piper_synthesize_start(synthesizer, sentence, &currentOptions) == PIPER_ERR_GENERIC {
                    // Sawyer 1.0.12 YouTube long post: one bad sentence (emoji/URL) aborted remaining 10+ sentences.
                    // Skip failed sentence instead of aborting entire long utterance.
                    // NOTE: inside autoreleasepool closure, `return` exits closure and for-loop proceeds to next sentence
                    return
                }
                
                var sentenceTotalBytes = 0
                var sentenceAlignmentGroups: [PiperAlignmentParser.PhonemeGroup] = []
                // Extra silence at punctuation (see PiperPauses). Offsets
                // count samples of this sentence as the voice produced
                // them; a voice that streams reports the whole sentence's
                // timings with its first chunk.
                var pauses: [PiperPauses.Insertion] = []
                var producedSamples = 0
                var sampleRate = 0
                let pauseScale = PiperPauses.scale(forLengthScale: currentOptions.length_scale)
                var chunk = piper_audio_chunk()
                var piperStatus = PIPER_OK
                repeat {
                    piperStatus = piper_synthesize_next(synthesizer, &chunk)
                    if piperStatus == PIPER_ERR_GENERIC {
                        // Skip this sentence's remainder, continue to next sentence for long utterance resilience
                        break
                    }
                    if status != .rendering { return }
                    if chunk.num_samples == 0 {
                        // Even if no samples, we may still have alignments for punctuation handling?
                        // Break but keep any previously collected groups
                        if chunk.num_alignments == 0 { break }
                    }
                    if chunk.sample_rate > 0 { sampleRate = Int(chunk.sample_rate) }

                    // ---- Alignment grouping (piper.h rule) ----
                    // Groups of repeated codepoints separated by 0 -> N ids & N alignments per phoneme
                    // BOS=1,PAD=0,EOS=2 are special and ignored for highlighting but kept for cumulative offset
                    if let phonemesPtr = chunk.phonemes, let idsPtr = chunk.phoneme_ids, let alignPtr = chunk.alignments,
                       chunk.num_phonemes > 0, chunk.num_phoneme_ids > 0, chunk.num_alignments > 0 {
                        let groups = PiperAlignmentParser.group(
                            phonemesPtr: phonemesPtr,
                            numPhonemes: Int(chunk.num_phonemes),
                            idsPtr: idsPtr,
                            numIds: Int(chunk.num_phoneme_ids),
                            alignmentsPtr: alignPtr,
                            numAlignments: Int(chunk.num_alignments)
                        )
                        if !groups.isEmpty {
                            let planned = PiperPauses.plan(groups: groups, sampleRate: sampleRate, scale: pauseScale)
                            pauses.append(contentsOf: planned.insertions.map {
                                PiperPauses.Insertion(offset: $0.offset + producedSamples, length: $0.length)
                            })
                            sentenceAlignmentGroups.append(contentsOf: planned.groups)
                            // Notify delegate incrementally (optional)
                            self.delegate?.piperDidReceiveAlignment(groups: planned.groups)
                        }
                    }

                    let chunkSamples = Int(chunk.num_samples)
                    var emittedSamples = chunkSamples
                    let withPauses: [Float]? = chunkSamples > 0 && !pauses.isEmpty && chunk.samples != nil
                        ? PiperPauses.apply(pauses,
                                            to: UnsafeBufferPointer(start: chunk.samples, count: chunkSamples),
                                            base: producedSamples,
                                            sampleRate: sampleRate)
                        : nil
                    if let withPauses {
                        emittedSamples = withPauses.count
                        withPauses.withUnsafeBufferPointer { buffer in
                            var padded = chunk
                            padded.samples = buffer.baseAddress
                            padded.num_samples = numericCast(buffer.count)
                            onChunkReady(padded)
                        }
                    } else {
                        onChunkReady(chunk)
                    }
                    producedSamples += chunkSamples

                    sentenceTotalBytes += emittedSamples * MemoryLayout<Float>.size
                } while piperStatus == PIPER_OK

                if voiceReportsTimings == nil, sentenceTotalBytes > 0 {
                    // Learned from the first sentence a voice speaks; the
                    // sentences still to come are split from here on.
                    voiceReportsTimings = !sentenceAlignmentGroups.isEmpty
                    if voiceReportsTimings == false, !splitsClauses {
                        splitsClauses = true
                        let rest = sentences[sentenceIndex...].flatMap { PiperPauses.clauses(of: $0) }
                        sentences.replaceSubrange(sentenceIndex..., with: rest)
                    }
                }

                // A voice that reports no timings gets its pause after each
                // piece, from the punctuation the piece ends in.
                var trailingBytes = 0
                if sentenceAlignmentGroups.isEmpty, sentenceTotalBytes > 0, sampleRate > 0,
                   status == .rendering,
                   let kind = PiperPauses.kind(endingText: sentence) {
                    let length = PiperPauses.sampleCount(for: kind, sampleRate: sampleRate, scale: pauseScale)
                    if length > 0 {
                        let silence = [Float](repeating: 0, count: length)
                        silence.withUnsafeBufferPointer { buffer in
                            var quiet = chunk
                            quiet.samples = buffer.baseAddress
                            quiet.num_samples = numericCast(buffer.count)
                            quiet.phonemes = nil
                            quiet.num_phonemes = 0
                            quiet.phoneme_ids = nil
                            quiet.num_phoneme_ids = 0
                            quiet.alignments = nil
                            quiet.num_alignments = 0
                            onChunkReady(quiet)
                        }
                        trailingBytes = length * MemoryLayout<Float>.size
                    }
                }

                self.totalSSMLBytesGenerated += sentenceTotalBytes
                
                if nsRange.location != NSNotFound, let onMarkers {
                    if !sentenceAlignmentGroups.isEmpty {
                        let markers = PiperSpeechMarker.generateMarkersWithAlignment(
                            for: sentence,
                            sentenceNSRange: nsRange,
                            startByteOffset: sentenceStartByteOffset,
                            groups: sentenceAlignmentGroups
                        )
                        onMarkers(markers)
                    } else {
                        let markers = PiperSpeechMarker.generateMarkers(for: sentence, sentenceNSRange: nsRange, startByteOffset: sentenceStartByteOffset, totalBytes: sentenceTotalBytes)
                        onMarkers(markers)
                    }
                }
                // After the markers: the fallback timing spreads the
                // words over the speech, not over the added silence.
                self.totalSSMLBytesGenerated += trailingBytes
            }
        }
    }

    private func parseAndSynthesizeSSML(ssml: String, speakerId: Int32, onChunkReady: @escaping (piper_audio_chunk) -> Void) {
        self.ssmlParser.parse(ssml: ssml) { [weak self] fragment in
            guard let self = self, self.status == .rendering else { return }
            autoreleasepool {
                let options = self.getOptions(for: fragment, speakerId: speakerId)
                self.doSynthesize(text: fragment.text, options: options, ssmlFragment: fragment, onChunkReady: onChunkReady)
            }
        }
    }
    
    private func writeWavChunk(to fileHandle: FileHandle, chunk: piper_audio_chunk, isHeaderWritten: inout Bool) {
        if !isHeaderWritten {
            try? self.writeWavHeader(to: fileHandle, sampleRate: Int32(chunk.sample_rate))
            isHeaderWritten = true
        }
        // Avoid Data copy – write directly from synthesizer's buffer
        let numBytes = Int(chunk.num_samples) * MemoryLayout<Float>.size
        if numBytes > 0, let samples = chunk.samples {
            // FileHandle.write(Data) copies; using raw fd avoids extra allocation
            _ = Darwin.write(fileHandle.fileDescriptor, samples, numBytes)
        }
    }

    private func addClearBeforeStartingOperation() {
        cancel()
        status = .rendering
    }

    private func addMarkAsCompleteOperation(_ completion: (() -> Void)?) {
        operationQueue.addOperation { [weak self] in
            guard let self = self else { return }
            self.statusLock.lock()
            if self._status == .rendering {
                self._status = .completed
            }
            self.statusLock.unlock()
            completion?()
        }
    }

    private func writeWavHeader(to fileHandle: FileHandle, sampleRate: Int32) throws {
        let unspecCount: UInt32 = 0x7ffff000
        var data = Data()
        
        func writeString(_ string: String) {
            data.append(contentsOf: string.utf8)
        }
        func writeValue<T>(_ value: T) {
            var val = value
            withUnsafeBytes(of: &val) { data.append(contentsOf: $0) }
        }
        
        writeString("RIFF")
        writeValue(unspecCount + 36)
        writeString("WAVE")
        writeString("fmt ")
        writeValue(UInt32(16))
        writeValue(UInt16(3)) // AudioFormat = 3 (IEEE float)
        writeValue(UInt16(1)) // NumChannels = 1 (mono)
        writeValue(UInt32(sampleRate))
        writeValue(UInt32(sampleRate * 4)) // ByteRate
        writeValue(UInt16(4)) // BlockAlign
        writeValue(UInt16(32)) // BitsPerSample
        writeString("data")
        writeValue(unspecCount)
        
        fileHandle.write(data)
    }
}
