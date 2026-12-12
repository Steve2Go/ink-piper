// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ihor Shevchuk

import Foundation

extension FileManager {
    public enum Constants {
        private static let applicationGroupIdentifier = "group.com.srgim.inkvoices"

        static var sharedFolder: URL? {
            return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Constants.applicationGroupIdentifier)
        }

        /// Removes every file this app and its speech extension keep in
        /// their shared folder: installed voices (in any layout an earlier
        /// version used), their list, and the Chinese and Japanese helper
        /// data. The system's own "Library" folder there is left alone.
        /// Returns how many items were removed.
        @discardableResult
        public static func removeAllSharedFiles() -> Int {
            // Empty the list first, through its own store, so nothing in
            // memory writes it back.
            FileManager.ModelPaths.installedModels = []
            let fileManager = FileManager.default
            guard let folder = sharedFolder,
                  let items = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
                return 0
            }
            var removed = 0
            for item in items where item.lastPathComponent != "Library" {
                do {
                    try fileManager.removeItem(at: item)
                    removed += 1
                } catch {
                    Log.error("Reset: could not remove \(item.lastPathComponent). Error: \(error)")
                }
            }
            return removed
        }

        public static var modelURL: URL? {
            return sharedFolder?.appendingPathComponent(PiperAppUtils.Constants.modelFileNameWithExtension)
        }

        public static var modelsFolderURL: URL? {
            return sharedFolder?.appendingPathComponent(PiperAppUtils.Constants.modelsFolderName)
        }

        public static var modelsJsonURL: URL? {
            return sharedFolder?.appendingPathComponent(PiperAppUtils.Constants.modelsFolderName)
                .appendingPathComponent(PiperAppUtils.Constants.modelsJSONFileName, conformingTo: PiperAppUtils.Constants.jsonUTI)
        }

        public static var jsonModelURL: URL? {
            return sharedFolder?.appendingPathComponent(PiperAppUtils.Constants.modelJSONFileNameWithExtension)
        }

        public static var g2pwFolderName: String { "g2pw" }

        public static var g2pwFolderURL: URL? {
            return sharedFolder?.appendingPathComponent(g2pwFolderName)
        }

        public static var g2pwRequiredFiles: [String] {
            [
                "MONOPHONIC_CHARS.txt",
                "char_bopomofo_dict.json",
                "bopomofo_to_pinyin_wo_tune_dict.json"
            ]
        }

        public static func g2pwFileExists() -> Bool {
            guard let folder = g2pwFolderURL else { return false }
            let fileManager = FileManager.default
            return g2pwRequiredFiles.allSatisfy { fileManager.fileExists(atPath: folder.appendingPathComponent($0).path) }
        }

        public static var openjtalkFolderName: String { "openjtalk" }

        public static var openjtalkFolderURL: URL? {
            return sharedFolder?.appendingPathComponent(openjtalkFolderName)
        }

        public static var openjtalkRequiredFiles: [String] {
            [
                "sys.dic",
                "matrix.bin",
                "char.bin",
                "unk.dic"
            ]
        }

        public static func openjtalkFileExists() -> Bool {
            guard let folder = openjtalkFolderURL else { return false }
            let fileManager = FileManager.default
            return openjtalkRequiredFiles.allSatisfy { fileManager.fileExists(atPath: folder.appendingPathComponent($0).path) }
        }
    }
}
