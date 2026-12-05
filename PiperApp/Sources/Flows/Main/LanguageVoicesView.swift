// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import SwiftUI
import PiperAppUtils

/// The voices of one language, pushed both from the "Languages"
/// list and from the "Installed languages" section of the main
/// screen - the same list either way.
///
/// `voices` is the merged list: catalog voices plus installed-only
/// voices as synthetic `Voice` rows, sorted together. Installed-only
/// voices (imported / own trained voices) therefore appear in the
/// same section as catalog voices, instead of a separate section,
/// and their rows navigate to the same detail screen.
struct LanguageVoicesView: View {

    @ObservedObject var hostModel: MainHostModel
    let languageCode: String
    /// A voice to bring into view when the list appears: the one a
    /// link asked for, so its download progress is visible.
    var scrollToVoiceKey: String?

    private var voices: [Voice] {
        hostModel.voices(for: languageCode)
    }

    var body: some View {
        ScrollViewReader { proxy in
            list
                .task(id: scrollToVoiceKey) {
                    guard let key = scrollToVoiceKey, voices.contains(where: { $0.key == key }) else {
                        return
                    }
                    // Let the list lay out before scrolling to the row.
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    withAnimation {
                        proxy.scrollTo(key, anchor: .center)
                    }
                }
        }
    }

    private var list: some View {
        List {
            if voices.isEmpty {
                Text("no_voices")
                    .font(.body)
            } else {
                Section {
                    Text("warning_not_tested_voices")
                        .font(.body)
                        .accessibilityHidden(false)
                }
                Section {
                    ForEach(voices, id: \.key) { voice in
                        VoiceRowView(hostModel: hostModel, voice: voice, languageCode: languageCode)
                            .id(voice.key)
                    }
                }
                Section {
                    Text("warning_big_voice_files")
                        .font(.body)
                        .accessibilityHidden(false)
                }
            }
        }
        .navigationTitle(languageCode.localizedLanguageFromCode)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                InkReaderButton()
            }
        }
    }
}
