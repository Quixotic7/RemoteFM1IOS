// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// PLAN.md section 18 step 1: FlashFile's safe writes and .prev fallback, FlashHistory's rolling, daily and dedupe
// rules (an injected clock), and CorePlayer's safety copies before a version change, a delete, a reset and a restore
// (the macOS core builds; skipped without them), and the AU's reset.

import Foundation
import RFMCore
import XCTest
@testable import RFMKit

/// a clock the test moves
final class TestClock: @unchecked Sendable {
    var t: Date
    init(_ t: Date) { self.t = t }
}

final class FlashHistoryTests: XCTestCase {
    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("rfm-flash-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: d) }
        return d
    }

    private func bytes(_ v: UInt8, _ n: Int = 64) -> Data { Data(repeating: v, count: n) }

    // MARK: FlashFile

    func testSafeWriteKeepsThePreviousFile() throws {
        let url = tempDir().appendingPathComponent("felucca.bin")
        try FlashFile.write(bytes(1), to: url, firmwareID: "felucca", version: "1.6.1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: FlashFile.prevURL(url).path))
        try FlashFile.write(bytes(2), to: url, firmwareID: "felucca", version: "1.6.1")
        XCTAssertEqual(try Data(contentsOf: url), bytes(2))
        XCTAssertEqual(try Data(contentsOf: FlashFile.prevURL(url)), bytes(1))
        XCTAssertEqual(FlashFile.meta(url)?.version, "1.6.1")
        XCTAssertEqual(FlashFile.meta(url)?.sha256, FlashFile.sha256(bytes(2)))
        let names = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        XCTAssertFalse(names.contains { $0.hasSuffix(".tmp") }, "the temp file is left: \(names)")
        let r = FlashFile.read(url, expectedSize: 64)
        XCTAssertEqual(r.data, bytes(2))
        XCTAssertFalse(r.fromPrev)
        XCTAssertEqual(r.note, "")
    }

    func testDamagedOrMissingFileFallsBackToPrev() throws {
        let url = tempDir().appendingPathComponent("choralroot.bin")
        XCTAssertNil(FlashFile.read(url, expectedSize: 64).data, "never saved: a fresh flash")
        XCTAssertEqual(FlashFile.read(url, expectedSize: 64).note, "")
        try FlashFile.write(bytes(1), to: url)
        try FlashFile.write(bytes(2), to: url)
        try Data([9, 9, 9]).write(to: url)                     // (a torn write: the wrong size)
        var r = FlashFile.read(url, expectedSize: 64)
        XCTAssertEqual(r.data, bytes(1))
        XCTAssertTrue(r.fromPrev)
        XCTAssertTrue(r.note.contains("damaged"), r.note)
        try FileManager.default.removeItem(at: url)             // (missing)
        r = FlashFile.read(url, expectedSize: 64)
        XCTAssertEqual(r.data, bytes(1))
        XCTAssertTrue(r.note.contains("missing"), r.note)
        try Data([1]).write(to: FlashFile.prevURL(url))          // (both bad: fresh, said so)
        r = FlashFile.read(url, expectedSize: 64)
        XCTAssertNil(r.data)
        XCTAssertFalse(r.note.isEmpty)
        FlashFile.remove(url)
        XCTAssertNil(FlashFile.read(url, expectedSize: 64).data)
        XCTAssertEqual(FlashFile.read(url, expectedSize: 64).note, "")
    }

    // MARK: FlashHistory

    func testRollingCopiesAreDedupedAndLimited() {
        let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
        let h = FlashHistory(root: tempDir(), now: { clock.t })
        XCTAssertNotNil(h.record(bytes(1), firmwareID: "fizz", version: "1", reason: .rolling))
        clock.t += 600
        XCTAssertNil(h.record(bytes(1), firmwareID: "fizz", version: "1", reason: .rolling), "the same as the newest")
        clock.t = Date(timeIntervalSince1970: 1_800_000_060)
        XCTAssertNil(h.record(bytes(2), firmwareID: "fizz", version: "1", reason: .rolling), "too soon after the last")
        clock.t += 300
        XCTAssertNotNil(h.record(bytes(2), firmwareID: "fizz", version: "1", reason: .rolling))
        XCTAssertEqual(h.list("fizz").count, 2)
        // a risky step's copy equal to the newest: that copy relabelled, not kept twice
        let e = h.record(bytes(2), firmwareID: "fizz", version: "1", reason: .beforeReset)
        XCTAssertEqual(e?.reason, "before starting fresh")
        XCTAssertEqual(h.list("fizz").count, 2)
        XCTAssertEqual(h.list("fizz").first?.kind, .event)
        // 15 more distinct saves 5 min apart, the same day: the last 10 rolling, the event kept
        h.rollingInterval = 0
        for i in 0..<15 {
            clock.t += 300
            h.record(bytes(UInt8(10 + i)), firmwareID: "fizz", version: "1", reason: .rolling)
        }
        let l = h.list("fizz")
        XCTAssertEqual(l.filter { $0.kind == .rolling }.count, 10)
        XCTAssertEqual(l.filter { $0.kind == .event }.count, 1)
        XCTAssertEqual(l.first?.sha256, FlashFile.sha256(bytes(24)), "newest first")
        XCTAssertNotNil(h.data(l[0]))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: h.dir("fizz").path)) ?? []
        XCTAssertEqual(files.filter { $0.hasSuffix(".bin") }.count, 11, "pruned copies' files removed")
        XCTAssertTrue(h.list("other").isEmpty)
    }

    func testOneADayForAWeek() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let start = cal.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 9))!
        let clock = TestClock(start)
        let h = FlashHistory(root: tempDir(), now: { clock.t })
        h.calendar = cal
        h.rollingInterval = 0
        var n: UInt8 = 0
        for _ in 0..<12 {                                       // 12 days, 3 saves a day (9:00, 12:00, 15:00)
            for _ in 0..<3 {
                n += 1
                h.record(bytes(n), firmwareID: "loom", version: "1", reason: .rolling)
                clock.t += 3 * 3600
            }
            clock.t += 15 * 3600
        }
        let l = h.list("loom")
        let rolling = l.filter { $0.kind == .rolling }, daily = l.filter { $0.kind == .daily }
        XCTAssertEqual(rolling.count, 10)
        // the last 10 cover the last 4 days (10 = 3 + 3 + 3 + 1); days 7, 6, 5 back keep their newest as daily
        XCTAssertEqual(daily.count, 3, "\(l.map { ($0.date, $0.kind) })")
        let days = Set(l.map { cal.startOfDay(for: $0.date) })
        XCTAssertEqual(days.count, 7, "one a day for the last 7 days")
        for d in daily {
            XCTAssertEqual(cal.component(.hour, from: d.date), 15, "the day's newest")
            XCTAssertEqual(d.reason, "daily")
        }
    }

    func testEventCopiesArePrunedAfterTheLimit() {
        let clock = TestClock(Date())
        let h = FlashHistory(root: tempDir(), now: { clock.t })
        h.keepEvents = 3
        for i in 0..<5 {
            clock.t += 1
            h.record(bytes(UInt8(i)), firmwareID: "x", version: "1", reason: .beforeDelete("X \(i)"))
        }
        XCTAssertEqual(h.list("x").map(\.reason), ["before deleting X 4", "before deleting X 3", "before deleting X 2"])
        XCTAssertNil(h.record(Data(), firmwareID: "x", version: "1", reason: .beforeReset), "nothing to copy")
    }

    // MARK: the player and the AU

    private func needCores() throws {
        guard FileManager.default.fileExists(atPath: CoreTests.coresDir) else {
            throw XCTSkip("no macOS core builds in \(CoreTests.coresDir): run scripts/build_cores.sh macos")
        }
        _ = rfms_scan(CoreTests.coresDir)
    }

    /// a ChoralRoot image (the fresh one's, a byte changed: another distinct flash)
    private func image(_ mark: UInt8) throws -> Data {
        let c = try TestCore("choralroot")
        c.boot()
        c.run(300)
        var f = c.flash()
        XCTAssertFalse(f.isEmpty)
        f[f.count - 1] = mark
        return Data(f)
    }

    @MainActor func testPlayerCopiesBeforeVersionChangeResetAndRestore() async throws {
        try needCores()
        let dir = tempDir()
        let cores = dir.appendingPathComponent("cores")
        let a = try image(0xA1)
        // a flash written by an older ChoralRoot, its main file then torn: the boot uses .prev and says so
        let url = cores.appendingPathComponent("choralroot.bin")
        try FlashFile.write(a, to: url, firmwareID: "choralroot", version: "0.0.1")
        try FlashFile.write(a, to: url, firmwareID: "choralroot", version: "0.0.1")
        try Data([1, 2, 3]).write(to: url)
        let suite = "rfm-flash-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let p = CorePlayer(link: nil, slotsDir: CoreTests.coresDir, flashDir: cores, selected: "choralroot", midiDefaults: d)
        defer { p.stop() }
        let v = try XCTUnwrap(p.current?.version)
        p.setAudio(false)
        p.setMode(.core)
        XCTAssertTrue(p.status.booted, p.message)
        XCTAssertTrue(p.message.contains("copy saved before it"), p.message)
        var l = p.safetyCopies
        XCTAssertEqual(l.first?.reason, "before update 0.0.1→\(v)")
        XCTAssertEqual(l.first?.sha256, FlashFile.sha256(a))
        XCTAssertEqual(l.first?.version, "0.0.1")
        XCTAssertEqual(FlashFile.meta(url)?.version, v, "the sidecar names this version now")

        // before a delete (the hook FirmwareLibrary's delete and Get firmware's update use)
        let del = p.safetyCopy(of: "choralroot", .beforeDelete("ChoralRoot"))
        XCTAssertEqual(del?.kind, .event)

        // reset: a copy of the current memory, then a fresh flash (its file gone), booted
        await p.saveNow()
        let current = try Data(contentsOf: url)
        let snap = await p.resetFlash()
        XCTAssertEqual(snap?.sha256, FlashFile.sha256(current))
        XCTAssertEqual(p.safetyCopies.first?.reason, "before starting fresh")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: FlashFile.prevURL(url).path))
        XCTAssertTrue(p.status.booted)
        XCTAssertTrue(p.message.contains("clean memory"), p.message)

        // restore the copy from before the update: the file is it again, a copy of the fresh memory kept first
        l = p.safetyCopies
        let old = try XCTUnwrap(l.first { $0.reason.hasPrefix("before update") })
        let ok = await p.restore(old)
        XCTAssertTrue(ok, p.message)
        XCTAssertEqual(FlashFile.read(url, expectedSize: a.count).data, a)
        XCTAssertTrue(p.status.booted)
        XCTAssertEqual(p.safetyCopies.first?.reason, "before restore")
        // a copy of another firmware isn't restored here
        var other = old
        other.firmwareID = "felucca"
        let refused = await p.restore(other)
        XCTAssertFalse(refused)
    }

    func testAUResetKeepsACopyAndBootsFresh() throws {
        try needCores()
        var c = RFMAudioUnit.Config()
        c.runProbes = false
        c.link = .none
        c.defaultCore = "choralroot"
        c.slotsDir = CoreTests.coresDir
        let au = try RFMAudioUnit(componentDescription: RFMShared.component, options: [], config: c)
        au.maximumFramesToRender = 512
        au.isRenderingOffline = true
        try au.allocateRenderResources()
        defer { au.deallocateRenderResources() }
        for _ in 0..<60 { _ = au.renderForTest(frames: 441, midi: []) }
        XCTAssertTrue(au.status().core.booted)
        au.history = FlashHistory(root: tempDir())
        let snap = au.resetFlash()
        XCTAssertNotNil(snap)
        XCTAssertEqual(au.history.list("choralroot").count, 1)
        XCTAssertEqual(au.history.list("choralroot").first?.reason, "before starting fresh")
        XCTAssertEqual(au.status().bootedFrom, "a fresh flash (reset)")
        XCTAssertTrue(au.status().core.booted)
    }

    /// (step 4) after a version change, a first save that's empty offers the copy from before; Restore puts it back
    @MainActor func testWipedMemoryAfterAnUpdateIsOffered() async throws {
        try needCores()
        let dir = tempDir()
        let cores = dir.appendingPathComponent("cores")
        var a = try image(0xB2)
        // (a memory with something in it: a fresh one is nearly all erased, which isn't watched) its last 2 % written
        let n = a.count / 50
        a.replaceSubrange((a.count - n - 1)..<(a.count - 1), with: Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }))
        XCTAssertFalse(FlashFile.looksErased(a))
        let url = cores.appendingPathComponent("choralroot.bin")
        try FlashFile.write(a, to: url, firmwareID: "choralroot", version: "0.0.1")
        let suite = "rfm-flash-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let p = CorePlayer(link: nil, slotsDir: CoreTests.coresDir, flashDir: cores, selected: "choralroot", midiDefaults: d)
        defer { p.stop() }
        p.setAudio(false)
        p.setMode(.core)
        XCTAssertTrue(p.status.booted, p.message)
        XCTAssertNil(p.wipedCopy)
        p.noteSave(Data(repeating: 0xFF, count: a.count), "choralroot")      // (the new version's first save: erased)
        let c = try XCTUnwrap(p.wipedCopy, "an erased first save after the update is offered back")
        XCTAssertEqual(c.sha256, FlashFile.sha256(a))
        p.noteSave(Data(repeating: 0xFF, count: a.count), "choralroot")      // (only the first save is looked at)
        let ok = await p.answerWiped(restore: true)
        XCTAssertTrue(ok, p.message)
        XCTAssertNil(p.wipedCopy)
        XCTAssertEqual(FlashFile.read(url, expectedSize: a.count).data, a)
        XCTAssertTrue(FlashFile.looksErased(Data(repeating: 0, count: 100)))
        XCTAssertFalse(FlashFile.looksErased(a))
    }

    /// (step 4) a state from a newer version: the Load question warns; an older version's loads plainly
    func testLoadQuestionWarnsAboutANewerVersion() {
        var s = SavedState(id: "x", name: "Jam 3", note: "", firmwareID: "fizz", firmwareName: "FIZZ", kind: "native",
                           version: "0.11", sha256: "", date: Date(), flashSize: 1, flashSHA256: "", master: nil,
                           transpose: nil, keyTouch: nil, origin: "app")
        XCTAssertEqual(s.loadQuestion(running: "0.12"),
                       "Load \"Jam 3\" (made with 0.11) into 0.12? The current memory is kept as a safety copy first.")
        XCTAssertFalse(s.newer(than: "0.12"))
        XCTAssertTrue(s.newer(than: "0.10"))
        XCTAssertTrue(s.loadQuestion(running: "0.10").contains("made with version 0.11, newer than this 0.10"))
        s.version = "0.12"
        XCTAssertEqual(s.loadQuestion(running: "0.12"), "Load \"Jam 3\"? The current memory is kept as a safety copy first.")
    }

    /// a removed built-in core's memory (<id>.bin) becomes its .rfm1's (rfm1-<id>.bin) at that one's first boot, with a
    /// safety copy; not when the .rfm1 has a memory of its own
    @MainActor func testImportedFirmwareAdoptsTheRemovedBuiltInMemory() throws {
        let dir = tempDir()
        let flash = dir.appendingPathComponent("cores")
        try FileManager.default.createDirectory(at: flash, withIntermediateDirectories: true)
        let old = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 13 &+ 1) })
        try FlashFile.write(old, to: flash.appendingPathComponent("oldsynth.bin"), firmwareID: "oldsynth", version: "1.4.5")
        let suite = "rfm-adopt-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let p = CorePlayer(link: nil, slotsDir: "/nonexistent", flashDir: flash, midiDefaults: d)
        defer { p.stop() }
        var info = CoreInfo(id: "rfm1:abc")
        info.kind = "wasm"
        info.coreID = "oldsynth"
        info.name = "Old Synth"
        info.version = "1.5.1"
        let url = flash.appendingPathComponent("rfm1-oldsynth.bin")
        p.takeNewestMemory(info)
        XCTAssertEqual(FlashFile.read(url, expectedSize: 0).data, old, "the built-in one's memory is the .rfm1's now")
        XCTAssertEqual(FlashFile.meta(url)?.version, "1.4.5", "(so the boot sees a version change and watches it)")
        XCTAssertEqual(p.history.list("oldsynth").first?.sha256, FlashFile.sha256(old), "a safety copy first")
        // its own memory now: never replaced again
        try FlashFile.write(Data([1, 2, 3, 4]), to: url, firmwareID: "oldsynth", version: "1.5.1")
        p.takeNewestMemory(info)
        XCTAssertEqual(FlashFile.read(url, expectedSize: 0).data, Data([1, 2, 3, 4]))
    }

    /// a built-in core and its download keep two memory files: the one that starts goes on from the one written last,
    /// with safety copies; never from a newer version's, nor an erased one; Start fresh drops both
    @MainActor
    func testTheMemoryWrittenLastIsTaken() throws {
        let flash = FileManager.default.temporaryDirectory.appendingPathComponent("rfm-newest-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: flash, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: flash) }
        let suite = "rfm-newest-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let p = CorePlayer(link: nil, slotsDir: "/nonexistent", flashDir: flash, midiDefaults: d)
        defer { p.stop() }
        func core(_ version: String, imported: Bool) -> CoreInfo {
            var c = CoreInfo(id: imported ? "rfm1:\(version)" : "synth")
            c.kind = imported ? "wasm" : "native"
            c.coreID = "synth"
            c.name = "Synth"
            c.version = version
            return c
        }
        let mine = flash.appendingPathComponent("synth.bin"), theirs = flash.appendingPathComponent("rfm1-synth.bin")
        func bytes(_ n: UInt8) -> Data { Data((0..<4096).map { UInt8(truncatingIfNeeded: $0) &* 7 &+ n }) }
        func write(_ n: UInt8, _ u: URL, _ version: String, ago: TimeInterval) throws {
            try FlashFile.write(bytes(n), to: u, firmwareID: "synth", version: version, now: Date().addingTimeInterval(-ago))
        }
        func read(_ u: URL) -> Data? { FlashFile.read(u, expectedSize: 0).data }

        // an app update brings 2.0 built in; the 2.0 download was played last
        try write(1, mine, "1.0", ago: 500)
        try write(2, theirs, "2.0", ago: 400)
        p.takeNewestMemory(core("2.0", imported: false))
        XCTAssertEqual(read(mine), bytes(2))
        let kept = Set(p.history.list("synth").map(\.sha256))
        XCTAssertTrue(kept.isSuperset(of: [FlashFile.sha256(bytes(1)), FlashFile.sha256(bytes(2))]), "a safety copy of both")
        // the built-in one played on; a later download goes on from it, not from the old download's file
        try write(3, mine, "2.0", ago: -10)
        p.takeNewestMemory(core("3.0", imported: true))
        XCTAssertEqual(read(theirs), bytes(3))
        // its own is the latest: it stays
        try write(4, theirs, "3.0", ago: -20)
        p.takeNewestMemory(core("3.0", imported: true))
        XCTAssertEqual(read(theirs), bytes(4))
        // an older version doesn't take a newer one's
        p.takeNewestMemory(core("2.0", imported: false))
        XCTAssertEqual(read(mine), bytes(3))
        // nor is an erased one taken
        try FlashFile.write(Data(repeating: 0xFF, count: 4096), to: mine, firmwareID: "synth", version: "2.0", now: Date().addingTimeInterval(60))
        p.takeNewestMemory(core("3.0", imported: true))
        XCTAssertEqual(read(theirs), bytes(4))
        // a small project in a big memory is not an erased one
        var sparse = Data(repeating: 0xFF, count: 1 << 20)
        sparse.replaceSubrange(0..<512, with: bytes(6).prefix(512))
        try FlashFile.write(sparse, to: mine, firmwareID: "synth", version: "2.0", now: Date().addingTimeInterval(90))
        p.takeNewestMemory(core("3.0", imported: true))
        XCTAssertEqual(read(theirs), sparse)
        // saved again unchanged: it keeps its date, so a look at one doesn't make it the latest
        let was = try XCTUnwrap(FlashFile.meta(mine)?.date)
        XCTAssertEqual(FlashFile.changed(sparse, at: mine).timeIntervalSince(was), 0, accuracy: 0.001)
        XCTAssertGreaterThan(abs(FlashFile.changed(bytes(7), at: mine).timeIntervalSince(was)), 30)
        // started as another version, nothing changed: the date stays too
        p.checkVersion(sparse, mine, core("2.1", imported: false))
        XCTAssertEqual(FlashFile.meta(mine)?.version, "2.1")
        XCTAssertEqual(try XCTUnwrap(FlashFile.meta(mine)?.date).timeIntervalSince(was), 0, accuracy: 0.001)
        // Start fresh on the download: the built-in one's doesn't come back
        try write(5, mine, "2.0", ago: 0)
        FlashFile.remove(theirs)
        p.dropOtherMemory(core("3.0", imported: true))
        p.takeNewestMemory(core("3.0", imported: true))
        XCTAssertNil(read(theirs))
        XCTAssertTrue(p.history.list("synth").contains { $0.sha256 == FlashFile.sha256(bytes(5)) })
    }
}
