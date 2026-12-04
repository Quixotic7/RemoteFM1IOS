// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// Firmware roulette: one tap plays a firmware picked at random (the owner's design, 2026-12-03, cards d1..d10; the
// site's web/site/js/roulette.js). Pure code; UI/FirmwareRoulettePanel.swift draws it on the Firmware page.
//   - two pools: Catalog (every firmware the app can play: built in, imported, and the catalog's not installed) and
//     Downloaded (built in and imported). The choice is kept; an empty Downloaded spins the Catalog
//   - Favourites and category filters narrow the pool (the app's page has none yet); search text does not
//   - never the one playing, never one of the last 20 spun (fewer when the pool is small: one is always left)
//   - a firmware that needs audio input is left out (it would be silent)

import Foundation

public enum FirmwareRoulette {
    public static let recentMax = 20
    static let modeKey = "rfm1.roulette.mode"
    static let recentKey = "rfm1.roulette.recent"

    public enum Mode: String, CaseIterable, Sendable { case cat, down }

    /// one firmware in a pool: the installed core to select, else the catalog entry to download
    public struct Item: Equatable, Identifiable, Sendable {
        public var id: String                   // the firmware's id
        public var name: String
        public var core: String?                // CoreInfo.id when it is here
        public var entry: AvailableFirmware?    // when it isn't
        public var needsAudioIn = false
        public var fav = false
        public var categories: [String] = []
        public var fantasy = false

        public init(id: String, name: String, core: String? = nil, entry: AvailableFirmware? = nil,
                    needsAudioIn: Bool = false, fav: Bool = false, categories: [String] = [], fantasy: Bool = false) {
            self.id = id; self.name = name; self.core = core; self.entry = entry
            self.needsAudioIn = needsAudioIn; self.fav = fav; self.categories = categories; self.fantasy = fantasy
        }
        public var installed: Bool { core != nil }
    }

    /// the two pools, runnable: cores (the listed ones, first per firmware id wins) and the catalog's entries
    public static func pools(cores: [CoreInfo], entries: [AvailableFirmware]) -> (cat: [Item], down: [Item]) {
        var seen = Set<String>(), down: [Item] = []
        for c in cores where seen.insert(c.firmwareID).inserted {
            down.append(Item(id: c.firmwareID, name: c.name.isEmpty ? c.firmwareID : c.name, core: c.id,
                             needsAudioIn: c.audioIn == 2, fantasy: c.isVirtual))
        }
        var cat = down
        for e in entries where seen.insert(e.id).inserted {
            cat.append(Item(id: e.id, name: e.displayName, entry: e,
                            categories: e.category.isEmpty ? [] : [e.category], fantasy: e.isVirtual))
        }
        return (runnable(cat), runnable(down))
    }

    /// the items the filters let through
    public static func narrow(_ items: [Item], fav: Bool = false, category: String = "All",
                              fantasyName: String = "Fantasy CFW") -> [Item] {
        items.filter { f in
            if fav && !f.fav { return false }
            if !category.isEmpty && category != "All" { return category == fantasyName ? f.fantasy : f.categories.contains(category) }
            return true
        }
    }

    /// without the ones that need audio input
    public static func runnable(_ items: [Item]) -> [Item] { items.filter { !$0.needsAudioIn } }

    /// the pool that spins: Downloaded only with something in it
    public static func modeNow(_ mode: Mode, downloaded: Int) -> Mode { mode == .down && downloaded > 0 ? .down : .cat }

    /// an item, or nil (nothing but the one playing). rand: 0..<1
    public static func pick(_ items: [Item], current: String? = nil, recent: [String] = [],
                            rand: () -> Double = { Double.random(in: 0..<1) }) -> Item? {
        var seen = Set<String>(), pool: [Item] = []
        for f in items where f.id != current && seen.insert(f.id).inserted { pool.append(f) }
        guard !pool.isEmpty else { return nil }
        // the recent ones held back: as many as leaves at least one (the newest held longest)
        let n = min(recentMax, pool.count - 1)
        let hold = Set(n > 0 ? recent.suffix(n) : [])
        let left = pool.filter { !hold.contains($0.id) }
        let from = left.isEmpty ? pool : left
        return from[min(from.count - 1, max(0, Int(rand() * Double(from.count))))]
    }

    /// the recent ids with this one, the newest last, at most recentMax
    public static func remember(_ recent: [String], _ id: String) -> [String] {
        Array((recent.filter { $0 != id } + [id]).suffix(recentMax))
    }

    // MARK: kept per device

    public static func mode(_ d: UserDefaults = .standard) -> Mode {
        d.string(forKey: modeKey).flatMap(Mode.init(rawValue:)) ?? .cat
    }
    public static func setMode(_ m: Mode, _ d: UserDefaults = .standard) { d.set(m.rawValue, forKey: modeKey) }
    public static func recent(_ d: UserDefaults = .standard) -> [String] { d.stringArray(forKey: recentKey) ?? [] }
    public static func setRecent(_ r: [String], _ d: UserDefaults = .standard) { d.set(r, forKey: recentKey) }
}
