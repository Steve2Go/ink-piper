// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import SwiftUI

struct HelpView: View {
    @ViewBuilder
    func helpItem(text: String,
                  icon: String) -> some View {
        HStack(alignment: .top) {
            let attributedText = (try? AttributedString(markdown: text)) ?? AttributedString(text)
            Image(systemName: icon)
                .accessibilityHidden(true)
            Text(attributedText)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    helpItem(text: String(localized: "app_help_line_1"),
                             icon: "square.and.arrow.down")
                    helpItem(text: String(localized: "app_help_line_7"),
                             icon: "magnifyingglass")
                    helpItem(text: String(localized: "app_help_line_6"),
                             icon: "arrow.down.circle")
                    Divider()
                    helpItem(text: String(localized: "app_help_line_5"),
                             icon: "square.and.arrow.down")
                    Divider()
                    helpItem(text: String(localized: "app_help_forked_from"),
                             icon: "arrow.triangle.branch")
                }
                .padding()
                .font(.body)
                .imageScale(.large)
                .navigationTitle("app_help_title")
            }
        }
    }
}
