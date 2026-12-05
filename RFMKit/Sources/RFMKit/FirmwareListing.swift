// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// How the firmware lists show the cores (the owner, 2026-11-01):
//   superseded   only each firmware's newest version is listed (older ones, built in or imported, confused
//                testers); an older one still loads a state made with it, and shows while it is the one selected
//   sorting      by name (the catalog's order), recently used (each firmware's last selection, UserDefaults by
//                firmware id), or recently updated (the release date of its newest version, FirmwareStore.updated)
//   features     (the owner, 2026-12-04) each tile shows what its firmware does beyond the FM-1's own, as small icons
//                in its top-right corner: audio in, Fantasy CFW, a wide screen, your files, an editor, the screen
//                reader; the Firmware page's chips
//                show only the firmware that has every one picked

import Foundation

public enum FirmwareListing {
    public enum Sort: String, CaseIterable, Identifiable, Sendable {
        case name, used, updated
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .name: "Name"
            case .used: "Recently used"
            case .updated: "Recently updated"
            }
        }
    }

    /// what a firmware does beyond the FM-1's own (from its manifest; a built-in core has none)
    public enum Feature: String, CaseIterable, Identifiable, Sendable {
        case audioIn, fantasy, wideScreen, files, editor, reader
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .audioIn: "Audio in"
            case .fantasy: "Fantasy"
            case .wideScreen: "Wide screen"
            case .files: "Uses files"
            case .editor: "Editor"
            case .reader: "Screen reader"
            }
        }
        /// its words for VoiceOver
        public var spoken: String {
            switch self {
            case .audioIn: "takes audio in"
            case .fantasy: "Fantasy CFW"
            case .wideScreen: "wide screen"
            case .files: "uses your files"
            case .editor: "has an editor"
            case .reader: "screen reader"
            }
        }
    }

    /// the features this firmware has, in Feature's order. details: the catalogs' entries (FirmwareStore.details),
    /// for the author's editor page
    public static func features(_ c: CoreInfo, details: [String: AvailableFirmware] = [:]) -> [Feature] {
        Feature.allCases.filter { f in
            switch f {
            case .audioIn: c.audioIn > 0
            case .fantasy: c.isVirtual
            case .wideScreen: c.wideScreen
            case .files: !c.folders.isEmpty
            case .editor: hasEditor(c.firmwareID, details: details)
            case .reader: ManagerList.hasReader(c.firmwareID, details: details)
            }
        }
    }

    static func hasEditor(_ id: String, details: [String: AvailableFirmware]) -> Bool {
        ManagerList.editor(for: id, details: details) != nil || id == CoreCartTransport.firmwareID
    }

    /// the features Get firmware can tell before a firmware is installed (the catalogs don't say wide screen or files)
    public static let catalogFeatures: [Feature] = [.audioIn, .fantasy, .editor, .reader]

    /// a catalog entry's features: its installed file's when there is one (the manifest is the authority), else what
    /// the catalogs say
    public static func features(_ e: AvailableFirmware, installed: CoreInfo?,
                                details: [String: AvailableFirmware] = [:]) -> [Feature] {
        if let c = installed { return features(c, details: details) }
        return catalogFeatures.filter { f in
            switch f {
            case .audioIn: e.audioIn > 0
            case .fantasy: e.isVirtual
            case .editor: hasEditor(e.id, details: details)
            case .reader: ManagerList.hasReader(e.id, details: details)
            case .wideScreen, .files: false
            }
        }
    }

    /// the cores that have every one of these features (none: all of them)
    public static func having(_ cores: [CoreInfo], _ wanted: Set<Feature>,
                              details: [String: AvailableFirmware] = [:]) -> [CoreInfo] {
        wanted.isEmpty ? cores : cores.filter { wanted.isSubset(of: features($0, details: details)) }
    }

    static let usedKey = "firmware.lastUsed"

    /// the cores a newer version of the same firmware replaces in the lists: every older version, built in or
    /// imported; of two of the same version, the built-in one stays (it runs natively), else the one added last (a
    /// rebuild: RemoteFM1FW keeps the version when only the glue changed), else the first. added: by SHA-256
    public static func superseded(_ cores: [CoreInfo], added: [String: Date] = [:]) -> Set<String> {
        var best: [String: CoreInfo] = [:]
        for c in cores {
            guard let b = best[c.firmwareID] else { best[c.firmwareID] = c; continue }
            switch FirmwareVersion.compare(c.version, b.version) {
            case .orderedDescending: best[c.firmwareID] = c
            case .orderedSame where b.imported && !c.imported: best[c.firmwareID] = c
            case .orderedSame where b.imported && c.imported && (added[c.sha256] ?? .distantPast) > (added[b.sha256] ?? .distantPast):
                best[c.firmwareID] = c
            default: break
            }
        }
        return Set(cores.filter { best[$0.firmwareID]?.id != $0.id }.map(\.id))
    }

    /// the cores to list: each firmware's newest version (and the selected one)
    public static func visible(_ cores: [CoreInfo], selected: String, added: [String: Date] = [:]) -> [CoreInfo] {
        let hide = superseded(cores, added: added)
        return cores.filter { !hide.contains($0.id) || $0.id == selected }
    }

    /// the cores whose name, firmware id or family holds every word of the query (case and accents ignored, in any
    /// order: "loom 8" finds LOOM-8); an empty query keeps them all. The Firmware page's search box.
    public static func matching(_ cores: [CoreInfo], query: String) -> [CoreInfo] {
        cores.filter { matches([$0.name, $0.coreID, $0.family], query: query) }   // coreID, not firmwareID: an import's id is a hash
    }

    /// every word of the query is in one of these texts (case and accents ignored; "-" and "_" split words); an
    /// empty query matches. Get firmware's search too (name, id, author, category)
    public static func matches(_ texts: [String], query: String) -> Bool {
        let words = query.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
        if words.isEmpty { return true }
        let text = texts.joined(separator: " ")
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// a firmware selected now (recently used)
    public static func used(_ c: CoreInfo, at: Date = Date(), defaults: UserDefaults = .standard) {
        var d = defaults.dictionary(forKey: usedKey) as? [String: Double] ?? [:]
        d[c.firmwareID] = at.timeIntervalSince1970
        defaults.set(d, forKey: usedKey)
    }

    public static func lastUsed(_ firmwareID: String, defaults: UserDefaults = .standard) -> Date? {
        (defaults.dictionary(forKey: usedKey) as? [String: Double])?[firmwareID].map { Date(timeIntervalSince1970: $0) }
    }

    /// the cores in this order (ties and unknown dates keep the given order, after the dated ones)
    public static func sorted(_ cores: [CoreInfo], by sort: Sort, updated: (String) -> Date?,
                              defaults: UserDefaults = .standard) -> [CoreInfo] {
        if sort == .name { return cores }
        return cores.enumerated().map {
            ($0.offset, $0.element, sort == .used ? lastUsed($0.element.firmwareID, defaults: defaults) : updated($0.element.firmwareID))
        }
            .sorted { a, b in
                switch (a.2, b.2) {
                case let (x?, y?) where x != y: x > y
                case (_?, nil): true
                case (nil, _?): false
                default: a.0 < b.0
                }
            }
            .map(\.1)
    }
}
