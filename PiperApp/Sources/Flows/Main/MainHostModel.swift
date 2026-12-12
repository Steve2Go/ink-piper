// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import AVFoundation
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Combine
import PiperAppUtils

class MainHostModel: @unchecked Sendable, ObservableObject {
    @Published var viewModel: MainViewModel
    let piper: PiperManager
    let loader: VoiceLoader
    var languages: [String: [Voice]] = [:]
    /// The last catalog loaded, kept so update checks can re-run
    /// when the installed set changes without refetching it.
    private var catalogVoices: [Voice] = []
    private var defaultsObserver: NSObjectProtocol?
    /// Keeps a download started from a link alive until it finishes.
    private var linkDownloader: VoiceItemHostModel?
    /// The app to return to once a requested voice is installed.
    private var pendingCallback: VoiceCallback?

    struct VoiceCallback {
        let voiceKey: String
        let url: URL
        /// The language the request came from ("en-AU"), used to pick
        /// which voice of a mixed-accent pack to report.
        let language: String?
    }

    init(piper: PiperManager,
         loader: VoiceLoader = AppManager.shared.loader) {
        self.piper = piper
        self.loader = loader
        viewModel = Self.makeViewModel(installed: piper.installedVoices)
        // Voice sizes follow the Model format and Streaming voices
        // settings; refresh the list when they change in Settings.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.objectWillChange.send()
        }
        connect()
        loadVoices()
        publishInstalledVoices()
    }

    // MARK: - InkReader

    /// InkReader lists this app's voices in its own picker. The two
    /// apps share InkReader's app group: this app keeps the catalog
    /// keys of its installed voices there, and InkReader leaves the
    /// voice a user asked for there when this app still had to be
    /// installed.
    private enum InkReaderShared {
        static let group = "group.com.srgim.inkreader"
        static let installedKeys = "inkVoicesInstalledKeys"
        static let pendingVoice = "inkVoicesPendingVoice"
        static var defaults: UserDefaults? { UserDefaults(suiteName: group) }
    }

    /// Writes the catalog keys of the installed voices where InkReader
    /// reads them, so it knows which voices still need downloading.
    func publishInstalledVoices() {
        let installed = piper.installedVoices
        var keys = Set(installed.compactMap(\.catalogKey))
        for voice in catalogVoices where VoiceItemHostModel.installedPaths(for: voice, in: installed) != nil {
            keys.insert(voice.key)
        }
        InkReaderShared.defaults?.set(keys.sorted(), forKey: InkReaderShared.installedKeys)
    }

    /// The voice InkReader asked for before this app was installed,
    /// if any. Reading it clears it.
    func takeRequestedVoiceKey() -> String? {
        guard let key = InkReaderShared.defaults?.string(forKey: InkReaderShared.pendingVoice) else {
            return nil
        }
        InkReaderShared.defaults?.removeObject(forKey: InkReaderShared.pendingVoice)
        return key
    }

    /// The language list to show for a requested voice: the one the
    /// link names when the voice is listed there, else the voice's own.
    func languageGroup(forVoiceKey key: String, preferring linkLanguage: String?) -> String? {
        guard let voice = catalogVoices.first(where: { $0.key == key }) else {
            return nil
        }
        if let linkLanguage,
           let group = languageGroup(forLinkValue: linkLanguage),
           languages[group]?.contains(where: { $0.key == key }) == true {
            return group
        }
        return voice.languageGroup ?? Self.canonicalLanguageCode(voice.language.code)
    }

    /// Where InkReader is told a voice it asked for has arrived.
    static let inkReaderCallback = URL(string: "inkreader-web://voice-installed")

    /// Starts downloading a catalog voice unless it is installed or
    /// already downloading. Rows show its progress as for any download.
    /// With a callback, the calling app is opened again once the voice
    /// is installed (straight away if it already is).
    func downloadIfNeeded(voiceKey key: String, callback: URL? = nil, language: String? = nil) {
        guard let voice = catalogVoices.first(where: { $0.key == key }) else {
            return
        }
        pendingCallback = callback.flatMap(Self.safeCallback).map {
            VoiceCallback(voiceKey: key, url: $0, language: language)
        }
        let downloader = VoiceItemHostModel(piper: piper, loader: loader, voice: voice, delegate: self)
        guard !downloader.isInstalled(voice) else {
            returnToCallerIfInstalled()
            return
        }
        linkDownloader = downloader
        downloader.download(voice: voice)
    }

    /// A callback may open another app, never a web page, a file or a
    /// system action such as a phone call.
    static func safeCallback(_ url: URL) -> URL? {
        let refused: Set<String> = ["http", "https", "file", "tel", "telprompt", "sms", "mailto",
                                    "facetime", "facetime-audio", "prefs", "app-settings", "inkvoices"]
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty, !refused.contains(scheme) else {
            return nil
        }
        return url
    }

    /// The system voice a requested catalog voice became: the voice
    /// itself, or for a pack the first speaker registered under the
    /// requested language (else its first speaker).
    static func systemIdentifier(for paths: FileManager.ModelPaths, language: String?) -> String? {
        guard let info = paths.info else {
            return nil
        }
        var speakerId = 0
        if info.numberOfSpeakers > 1 {
            let ordered = info.speakers.sorted { $0.value < $1.value }
            let wanted = language?.replacingOccurrences(of: "_", with: "-").lowercased()
            let match = ordered.first { key, _ in
                wanted != nil && paths.labels?.speakerLanguages?[key]?.lowercased() == wanted
            }
            speakerId = (match ?? ordered.first)?.value ?? 0
        }
        return SystemVoiceVisibility.systemIdentifier(for: info, speakerId: speakerId)
    }

    /// Once the requested voice is installed, opens the calling app
    /// with `voice=<catalog key>&id=<system voice identifier>` added
    /// to its callback. Waits briefly for the system to list the voice.
    /// On a Mac this app then closes.
    private func returnToCallerIfInstalled() {
        guard let callback = pendingCallback,
              let voice = catalogVoices.first(where: { $0.key == callback.voiceKey }),
              let paths = VoiceItemHostModel.installedPaths(for: voice, in: piper.installedVoices),
              let identifier = Self.systemIdentifier(for: paths, language: callback.language) else {
            return
        }
        pendingCallback = nil
        guard var components = URLComponents(url: callback.url, resolvingAgainstBaseURL: false) else {
            return
        }
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: "voice", value: callback.voiceKey),
            URLQueryItem(name: "id", value: identifier)
        ]
        guard let url = components.url else {
            return
        }
        Task { @MainActor in
            for _ in 0..<16 where AVSpeechSynthesisVoice(identifier: identifier) == nil {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
#if os(macOS)
            // On a Mac this app was only opened to fetch the voice: once
            // the caller is back in front, it closes.
            let opened = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { app, _ in
                    done.resume(returning: app != nil)
                }
            }
            guard opened else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            NSApp.terminate(nil)
#else
            let opened = await UIApplication.shared.open(url)
            // The iPad app on a Mac cannot quit itself; closing its window
            // is the nearest thing.
            guard opened, ProcessInfo.processInfo.isiOSAppOnMac else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            for scene in UIApplication.shared.connectedScenes {
                UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil, errorHandler: nil)
            }
#endif
        }
    }

    /// Model configs do not always use the catalog's language code:
    /// community configs ship codes like "en-gb-x-rp" where the catalog
    /// says "en_GB". Reduce a code to family + region so installed
    /// voices group under the same key the catalog uses.
    static func canonicalLanguageCode(_ code: String) -> String {
        let components = code.split(whereSeparator: { $0 == "_" || $0 == "-" }).map(String.init)
        guard let family = components.first?.lowercased() else {
            return code
        }
        guard components.count > 1 else {
            return family
        }
        return "\(family)_\(components[1].uppercased())"
    }

    /// The language list a link's `L` value points at, or nil when the
    /// catalog has none for it. Accepts a language tag ("en-GB",
    /// "en_gb"), "UK", a bare region of English ("AU" -> en_AU) or a
    /// bare language ("de" -> its first variant).
    func languageGroup(forLinkValue value: String) -> String? {
        Self.languageGroup(forLinkValue: value, groups: Set(languages.keys))
    }

    static func languageGroup(forLinkValue value: String, groups: Set<String>) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return nil
        }
        var family = trimmed.lowercased()
        if trimmed.uppercased() == "UK" {
            family = "en"
            if groups.contains("en_GB") {
                return "en_GB"
            }
        } else if trimmed.contains("-") || trimmed.contains("_") {
            let canonical = canonicalLanguageCode(trimmed)
            if groups.contains(canonical) {
                return canonical
            }
            family = canonical.split(separator: "_").first.map(String.init) ?? family
        } else if groups.contains("en_\(trimmed.uppercased())") {
            return "en_\(trimmed.uppercased())"
        }
        return groups.filter { $0 == family || $0.hasPrefix("\(family)_") }.sorted().first
    }

    /// The group an installed voice is listed under: the catalog's
    /// named group when it has one (stored with the install), else
    /// its language. Nil when the config has no parseable language.
    static func languageGroupKey(for model: FileManager.ModelPaths) -> String? {
        if let group = model.labels?.group {
            return group
        }
        return model.info.map { canonicalLanguageCode($0.language.code) }
    }

    private static func makeViewModel(installed: [FileManager.ModelPaths]) -> MainViewModel {
        let sorted = installed.sorted(by: { model1, model2 in
            return model1.modelTitle < model2.modelTitle
        })
        var byLanguage: [String: [FileManager.ModelPaths]] = [:]
        var ungrouped: [FileManager.ModelPaths] = []
        for model in sorted {
            if let key = languageGroupKey(for: model) {
                byLanguage[key, default: []].append(model)
            } else {
                ungrouped.append(model)
            }
        }
        let groups = byLanguage
            .map { MainViewModel.InstalledLanguage(code: $0.key, models: $0.value) }
            .sorted(by: { group1, group2 in
                return group1.code.localizedLanguageFromCode < group2.code.localizedLanguageFromCode
            })
        return MainViewModel(installedModels: sorted,
                             installedByLanguage: groups,
                             ungroupedInstalled: ungrouped)
    }

    /// When the voice list was last asked for.
    private var catalogRequestedAt = Date.distantPast

    /// Re-reads the voice list when the app comes back to the front,
    /// so a list that changed while the app sat in the background
    /// shows without quitting it. At most once a minute.
    func refreshCatalogIfStale() {
        guard Date().timeIntervalSince(catalogRequestedAt) > 60 else {
            return
        }
        loadVoices()
    }

    func loadVoices() {
        catalogRequestedAt = Date()
        Task {
            do {
                let voices = try await self.loader.loadVoices()
                self.catalogVoices = voices
                self.publishInstalledVoices()
                Self.syncSystemVoiceNames(with: voices)
                self.loader.checkForUpdates(voices: voices, installed: self.piper.installedVoices)
                var groups: [String: [Voice]] = [:]
                for voice in voices {
                    let primary = voice.languageGroup ?? Self.canonicalLanguageCode(voice.language.code)
                    // A pack of mixed accents is also listed under each
                    // language variant it has voices for.
                    for group in voice.additionalLanguageGroups.union([primary]) {
                        groups[group, default: []].append(voice)
                    }
                }
                self.languages = groups
                let codes = self.languages.keys
                    .sorted(by: { lang1, lang2 in
                        return lang1.localizedLanguageFromCode < lang2.localizedLanguageFromCode
                    })
                await MainActor.run {
                    self.updateCatalog(codes: codes, state: .loaded)
                }
            } catch {
                Log.error("Failed to load voices: \(error)")
                await MainActor.run {
                    self.updateCatalog(codes: [], state: .failed)
                }
            }
        }
    }

    /// Installed voices keep the catalog's names for their system
    /// voices. When the catalog renames something (or a voice was
    /// installed before it had names), store the new names and ask
    /// the system to re-read the voice list.
    private static func syncSystemVoiceNames(with voices: [Voice]) {
        var labelsByKey: [String: VoiceLabels] = [:]
        for voice in voices {
            labelsByKey[voice.key] = voice.systemLabels
        }
        let keys = Set(voices.map(\.key))
        if FileManager.ModelPaths.updateLabels(labelsByKey, catalogKeys: keys) {
            AVSpeechSynthesisProviderVoice.updateSpeechVoices()
        }
    }

    private func updateCatalog(codes: [String], state: MainViewModel.CatalogState) {
        var updated = viewModel
        updated.languageCodes = codes
        updated.catalogState = state
        viewModel = updated
    }

    /// Catalog voices of one language, without any installed-only
    /// rows. Kept separate from `voices(for:)` so the installed-only
    /// dedup below does not recurse through the merged list.
    func catalogVoices(for languageCode: String) -> [Voice] {
        return languages[languageCode]?
            .filter { voice in
                return voice.isSupported
            }
            .sorted(by: { voice1, voice2 in
                return voice1.name < voice2.name
            }) ?? []
    }

    /// The single list for one language: its catalog voices plus
    /// its installed-only voices, as synthetic `Voice` rows, sorted
    /// together by name (then quality, for voices sharing a name).
    /// The per-language view renders exactly this list, in one
    /// section, instead of a catalog section plus a separate
    /// installed-only section.
    func voices(for languageCode: String) -> [Voice] {
        return Self.mergedVoices(catalogVoices: catalogVoices(for: languageCode),
                                 installedOnly: installedOnlyModels(for: languageCode))
    }

    /// Merges catalog voices with already-deduped installed-only
    /// models, as a static helper so the merge and its sort order
    /// are testable without a `MainHostModel` instance.
    static func mergedVoices(catalogVoices: [Voice],
                             installedOnly: [FileManager.ModelPaths]) -> [Voice] {
        let installed = installedOnly.compactMap { model in
            model.info?.installedVoice(paths: model)
        }
        return (catalogVoices + installed).sorted(by: { voice1, voice2 in
            // Recommended voices are pinned to the top of their language.
            if voice1.isRecommended != voice2.isRecommended {
                return voice1.isRecommended
            }
            if voice1.name != voice2.name {
                return voice1.name < voice2.name
            }
            return voice1.quality < voice2.quality
        })
    }

    /// Maps an installed language group to the catalog key its voices
    /// list lives under: the canonical code when the catalog has it,
    /// else the catalog's only language with the same family (a config
    /// that ships just "uk" still finds "uk_UA").
    func resolvedLanguageCode(for code: String) -> String {
        Self.resolvedLanguageCode(for: code, catalogLanguageCodes: Set(languages.keys))
    }

    static func resolvedLanguageCode(for code: String,
                                     catalogLanguageCodes: Set<String>) -> String {
        // A named group ("English, various") is already a catalog key.
        if catalogLanguageCodes.contains(code) {
            return code
        }
        let canonical = canonicalLanguageCode(code)
        if catalogLanguageCodes.contains(canonical) {
            return canonical
        }
        let family = canonical.split(separator: "_").first.map(String.init) ?? canonical
        let matches = catalogLanguageCodes.filter { key in
            return key.split(separator: "_").first.map(String.init) == family
        }
        return matches.count == 1 ? matches.first ?? canonical : canonical
    }

    /// Installed voices of one language that have no catalog row.
    /// Since #68 the per-language list only renders catalog voices,
    /// so an imported voice (a config whose name is not a catalog
    /// entry) counted in Installed languages but had no row to tap.
    /// These are exactly the voices the per-language list must also
    /// render, as installed-only rows to their detail screen.
    /// Voices without a parseable language stay ungrouped on the
    /// main screen, as before, and are not repeated here.
    func installedOnlyModels(for languageCode: String) -> [FileManager.ModelPaths] {
        Self.installedOnlyModels(for: languageCode,
                                 installed: piper.installedVoices,
                                 catalogVoices: catalogVoices(for: languageCode),
                                 catalogLanguageCodes: Set(languages.keys))
    }

    static func installedOnlyModels(for languageCode: String,
                                    installed: [FileManager.ModelPaths],
                                    catalogVoices: [Voice],
                                    catalogLanguageCodes: Set<String>) -> [FileManager.ModelPaths] {
        let matched = Set(catalogVoices.compactMap { voice in
            VoiceItemHostModel.installedPaths(for: voice, in: installed)
        })
        return installed.filter { model in
            guard let code = languageGroupKey(for: model) else {
                return false
            }
            guard resolvedLanguageCode(for: code,
                                       catalogLanguageCodes: catalogLanguageCodes) == languageCode else {
                return false
            }
            return !matched.contains(model)
        }.sorted(by: { model1, model2 in
            return model1.modelTitle < model2.modelTitle
        })
    }

    func installedPaths(for voice: Voice) -> FileManager.ModelPaths? {
        VoiceItemHostModel.installedPaths(for: voice, in: piper.installedVoices)
    }

    func searchResults(for query: String) -> [Voice] {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let foldedQuery = query.folding(options: options, locale: .current)
        guard !foldedQuery.isEmpty else {
            return []
        }
        // The whole catalog, not the language groups: a voice listed
        // under several groups must appear once.
        return catalogVoices
            .filter { voice in
                return voice.isSupported
            }
            .filter { voice in
                if voice.name.folding(options: options, locale: .current).contains(foldedQuery) {
                    return true
                }
                let language = voice.language
                let candidates = [language.code,
                                  language.family,
                                  language.country,
                                  language.language,
                                  language.nameEnglish,
                                  language.nameNative,
                                  language.countryEnglish,
                                  language.code.localizedLanguageFromCode].compactMap { $0 }
                return candidates.contains { candidate in
                    return candidate.folding(options: options, locale: .current).contains(foldedQuery)
                }
            }
            .sorted(by: { voice1, voice2 in
                let language1 = voice1.language.code.localizedLanguageFromCode
                let language2 = voice2.language.code.localizedLanguageFromCode
                if language1 != language2 {
                    return language1 < language2
                }
                return voice1.name < voice2.name
            })
    }

    func connect() {
        Task {
#if DEBUG
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                Log.error("Error happened during waiting: \(error)")
            }
#endif
            await self.piper.audioUnit.connect()
        }
    }

    func selected(files: [URL]) {
        if files.count != 2 {
            Log.error("Wrong number of files selected: \(files.count)")
            return
        }

        let model = files.model
        let modelJSON = files.json

        guard let paths = FileManager.ModelPaths(model: model, json: modelJSON) else {
            Log.error("Failed to find model or model JSON file")
            return
        }

        Task { [weak self] in
            defer {
                paths.model.stopAccessingSecurityScopedResource()
                paths.json.stopAccessingSecurityScopedResource()
            }

            if paths.model.startAccessingSecurityScopedResource() != true {
                Log.error("Failed to access model")
                return
            }

            if paths.json.startAccessingSecurityScopedResource() != true {
                Log.error("Failed to access JSON")
                return
            }

            if (try? ModelInfo.create(from: paths.json)) == nil {
                Log.error("Failed to create ModelInfo from modelJSON")
                return
            }

            guard let self else {
                return
            }

            await self.piper.install(paths: paths)
            self.modelDidChange()
        }
    }
}

extension MainHostModel: ModelChangeDelegate {
    func modelDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.publishInstalledVoices()
            self.returnToCallerIfInstalled()
            var updated = Self.makeViewModel(installed: self.piper.installedVoices)
            updated.languageCodes = self.viewModel.languageCodes
            updated.catalogState = self.viewModel.catalogState
            self.viewModel = updated
            // An install or uninstall (an update is both) changes
            // which installed voices are stale.
            self.loader.checkForUpdates(voices: self.catalogVoices,
                                        installed: self.piper.installedVoices)
        }
    }
}
