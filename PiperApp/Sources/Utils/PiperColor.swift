// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

extension PlatformColor {
    static var colorOfText: PlatformColor {
#if os(macOS)
        return .textColor
#else
        return .label
#endif
    }
}
