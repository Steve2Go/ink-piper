// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import AVFAudio

extension AVSpeechSynthesisProviderVoice {
    public static var supportedVoices: [AVSpeechSynthesisProviderVoice] {

        let installedPaths = FileManager.ModelPaths.installedModels.filter { $0.info != nil }
        if installedPaths.isEmpty {
            return []
        }

        let result = installedPaths.flatMap { paths -> [AVSpeechSynthesisProviderVoice] in
            guard let installedModel = paths.info else {
                return []
            }
            let labels = paths.labels
            let languageCode = "\(installedModel.language.family)-\(installedModel.language.region)"

            if installedModel.numberOfSpeakers <= 1 || installedModel.speakers.isEmpty {
                let languageCode = labels?.language ?? languageCode
                return [
                    AVSpeechSynthesisProviderVoice(name: VoiceLabels.voiceName(for: installedModel, labels: labels),
                                                   identifier: installedModel.voiceId,
                                                   primaryLanguages: [languageCode],
                                                   supportedLanguages: [languageCode]
                                                  )
                ]
            }

            // A pack whose speakers the catalog names offers only those:
            // one it leaves out is not installed as a system voice, even
            // when the model on the device still holds it.
            let named = labels?.speakers ?? [:]
            return installedModel.speakers.filter { named.isEmpty || named[$0.key] != nil }.map { (name, id) in
                let speakerLanguage = VoiceLabels.speakerLanguage(forKey: name,
                                                                  labels: labels,
                                                                  modelLanguage: languageCode)
                return AVSpeechSynthesisProviderVoice(name: VoiceLabels.speakerName(forKey: name, labels: labels),
                                                      identifier: "\(installedModel.voiceId)\(Constants.speakerIdSeparator)\(id)",
                                                      primaryLanguages: [speakerLanguage],
                                                      supportedLanguages: [speakerLanguage]
                )
            }
        }

        return result
    }
}
