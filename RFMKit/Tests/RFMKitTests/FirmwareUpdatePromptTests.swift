// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// The firmware update prompt: asked for an older imported or built-in firmware, not for the newest, not when a built-in
// core already has the newest, not for a firmware Get firmware doesn't list; "Not now" per version.

import Foundation
import XCTest
@testable import RFMKit

final class FirmwareUpdatePromptTests: XCTestCase {
    private func entry(_ id: String, _ v: String, sha: String = "new") -> AvailableFirmware {
        var e = AvailableFirmware(id: id)
        e.name = "Stallion"
        e.version = v
        e.downloads = [.init(url: URL(string: "https://example.com/\(id).rfm1")!, feed: "test", sha256: sha, size: 1,
                             fileName: "\(id)-\(v).rfm1")]
        return e
    }

    private func file(_ id: String, _ v: String, sha: String) -> ImportedFirmware {
        ImportedFirmware(sha256: sha, coreID: id, name: "Stallion", version: v, license: "", fileSize: 1)
    }

    private func imported(_ f: ImportedFirmware) -> CoreInfo {
        var c = CoreInfo(id: f.key)
        c.kind = "wasm"
        c.coreID = f.coreID
        c.version = f.version
        c.sha256 = f.sha256
        return c
    }

    private func builtIn(_ id: String, _ v: String) -> CoreInfo {
        var c = CoreInfo(id: id)
        c.version = v
        return c
    }

    func testOlderImportedAsks() throws {
        let old = file("stallion", "1.1", sha: "old")
        let u = try XCTUnwrap(FirmwareUpdatePrompt.make(running: imported(old), available: [entry("stallion", "1.2")],
                                                        files: [old], builtIn: []))
        XCTAssertEqual(u.id, "stallion")
        XCTAssertEqual(u.have, "1.1")
        XCTAssertEqual(u.version, "1.2")
        XCTAssertEqual(u.title, "Stallion update")
        XCTAssertTrue(u.message.hasPrefix("Stallion 1.2 is out. You have 1.1."))
    }

    func testNewestDoesNotAsk() {
        let cur = file("stallion", "1.2", sha: "new")
        XCTAssertNil(FirmwareUpdatePrompt.make(running: imported(cur), available: [entry("stallion", "1.2")],
                                               files: [cur], builtIn: []))
        // (an older file kept beside the newest, played on purpose: the newest is here, nothing to download)
        let old = file("stallion", "1.1", sha: "old")
        XCTAssertNil(FirmwareUpdatePrompt.make(running: imported(old), available: [entry("stallion", "1.2")],
                                               files: [old, cur], builtIn: []))
    }

    func testRebuildOfTheSameVersionAsks() throws {
        let old = file("stallion", "1.2", sha: "old")
        let u = try XCTUnwrap(FirmwareUpdatePrompt.make(running: imported(old), available: [entry("stallion", "1.2")],
                                                        files: [old], builtIn: []))
        XCTAssertTrue(u.message.hasPrefix("A new build of Stallion 1.2 is out."))
    }

    func testBuiltIn() {
        let core = builtIn("remotefm1", "1.0")
        XCTAssertNotNil(FirmwareUpdatePrompt.make(running: core, available: [entry("remotefm1", "1.1")], files: [],
                                                  builtIn: [core]))
        let same = builtIn("remotefm1", "1.1")
        XCTAssertNil(FirmwareUpdatePrompt.make(running: same, available: [entry("remotefm1", "1.1")], files: [],
                                               builtIn: [same]))
    }

    func testNotListedDoesNotAsk() {
        let old = file("stallion", "1.1", sha: "old")
        XCTAssertNil(FirmwareUpdatePrompt.make(running: imported(old), available: [entry("felucca", "2.0")],
                                               files: [old], builtIn: []))
    }

    func testNotNowPerVersion() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "FirmwareUpdatePromptTests"))
        d.removePersistentDomain(forName: "FirmwareUpdatePromptTests")
        let u = FirmwareUpdatePrompt(id: "stallion", name: "Stallion", have: "1.1", version: "1.2")
        XCTAssertFalse(u.skipped(d))
        u.skip(d)
        XCTAssertTrue(u.skipped(d))
        var next = u
        next.version = "1.3"
        XCTAssertFalse(next.skipped(d))
    }
}
