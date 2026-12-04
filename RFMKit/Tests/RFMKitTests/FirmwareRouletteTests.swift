// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// Firmware roulette (FirmwareRoulette.swift): the pools, the filters, no repeats, an empty Downloaded. The site's
// "roulette:" cases in web/site/test.mjs, plus the app's pools and the kept choice.

import XCTest
@testable import RFMKit

final class FirmwareRouletteTests: XCTestCase {
    typealias R = FirmwareRoulette

    private let items = (0..<30).map { i in
        R.Item(id: "f\(i)", name: "F\(i)", fav: i < 3, categories: [i % 2 == 1 ? "Synth" : "Drums"], fantasy: i == 4)
    }

    func testFiltersNarrowThePool() {
        XCTAssertEqual(R.narrow(items, category: "Drums").count, 15)
        XCTAssertTrue(R.narrow(items, category: "Drums").allSatisfy { $0.categories.contains("Drums") })
        XCTAssertEqual(R.narrow(items, fav: true).map(\.id), ["f0", "f1", "f2"])
        XCTAssertEqual(R.narrow(items, category: "Fantasy CFW").map(\.id), ["f4"])
    }

    func testNeedsAudioInLeftOut() {
        func core(_ id: String, ain: Int) -> CoreInfo { var c = CoreInfo(id: id); c.name = id; c.audioIn = ain; return c }
        let p = R.pools(cores: [core("a", ain: 2), core("b", ain: 1), core("c", ain: 0)], entries: [])
        XCTAssertEqual(p.down.map(\.id), ["b", "c"], "needs is out, wants is fine")
    }

    func testPools() {
        var a = CoreInfo(id: "amb"); a.name = "AMB-1"
        var imp = CoreInfo(id: "rfm1:x"); imp.coreID = "felucca"; imp.name = "Felucca"; imp.kind = "wasm"
        var older = CoreInfo(id: "rfm1:y"); older.coreID = "felucca"; older.name = "Felucca"; older.kind = "wasm"
        var e1 = AvailableFirmware(id: "felucca"); e1.name = "Felucca"
        let e2 = AvailableFirmware(id: "abyss")
        let p = R.pools(cores: [a, imp, older], entries: [e1, e2])
        XCTAssertEqual(p.down.map(\.id), ["amb", "felucca"], "one per firmware id")
        XCTAssertEqual(p.down.last?.core, "rfm1:x")
        XCTAssertEqual(p.cat.map(\.id), ["amb", "felucca", "abyss"], "the installed copy preferred")
        XCTAssertEqual(p.cat.last?.entry?.id, "abyss")
        XCTAssertEqual(p.cat.last?.name, "Abyss")
        XCTAssertFalse(p.cat.last!.installed)
    }

    func testEmptyDownloadedSpinsTheCatalog() {
        XCTAssertEqual(R.modeNow(.down, downloaded: 0), .cat)
        XCTAssertEqual(R.modeNow(.down, downloaded: 2), .down)
        XCTAssertEqual(R.modeNow(.cat, downloaded: 5), .cat)
    }

    func testNoRepeatsIn200Spins() {
        var recent: [String] = [], repeats = 0, playing = 0
        for n in 0..<200 {
            var seed = (n * 7919 + 13) % 1000
            let rand = { () -> Double in seed = (seed * 9301 + 49297) % 233280; return Double(seed) / 233280 }
            let f = R.pick(items, current: "f\(playing)", recent: recent, rand: rand)!
            if f.id == "f\(playing)" || recent.suffix(R.recentMax).contains(f.id) { repeats += 1 }
            recent = R.remember(recent, f.id)
            playing = Int(f.id.dropFirst())!
        }
        XCTAssertEqual(repeats, 0, "never the one playing, never one of the last 20")
        XCTAssertEqual(recent.count, R.recentMax)
    }

    func testSmallPools() {
        let two = Array(items.prefix(2))
        XCTAssertEqual(R.pick(two, current: "f0", recent: ["f1"])?.id, "f1", "a small pool still gives one")
        XCTAssertNil(R.pick(Array(two.prefix(1)), current: "f0"), "only the playing one gives nothing")
        XCTAssertNil(R.pick([]))
    }

    func testTheNewest20HeldBack() {
        let spun = items.prefix(29).map(\.id)       // f9..f28 held back
        XCTAssertEqual(R.pick(items, recent: spun, rand: { 0 })?.id, "f0")
        XCTAssertEqual(R.pick(items, recent: spun, rand: { 0.99 })?.id, "f29")
    }

    func testKeptPerDevice() {
        let d = UserDefaults(suiteName: "roulette-test-\(UUID().uuidString)")!
        XCTAssertEqual(R.mode(d), .cat)
        R.setMode(.down, d)
        XCTAssertEqual(d.string(forKey: "rfm1.roulette.mode"), "down")
        XCTAssertEqual(R.mode(d), .down)
        R.setRecent(R.remember(R.remember(["a", "b"], "a"), "c"), d)
        XCTAssertEqual(d.stringArray(forKey: "rfm1.roulette.recent"), ["b", "a", "c"], "newest last")
    }
}
