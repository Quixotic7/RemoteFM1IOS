// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// The firmware lists (superseded built-ins, sorting), the release dates, and the Wasm core's growing headroom.

import XCTest
@testable import RFMKit

final class FirmwareListingTests: XCTestCase {
    private func core(_ id: String, _ fw: String, _ v: String, wasm: Bool) -> CoreInfo {
        var c = CoreInfo(id: id)
        c.coreID = fw
        c.name = fw
        c.version = v
        c.kind = wasm ? "wasm" : "native"
        return c
    }

    func testOnlyTheNewestVersionListed() {
        let cores = [core("choralroot", "choralroot", "0.26", wasm: false), core("felucca", "felucca", "1.6.1", wasm: false),
                     core("rfm1:choralroot@0.28", "choralroot", "0.28", wasm: true),
                     core("rfm1:choralroot@0.29", "choralroot", "0.29", wasm: true),
                     core("rfm1:felucca", "felucca", "1.6.1", wasm: true),
                     core("rfm1:rainbow@1.1.4", "rainbow", "1.1.4", wasm: true),
                     core("rfm1:rainbow@1.1.5", "rainbow", "1.1.5-rb", wasm: true)]
        XCTAssertEqual(FirmwareListing.superseded(cores),
                       ["choralroot", "rfm1:choralroot@0.28", "rfm1:felucca", "rfm1:rainbow@1.1.4"],
                       "older versions, and an import the same as the built-in")
        XCTAssertEqual(FirmwareListing.visible(cores, selected: "felucca").map(\.id),
                       ["felucca", "rfm1:choralroot@0.29", "rfm1:rainbow@1.1.5"])
        XCTAssertEqual(FirmwareListing.visible(cores, selected: "rfm1:choralroot@0.28").count, 4, "the selected one stays listed")
        // a rebuild of the same version (RemoteFM1FW keeps the version): the one added last is listed
        var r1 = core("rfm1:rb-old", "rainbow", "1.1.5-rb", wasm: true), r2 = core("rfm1:rb-new", "rainbow", "1.1.5-rb", wasm: true)
        r1.sha256 = "old"; r2.sha256 = "new"
        let added = ["old": Date(timeIntervalSince1970: 1), "new": Date(timeIntervalSince1970: 2)]
        XCTAssertEqual(FirmwareListing.visible([r1, r2], selected: "", added: added).map(\.id), ["rfm1:rb-new"])
        XCTAssertEqual(FirmwareListing.visible([r2, r1], selected: "", added: added).map(\.id), ["rfm1:rb-new"])
    }

    func testSearchByName() {
        var loom = core("rfm1:aa11", "loom8", "1.0", wasm: true); loom.name = "LOOM-8"
        var saadet = core("saadet", "saadet", "1.2", wasm: false); saadet.name = "Saadet"; saadet.family = "drums"
        var cafe = core("rfm1:bb22", "cafe", "0.3", wasm: true); cafe.name = "Café Organ"
        let cores = [loom, saadet, cafe]
        func ids(_ q: String) -> [String] { FirmwareListing.matching(cores, query: q).map(\.id) }
        XCTAssertEqual(ids(""), ["rfm1:aa11", "saadet", "rfm1:bb22"], "an empty query keeps them all")
        XCTAssertEqual(ids("   "), ["rfm1:aa11", "saadet", "rfm1:bb22"])
        XCTAssertEqual(ids("saa"), ["saadet"], "part of a name, case ignored")
        XCTAssertEqual(ids("loom 8"), ["rfm1:aa11"], "words in any order, dashes ignored")
        XCTAssertEqual(ids("8 loom"), ["rfm1:aa11"])
        XCTAssertEqual(ids("cafe"), ["rfm1:bb22"], "accents ignored")
        XCTAssertEqual(ids("organ cafe"), ["rfm1:bb22"])
        XCTAssertEqual(ids("drums"), ["saadet"], "the family")
        XCTAssertEqual(ids("aa11"), [], "not an import's hash id")
        XCTAssertEqual(ids("loom drums"), [], "every word must match")
        // Get firmware's search: any of the texts (name, id, author, category)
        XCTAssertTrue(FirmwareListing.matches(["Saadet", "saadet", "Kerem Kilic", "synth"], query: "kerem"))
        XCTAssertTrue(FirmwareListing.matches(["Saadet", "saadet", "Kerem Kilic", "synth"], query: "synth saa"))
        XCTAssertFalse(FirmwareListing.matches(["Saadet", "saadet", "Kerem Kilic", "synth"], query: "drum"))
    }

    func testSorting() {
        let d = UserDefaults(suiteName: "listing-\(UUID().uuidString)")!
        let cores = [core("a", "a", "1", wasm: false), core("b", "b", "1", wasm: false), core("c", "c", "1", wasm: false)]
        FirmwareListing.used(cores[2], at: Date(timeIntervalSince1970: 100), defaults: d)
        FirmwareListing.used(cores[1], at: Date(timeIntervalSince1970: 200), defaults: d)
        XCTAssertEqual(FirmwareListing.sorted(cores, by: .used, updated: { _ in nil }, defaults: d).map(\.id), ["b", "c", "a"])
        let dates = ["a": Date(timeIntervalSince1970: 50), "c": Date(timeIntervalSince1970: 60)]
        XCTAssertEqual(FirmwareListing.sorted(cores, by: .updated, updated: { dates[$0] }, defaults: d).map(\.id), ["c", "a", "b"])
        XCTAssertEqual(FirmwareListing.sorted(cores, by: .name, updated: { dates[$0] }, defaults: d).map(\.id), ["a", "b", "c"])
    }

    func testReleaseDates() throws {
        func release(_ tag: String, _ at: String, _ names: [String]) -> [String: Any] {
            ["tag_name": tag, "draft": false, "published_at": at,
             "assets": names.map { ["name": $0, "size": 10, "browser_download_url": "https://github.com/x/\(tag)/\($0)"] }]
        }
        // (RemoteFM1FW's rolling "current" release, newest of all, holds every file again: skipped, or its date
        // would be every version's)
        let list = [release("current", "2026-11-06T12:00:00Z", ["choralroot-0.29.rfm1", "amb-1.3.rfm1", "choralroot-0.26.1.rfm1"]),
                    release("c", "2026-11-01T20:00:00Z", ["choralroot-0.29.rfm1", "amb-1.3.rfm1"]),
                    release("b", "2026-10-20T10:00:00Z", ["choralroot-0.28.rfm1", "amb-1.3.rfm1"]),
                    release("a", "2026-10-01T10:00:00Z", ["choralroot-0.26.1.rfm1"])]
        let v = try FeedSnapshot.versions(JSONSerialization.data(withJSONObject: list), feed: "test")
        let iso = ISO8601DateFormatter()
        XCTAssertEqual(v["choralroot"]?.first?.released, iso.date(from: "2026-11-01T20:00:00Z"))
        XCTAssertEqual(v["amb"]?.first?.released, iso.date(from: "2026-10-20T10:00:00Z"), "the first release with that version")
        XCTAssertEqual(v["amb"]?.first?.downloads.first?.url.absoluteString, "https://github.com/x/c/amb-1.3.rfm1")
        // (survives the cache)
        let enc = JSONEncoder(), dec = JSONDecoder()
        enc.dateEncodingStrategy = .iso8601
        dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(AvailableFirmware.self, from: enc.encode(v["amb"]!.first!))
        XCTAssertEqual(back.released, v["amb"]?.first?.released)

        // the Latest feed: the rolling release's tag and title (each publish retitles it), so catalog images refetch
        let latest: [String: Any] = ["tag_name": "current", "name": "2026-11-07", "draft": false, "assets": []]
        let snap = try FeedSnapshot.parse(JSONSerialization.data(withJSONObject: latest), feed: .releases)
        XCTAssertEqual(snap.release, "current 2026-11-07")
    }

    func testHeadroomAndScreenOnDropouts() {
        var g = PerfGuard()
        var s = CoreStatus()
        s.kind = "wasm"; s.booted = true; s.rate = 48000; s.coreID = "rainbow"
        s.coreWakes = 100; s.coreAvgUs = 100; s.coreFrames = 48000
        var t = Date(timeIntervalSince1970: 0)
        _ = g.update(s, name: "Rainbow Mode", now: t)
        XCTAssertEqual(g.headroomUs, PerfGuard.wasmHeadroomUs, "a Wasm core starts with more headroom")
        XCTAssertEqual(g.frameMs, 33, "and a 30 fps screen")
        var notes: [String] = [], frames: [UInt32] = []
        for _ in 0..<4 {                                      // 40 % load, 20 dropouts each window
            t += 2
            s.coreWakes += 1000; s.coreFrames += 96000; s.coreAvgUs = 800; s.underruns += 20
            notes.append(g.update(s, name: "Rainbow Mode", now: t))
            frames.append(g.frameMs)
        }
        XCTAssertEqual(frames, [50, 66, 66, 66])
        XCTAssertEqual(g.headroomUs, PerfGuard.maxHeadroomUs)
        XCTAssertEqual(notes.prefix(2), ["", ""], "more headroom and a slower screen first, no note")
        XCTAssertTrue(notes.last!.contains("too heavy"), "still dropping out with nothing left: the note")

        s.coreID = "choralroot"                               // another Wasm firmware: its own start
        _ = g.update(s, name: "ChoralRoot", now: t + 2)
        XCTAssertEqual(g.headroomUs, PerfGuard.wasmHeadroomUs)
        XCTAssertEqual(g.frameMs, 33)
        s.coreID = "rainbow"                                  // back: what it needed, kept
        _ = g.update(s, name: "Rainbow Mode", now: t + 4)
        XCTAssertEqual(g.headroomUs, PerfGuard.maxHeadroomUs)
        XCTAssertEqual(g.frameMs, 66)
        s.kind = "native"; s.coreID = ""                      // a built-in core: the defaults
        _ = g.update(s, name: "FIZZ", now: t + 6)
        XCTAssertEqual(g.headroomUs, PerfGuard.defaultHeadroomUs)
        XCTAssertEqual(g.frameMs, PerfGuard.defaultFrameMs)
    }

    /// RemoteFM1FW's catalog may give a firmware's editor and its USB MIDI port name; they win over the site's
    func testCatalogEditorAndPort() throws {
        let site = Data(#"{"firmwares":[{"id":"mutabledreams","name":"Mutable Dreams"},{"id":"felucca","name":"Felucca","editor":"https://hugelton.github.io/Felucca/webapp/editor/"}]}"#.utf8)
        let cat = Data(#"{"schema":1,"firmwares":{"mutabledreams":{"editor":"https://mutable-dreams.kidbee85.chatgpt.site/#device-editor","port":"Mutable Dreams FM-1"},"rainbow":{"editor":"http://insecure.example/"}}}"#.utf8)
        let d = FeedSnapshot.details([try FeedSnapshot.parse(site, feed: .remotefm1), try FeedSnapshot.parse(cat, feed: .fwCatalog)])
        XCTAssertEqual(d["mutabledreams"]?.editor, "https://mutable-dreams.kidbee85.chatgpt.site/#device-editor")
        XCTAssertEqual(ManagerList.port(for: "mutabledreams", name: "x", details: d), "Mutable Dreams FM-1")
        XCTAssertEqual(d["felucca"]?.editor, "https://hugelton.github.io/Felucca/webapp/editor/", "the site's, when the catalog has none")
        XCTAssertEqual(d["rainbow"]?.editor ?? "", "", "https only")
        XCTAssertEqual(ManagerList.port(for: "felucca", name: "Felucca", details: d), "Felucca", "the app's list")
    }

    func testManifestFeatures() {
        typealias M = FirmwareCatalog.ManifestFlags
        let wide = M(json: #"{"wants":["fb1"],"screens":[[480,272],[240,240]]}"#)
        XCTAssertTrue(wide.wide)
        XCTAssertTrue(M(json: #"{"screens":[[400,240]]}"#).wide, "a wide size, even without fb1 in wants")
        XCTAssertFalse(M(json: #"{"screens":[[240,240]]}"#).wide)
        let f = M(json: #"{"virtual":true,"needs":["fs1","ain1"],"folders":{"audio":"r","data":"rw","x":"r"}}"#)
        XCTAssertEqual(f.folders, ["audio": "r", "data": "rw"])
        XCTAssertEqual(f.audioIn, 2)
        XCTAssertTrue(f.virtual)
        XCTAssertEqual(M(json: #"{"folders":{"audio":"r"}}"#).folders, [:], "folders count only with fs1")
        XCTAssertEqual(M(json: "not json"), M())
    }

    func testFeatureFilter() {
        var a = core("rfm1:a", "a", "1", wasm: true)
        a.audioIn = 1
        a.isVirtual = true
        var b = core("rfm1:b", "b", "1", wasm: true)
        b.isVirtual = true
        b.wideScreen = true
        b.folders = ["data": "rw"]
        let x = core("x0x", "x0x", "1", wasm: false)
        let cart = core(CoreCartTransport.firmwareID, CoreCartTransport.firmwareID, "1", wasm: false)
        XCTAssertEqual(FirmwareListing.features(a), [.audioIn, .fantasy])
        XCTAssertEqual(FirmwareListing.features(b), [.fantasy, .wideScreen, .files])
        XCTAssertEqual(FirmwareListing.features(x), [.reader])
        XCTAssertEqual(FirmwareListing.features(cart), [.editor], "the DX7 cartridge editor")
        let felucca = core("felucca", "felucca", "1", wasm: false)
        XCTAssertEqual(FirmwareListing.features(felucca), [.editor], "the editor the app knows")
        let all = [a, b, x, cart]
        XCTAssertEqual(FirmwareListing.having(all, []).count, 4)
        XCTAssertEqual(FirmwareListing.having(all, [.fantasy]).map(\.id), ["rfm1:a", "rfm1:b"])
        XCTAssertEqual(FirmwareListing.having(all, [.fantasy, .wideScreen]).map(\.id), ["rfm1:b"], "every one picked")
        XCTAssertEqual(FirmwareListing.having(all, [.audioIn, .files]), [])
    }

    func testCatalogFeatures() throws {
        let json = """
        {"firmwares": [
          {"id": "elasticat", "name": "Elasticat", "rfm1": {"file": "e.rfm1", "version": "1", "ain": "wants", "virtual": true}},
          {"id": "viscera", "name": "Viscera", "rfm1": {"file": "v.rfm1", "version": "1", "ain": "needs"}},
          {"id": "x0x", "name": "x0x", "rfm1": {"file": "x.rfm1", "version": "1"}}
        ]}
        """
        let s = try FeedSnapshot.parse(Data(json.utf8), feed: .remotefm1)
        let by = Dictionary(uniqueKeysWithValues: s.firmware.map { ($0.id, $0) })
        XCTAssertEqual(by["elasticat"]?.audioIn, 1)
        XCTAssertEqual(by["viscera"]?.audioIn, 2)
        XCTAssertEqual(FirmwareListing.features(by["elasticat"]!, installed: nil), [.audioIn, .fantasy], "rfm1's virtual too")
        XCTAssertEqual(FirmwareListing.features(by["x0x"]!, installed: nil), [.reader])
        var c = core("rfm1:x0x", "x0x", "1", wasm: true)
        c.wideScreen = true
        XCTAssertEqual(FirmwareListing.features(by["x0x"]!, installed: c), [.wideScreen, .reader], "the installed file's")
        let back = try JSONDecoder().decode(AvailableFirmware.self, from: JSONEncoder().encode(by["viscera"]!))
        XCTAssertEqual(back.audioIn, 2, "kept in the cache")
    }
}
