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
    @State private var linkedLanguageCode: String?

    /// `inkvoices://open?L=en-GB` (or `L=UK`): show that language's voices.
    private func handleLink(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        guard let value = items?.first(where: { $0.name.uppercased() == "L" })?.value else {
            return
        }
        pendingLinkLanguage = value
        showLinkedLanguageIfReady()
    }

    private func showLinkedLanguageIfReady() {
        guard let value = pendingLinkLanguage,
              hostModel.viewModel.catalogState == .loaded else {
            return
        }
        pendingLinkLanguage = nil
        linkedLanguageCode = hostModel.languageGroup(forLinkValue: value)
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
                    installedContent
                    catalogContent
                }
            }
            .toolbar {
                ToolbarItem( placement: .navigation) {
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
                
                .backport.sharedToolBarBackgroundVisibility(.hidden)

            }
            //.navigationTitle("piper_app_name")
            .navigationDestination(isPresented: Binding(get: { linkedLanguageCode != nil },
                                                        set: { if !$0 { linkedLanguageCode = nil } })) {
                if let code = linkedLanguageCode {
                    LanguageVoicesView(hostModel: hostModel, languageCode: code)
                }
            }
            .onOpenURL { url in
                handleLink(url)
            }
            // A link that arrives before the catalog has loaded waits for it.
            .task(id: hostModel.viewModel.catalogState) {
                showLinkedLanguageIfReady()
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
            button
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
