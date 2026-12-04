// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// fb1, wide screens (remotefm1format docs/CAPABILITIES.md "Wide screens") through the engine: Fixtures/fb_cart.rfm1
// (fb_cart.c) lists five sizes; it boots at 240 x 240, takes the host's size between calls, and its picture (corner
// squares red, green, blue, yellow) shows where each pixel landed. fb_cart_noscreens.rfm1 has no "screens" list.

import Foundation
import RFMCore
import XCTest
@testable import RFMKit

final class WideScreenTests: XCTestCase {
    static func fixture(_ name: String) -> String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
    }

    private func engine(_ name: String = "fb_cart.rfm1") throws -> OpaquePointer {
        let e = try XCTUnwrap(rfme_new(nil))
        var err = [CChar](repeating: 0, count: 512)
        guard rfme_load_wasm(e, Self.fixture(name), &err, 512) != 0 else {
            rfme_free(e)
            throw NSError(domain: "wasm", code: 1, userInfo: [NSLocalizedDescriptionKey: String(cString: err)])
        }
        XCTAssertEqual(rfme_boot(e, nil, 0), 1)
        rfme_set_clock(e, Int32(RFME_CLOCK_CALLER))
        return e
    }

    private func run(_ e: OpaquePointer, ms: Int = 200) {
        var a = rfme_audio_t()
        for _ in 0..<(ms / 5) { rfme_run_ms(e, 5, &a) }
    }

    private func screens(_ e: OpaquePointer) -> [[Int]] {
        var wh = [UInt16](repeating: 0, count: 16)
        let n = Int(rfme_screens(e, &wh, 8))
        return (0..<min(n, 8)).map { [Int(wh[2 * $0]), Int(wh[2 * $0 + 1])] }
    }

    /// the screen as published: its size and pixels (RGBA)
    private func shot(_ e: OpaquePointer) -> (w: Int, h: Int, rgba: [UInt8]) {
        var rgba = [UInt8](repeating: 0, count: 480 * 320 * 4)
        var w: UInt32 = 0, h: UInt32 = 0
        _ = rfme_preview_screen(e, 0, &rgba, 480 * 320, &w, &h)
        return (Int(w), Int(h), rgba)
    }

    private func px(_ s: (w: Int, h: Int, rgba: [UInt8]), _ x: Int, _ y: Int) -> [UInt8] {
        let o = (y * s.w + x) * 4
        return Array(s.rgba[o..<o + 3])
    }

    private let red: [UInt8] = [255, 0, 0], green: [UInt8] = [0, 255, 0], blue: [UInt8] = [0, 0, 255]
    private let yellow: [UInt8] = [255, 255, 0]

    func testItsSizesAndTheSquareAtBoot() throws {
        let e = try engine()
        defer { rfme_free(e) }
        XCTAssertEqual(screens(e), [[480, 272], [400, 240], [320, 240], [480, 320], [240, 240]])
        run(e)
        let s = shot(e)
        XCTAssertEqual([s.w, s.h], [240, 240])
        XCTAssertEqual(px(s, 4, 4), red)
        XCTAssertEqual(px(s, 235, 235), yellow)
    }

    func testTheSizeAskedForIsDrawn() throws {
        let e = try engine()
        defer { rfme_free(e) }
        run(e)
        rfme_screen_want(e, 480, 272)
        run(e)
        var s = shot(e)
        XCTAssertEqual([s.w, s.h], [480, 272])
        XCTAssertEqual(px(s, 4, 4), red)
        XCTAssertEqual(px(s, 475, 4), green)
        XCTAssertEqual(px(s, 4, 267), blue)
        XCTAssertEqual(px(s, 475, 267), yellow)

        // the old 240 x 240 preview: the wide picture scaled into it, centred on black (480 x 272 -> 240 x 136)
        var sq = [UInt8](repeating: 9, count: 240 * 240 * 4)
        _ = rfme_preview(e, 0, &sq)
        XCTAssertEqual(Array(sq[0..<3]), [0, 0, 0], "above the picture: black")
        let top = (240 - 136) / 2
        XCTAssertEqual(Array(sq[((top + 2) * 240 + 2) * 4..<((top + 2) * 240 + 2) * 4 + 3]), red)

        // back to the square: the panel's lcd again
        rfme_screen_want(e, 240, 240)
        run(e)
        s = shot(e)
        XCTAssertEqual([s.w, s.h], [240, 240])
        XCTAssertEqual(px(s, 235, 4), green)
    }

    func testASizeNotInItsListIsTheSquare() throws {
        let e = try engine()
        defer { rfme_free(e) }
        rfme_screen_want(e, 300, 240)
        run(e)
        let s = shot(e)
        XCTAssertEqual([s.w, s.h], [240, 240])
    }

    func testWithoutAListTheRecordsLargest() throws {
        let e = try engine("fb_cart_noscreens.rfm1")
        defer { rfme_free(e) }
        XCTAssertEqual(screens(e), [[480, 320], [240, 240]])
        rfme_screen_want(e, 480, 320)
        run(e)
        XCTAssertEqual([shot(e).w, shot(e).h], [480, 320])
    }

    func testAFirmwareWithoutFb1HasNoSizes() throws {
        let e = try engine("aout_cart.rfm1")
        defer { rfme_free(e) }
        XCTAssertEqual(screens(e), [])
        rfme_screen_want(e, 480, 272)
        run(e)
        XCTAssertEqual([shot(e).w, shot(e).h], [240, 240])
    }

    func testAPowerCycleStartsSquareAndAsksAgain() throws {
        let e = try engine()
        defer { rfme_free(e) }
        rfme_screen_want(e, 400, 240)
        run(e)
        XCTAssertEqual([shot(e).w, shot(e).h], [400, 240])
        var err = [CChar](repeating: 0, count: 256)
        XCTAssertEqual(rfme_power_cycle(e, &err, 256), 1, String(cString: err))
        rfme_set_clock(e, Int32(RFME_CLOCK_CALLER))
        run(e)
        XCTAssertEqual([shot(e).w, shot(e).h], [400, 240], "the host's size kept: asked again after the boot")
    }

    /// the user's FM-1 as the panel (the fake unit): 240 x 240 while its session runs, the host's size once detached
    func testSquareWhileAnFM1MirrorsIt() throws {
        var cfg = rfmc_cfg_t()
        cfg.backend = Int32(RFMC_FAKE)
        cfg.fps = 20
        let link = try XCTUnwrap("RFMKit wide".withCString { hn in
            cfg.host_name = hn
            return rfmc_new(&cfg)
        })
        defer { rfmc_free(link) }
        let e = try XCTUnwrap(rfme_new(link))
        defer { rfme_free(e) }
        var err = [CChar](repeating: 0, count: 512)
        XCTAssertEqual(rfme_load_wasm(e, Self.fixture("fb_cart.rfm1"), &err, 512), 1, String(cString: err))
        XCTAssertEqual(rfme_boot(e, nil, 0), 1)
        rfme_set_clock(e, Int32(RFME_CLOCK_CALLER))
        rfme_attach(e, 1)
        rfmc_start(link)
        rfme_screen_want(e, 480, 272)
        func until(_ seconds: Double, _ ok: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                run(e, ms: 20)
                if ok() { return true }
                Thread.sleep(forTimeInterval: 0.01)
            }
            return false
        }
        XCTAssertTrue(until(3) {
            var st = rfmc_status_t()
            rfmc_status(link, &st)
            return Int(st.state) == RFMC_CONNECTED
        }, "no session")
        run(e, ms: 300)
        XCTAssertEqual([shot(e).w, shot(e).h], [240, 240], "the FM-1 shows 240 x 240: the firmware draws that")
        rfme_attach(e, 0)
        XCTAssertTrue(until(2) { self.shot(e).w == 480 }, "detached: the host's size")
    }
}

/// the faceplate's wide layouts (FaceplateLayout, the approved "Fantasy CFW screens" boards) and the size picking
final class WideLayoutTests: XCTestCase {
    typealias L = FaceplateLayout
    let aspects: [CGFloat] = [480.0 / 272, 400.0 / 240, 320.0 / 240, 480.0 / 320]

    func testTheBezelKeepsTheScreensShape() {
        for a in aspects {
            let d = L.bezel(aspect: a, maxW: 358, maxH: 226)
            XCTAssertLessThanOrEqual(d.width, 358)
            XCTAssertLessThanOrEqual(d.height, 226)
            let p = L.bezelPad(d.width, d.height)
            XCTAssertEqual((d.width - 2 * p) / (d.height - 2 * p), a, accuracy: 0.03, "aspect \(a)")
        }
    }

    func testSquareIsTodaysLayout() {
        for k in L.Kind.allCases {
            let a = L.full(k), b = L.full(k, aspect: 1)
            XCTAssertEqual(a.display, b.display)
            XCTAssertEqual(a.displaySize, b.displaySize)
            XCTAssertNil(b.displayHeight)
            XCTAssertEqual(b.buttons.cols, 6)
        }
    }

    /// nothing runs into the display or off the reference frame
    func testTheWideLayoutsFit() {
        for k in L.Kind.allCases {
            for a in aspects {
                let f = L.full(k, aspect: a)
                let d = CGRect(x: f.display.x, y: f.display.y, width: f.displaySize, height: f.displayHeight ?? 0)
                XCTAssertGreaterThan(d.width / d.height, 1.2, "\(k) \(a)")
                XCTAssertLessThanOrEqual(d.maxX, k.ref.width, "\(k) \(a)")
                let bw = CGRect(x: f.buttons.x, y: f.buttons.y, width: f.buttons.size.width, height: f.buttons.size.height)
                XCTAssertFalse(bw.intersects(d), "\(k) \(a): the buttons")
                XCTAssertLessThanOrEqual(bw.maxX, k.ref.width + 1, "\(k) \(a): the buttons' right")
                XCTAssertFalse(f.keybed.intersects(d), "\(k) \(a): the keybed")
                XCTAssertLessThanOrEqual(f.keybed.maxY, k.ref.height, "\(k) \(a): the keybed's bottom")
                if !k.landscape {
                    XCTAssertGreaterThan(f.main.y, d.maxY, "\(k) \(a): MAIN below the display")
                    XCTAssertGreaterThanOrEqual(f.keybed.height, 120, "\(k) \(a): room for the keys")
                } else if case .row(let x, _, let w, _, _) = f.kn {
                    XCTAssertGreaterThan(x, d.maxX, "\(k) \(a): KN beside the display")
                    XCTAssertGreaterThan(w, 200, "\(k) \(a): KN's room")
                }
            }
        }
        XCTAssertEqual(L.full(.padPortrait, aspect: 480.0 / 272).buttons.cols, 3)
        XCTAssertEqual(L.full(.phonePortrait, aspect: 480.0 / 272).buttons.cols, 6)
    }

    func testTheControlsDisplayStaysInItsPlace() {
        for landscape in [false, true] {
            let sq = L.controls(landscape: landscape), w = L.controls(landscape: landscape, aspect: 480.0 / 272)
            XCTAssertEqual(w.displaySize, sq.displaySize, accuracy: 1)
            XCTAssertLessThan(w.displayHeight ?? 999, sq.displaySize)
            XCTAssertGreaterThanOrEqual(w.display.y, sq.display.y)
        }
    }

    /// the first size the display shows with a device pixel or more per firmware pixel
    func testPicking() {
        let sizes = [CGSize(width: 480, height: 272), CGSize(width: 400, height: 240), CGSize(width: 320, height: 240),
                     CGSize(width: 240, height: 240)]
        let phone: (CGSize) -> CGSize = { z in
            L.full(.phonePortrait, aspect: z.width / z.height).displayRect(L.Mapper(ref: L.Kind.phonePortrait.ref,
                                                                                    size: CGSize(width: 390, height: 844))).size
        }
        XCTAssertEqual(L.pickScreen(sizes, pixelsPerPoint: 3, display: phone), sizes[0])
        // (at 1.2 pixels a point: 480 x 272's 338 points inside are 405 pixels, too few; 400 x 240's are enough)
        XCTAssertEqual(L.pickScreen(sizes, pixelsPerPoint: 1.2, display: phone), sizes[1])
        XCTAssertEqual(L.pickScreen(sizes, pixelsPerPoint: 0.5, display: phone), sizes[3], "none: 240 x 240")
        XCTAssertEqual(L.pickScreen([], pixelsPerPoint: 3, display: phone), CGSize(width: 240, height: 240))
        // a list with 240 x 240 first: that, at any size
        XCTAssertEqual(L.pickScreen([sizes[3], sizes[0]], pixelsPerPoint: 3, display: phone), sizes[3])
    }
}

