// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import SwiftUI
import PiperAppUtils
import SwiftUIBackports

struct MainView: View {

    @StateObject var hostModel: MainHostModel
    @State private var searchText = ""
    /// The `L` value of the link the app was opened with (from
    /// InkReader), kept until the catalog has loaded and it can be
    /// turned into a language list to show.
    @State private var pendingLinkLanguage: String?
    /// The voice a link asked for (`voice=en_GB-cori-medium`), or the one
    /// InkReader left a request for before this app was installed.
    @State private var pendingLinkVoice: String?
    /// Where to return once the requested voice is installed (`callback=`).
    @State private var pendingLinkCallback: URL?
    @State private var linkedLanguageCode: String?
    /// The requested voice, so its list scrolls to it while it downloads.
    @State private var linkedVoiceKey: String?
    @Environment(\.scenePhase) private var scenePhase

    /// `inkvoices://open?L=en-GB` (or `L=UK`): show that language's voices.
    /// With `voice=<catalog key>` as well: show that voice's list and
    /// start downloading it.
    private func handleLink(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let language = items.first(where: { $0.name.uppercased() == "L" })?.value
        let voice = items.first(where: { $0.name.lowercased() == "voice" })?.value
        guard language != nil || voice != nil else {
            return
        }
        pendingLinkLanguage = language
        pendingLinkVoice = voice
        pendingLinkCallback = items.first(where: { $0.name.lowercased() == "callback" })?.value
            .flatMap { URL(string: $0) }
        showLinkedLanguageIfReady()
    }

    /// A voice InkReader asked for before this app was installed is
    /// treated like a link to it, the first time the app is in front.
    private func takeRequestFromInkReader() {
        guard scenePhase == .active, let key = hostModel.takeRequestedVoiceKey() else {
            return
        }
        pendingLinkVoice = key
        pendingLinkCallback = MainHostModel.inkReaderCallback
        showLinkedLanguageIfReady()
    }

    private func showLinkedLanguageIfReady() {
        guard pendingLinkLanguage != nil || pendingLinkVoice != nil,
              hostModel.viewModel.catalogState == .loaded else {
            return
        }
        let language = pendingLinkLanguage
        let voice = pendingLinkVoice
        let callback = pendingLinkCallback
        pendingLinkLanguage = nil
        pendingLinkVoice = nil
        pendingLinkCallback = nil
        linkedVoiceKey = nil
        if let voice, let group = hostModel.languageGroup(forVoiceKey: voice, preferring: language) {
            linkedVoiceKey = voice
            linkedLanguageCode = group
            hostModel.downloadIfNeeded(voiceKey: voice, callback: callback, language: language)
        } else if let language {
            linkedLanguageCode = hostModel.languageGroup(forLinkValue: language)
        }
    }

    @ViewBuilder
    func toolBarButtonView(imageName: String,
                           accessibilityLabel: String,
                           @ViewBuilder destination: () -> some View) -> some View {
        NavigationLink(destination: {
            destination()
        }, label: {
            Image(systemName: imageName)
        })
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    func settingsButtonView() -> some View {
        toolBarButtonView(imageName: "gearshape",
                          accessibilityLabel: String(localized: "settings"),
                          destination: {
            SettingsView(hostModel: SettingsHostModel(piper: self.hostModel.piper,
                                                      modelChangeDelegate: self.hostModel))
        })
    }

    @ViewBuilder
    func helpButtonView() -> some View {
        toolBarButtonView(imageName: "questionmark.circle",
                          accessibilityLabel: String(localized: "app_help_title"),
                          destination: {
            HelpView()
        })
    }

    @ViewBuilder
    func helpItem(text: String,
                  icon: String) -> some View {
        HStack(alignment: .top) {
            let attributedText = (try? AttributedString(markdown: text)) ?? AttributedString(text)
            Image(systemName: icon)
                .accessibilityHidden(true)
            Text(attributedText)
                .font(.body)
        }
    }

    /// Sighted users see just the number on an installed-language row;
    /// VoiceOver keeps the full localized "Installed voices: N".
    private func installedAccessibilityLabel(for group: MainViewModel.InstalledLanguage) -> String {
        let count = String.localized("installed_count_format", arguments: [group.models.count])
        return "\(group.code.localizedLanguageFromCode), \(count)"
    }

    @ViewBuilder
    private var installedContent: some View {
        if !hostModel.viewModel.installedModels.isEmpty {
            Section("installed_languages") {
                ForEach(hostModel.viewModel.installedByLanguage, id: \.code) { group in
                    NavigationLink {
                        LanguageVoicesView(hostModel: hostModel,
                                           languageCode: hostModel.resolvedLanguageCode(for: group.code))
                    } label: {
                        HStack {
                            Text(group.code.localizedLanguageFromCode)
                                .font(.body)
                            Spacer()
                            Text("\(group.models.count)")
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(installedAccessibilityLabel(for: group)))
                    }
                }
                ForEach(hostModel.viewModel.ungroupedInstalled, id: \.info?.voiceId) { model in
                    NavigationLink {
                        VoiceView(hostModel: VoiceHostModel(piper: hostModel.piper,
                                                            modelPaths: model,
                                                            delegate: hostModel))
                    } label: {
                        Text(model.modelTitle)
                            .font(.body)
                    }
                }
            }
        } else {
            helpItem(text: String(localized: "no_voices_message"),
                     icon: "square.and.arrow.down")
        }
    }

    @ViewBuilder
    private var catalogContent: some View {
        switch hostModel.viewModel.catalogState {
        case .loading:
            Section {
                HStack {
                    ProgressView()
                    Text("loading_voices")
                        .font(.body)
                }
            }
        case .failed:
            Section {
                Text("catalog_load_failed")
                    .font(.body)
                Button("retry") {
                    hostModel.loadVoices()
                }
            }
        case .loaded:
            Section("all_languages") {
                ForEach(hostModel.viewModel.languageCodes, id: \.self) { code in
                    NavigationLink {
                        LanguageVoicesView(hostModel: hostModel, languageCode: code)
                    } label: {
                        Text(code.localizedLanguageFromCode)
                            .font(.body)
                    }
                }
            }
        }
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private var searchContent: some View {
        let results = hostModel.searchResults(for: searchText)
        if results.isEmpty {
            Section {
                Text("no_voices")
                    .font(.body)
            }
        } else {
            Section {
                ForEach(results, id: \.key) { voice in
                    VoiceRowView(hostModel: hostModel, voice: voice, showsLanguage: true)
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    searchContent
                } else {
                    SystemVoicesSection(importDestination: {
                        ImportVoiceHostModelView(hostModel: ImportVoiceHostModel(piper: hostModel.piper,
                                                                                 delegate: hostModel))
                    })
                    installedContent
                    catalogContent
                }
            }
            .modifier(AppTitleToolbar())
            //.navigationTitle("piper_app_name")
            .navigationDestination(isPresented: Binding(get: { linkedLanguageCode != nil },
                                                        set: { if !$0 { linkedLanguageCode = nil } })) {
                if let code = linkedLanguageCode {
                    LanguageVoicesView(hostModel: hostModel, languageCode: code, scrollToVoiceKey: linkedVoiceKey)
                }
            }
            .onOpenURL { url in
                handleLink(url)
            }
            // A link that arrives before the catalog has loaded waits for it.
            .task(id: hostModel.viewModel.catalogState) {
                showLinkedLanguageIfReady()
            }
            .task(id: scenePhase) {
                if scenePhase == .active {
                    hostModel.refreshCatalogIfStale()
                }
                takeRequestFromInkReader()
            }
            .searchable(text: $searchText, prompt: Text("search_voices"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    InkReaderButton()
                }
                ToolbarItem(placement: .primaryAction) {
                    helpButtonView()
                }
                ToolbarItem(placement: .primaryAction) {
                    settingsButtonView()
                }
            }
        }
    }
}

/// Toolbar button that switches back to InkReader, the app these
/// voices are installed for. InkReader answers the `inkreader-web`
/// URL scheme. The button is hidden unless InkReader has left its
/// marker in the app group the two apps share.
struct InkReaderButton: View {
    @Environment(\.openURL) private var openURL

    /// InkReader sets this in its shared group every time it starts.
    static var isInkReaderInstalled: Bool {
        UserDefaults(suiteName: "group.com.srgim.inkreader")?.bool(forKey: "inkReaderInstalled") ?? false
    }

    var body: some View {
        if Self.isInkReaderInstalled {
               // button
        }
    }

    private var button: some View {
        Button {
            if let url = URL(string: "inkreader-web://open") {
                openURL(url)
            }
        } label: {
            // Icon only, like the other toolbar buttons: a label with a
            // title makes the toolbar draw a wide text button.
            Image("ink.icon")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
        }
        .accessibilityLabel(Text(verbatim: "InkReader"))
    }
}

/// The app's name at the leading edge of the toolbar, without the shared glass
/// background on systems that draw one.
///
/// The system check is made here, around the whole toolbar, and not inside the
/// toolbar's own content: an availability check inside toolbar content fails
/// to link in release builds.
private struct AppTitleToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.toolbar {
                ToolbarItem(placement: .navigation) { title }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .navigation) { title }
            }
        }
    }

    private var title: some View {
        HStack {
            Image(systemName: "bookmark.fill")
                .renderingMode(.template)
                .foregroundStyle(.primary)
                .font(.headline)
            Text("piper_app_name")
                .font(.headline)
                .padding(.leading, -5)
        }
#if os(iOS)
        .frame(width: 190)
#endif
    }
}

/// Voices from outside this app's list: a way into the system's own voice
/// settings for the voices Apple supplies, and into the import screen for
/// Piper voices from elsewhere (the same screen Settings opens).
private struct SystemVoicesSection<ImportDestination: View>: View {
    @Environment(\.openURL) private var openURL
    @ViewBuilder let importDestination: () -> ImportDestination

    // On a Mac, System Settings opens straight at Spoken Content. That
    // includes the iPad build running on a Mac, which is how the app is
    // offered there. iPhone and iPad have no public link to that page, so
    // the link goes through Shortcuts, which opens it for us.
    private static var isOnMac: Bool {
#if os(macOS)
        true
#else
        ProcessInfo.processInfo.isiOSAppOnMac
#endif
    }

    private static var settingsLink: String {
        isOnMac
            ? "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?AX_SPOKEN_VOICE"
            : "shortcuts://x-callback-url/run-shortcut?name=DummyNoName"
                + "&x-error=prefs%3Aroot%3DACCESSIBILITY%26path%3DSPEECH_TITLE%2F"
    }

    private static var explanation: LocalizedStringKey {
        isOnMac ? "system_voices_explanation_mac" : "system_voices_explanation"
    }

    var body: some View {
        Section("system_voices") {
            Button {
                if let url = URL(string: Self.settingsLink) { openURL(url) }
            } label: {
                HStack {
                    Text("open_system_voices")
                        .font(.body)
                    Spacer()
                    Image(systemName: "arrow.up.forward.app")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            Text(Self.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)
            // The list's own row separator is the divider between the two.
            Text("third_party_voices_explanation")
                .font(.footnote)
                .foregroundStyle(.secondary)
            NavigationLink {
                importDestination()
            } label: {
                Text("import_voice_files")
                    .font(.body)
            }
        }
    }
}
