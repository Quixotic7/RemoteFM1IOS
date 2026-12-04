// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// Firmware roulette on the Firmware page (the logic: FirmwareRoulette.swift). The page header's dice brings it up: a
// big dice, a reel of thumbnails with a frame on the centre cell, and the two pools (Catalog, Downloaded) with their
// counts. A tap spins the reel for about a second; it stops on the pick, which then plays (downloaded first when it
// isn't here). A download that fails shakes the reel red, the firmware before keeps playing, and Spin again is offered.

import SwiftUI

public struct FirmwareRoulettePanel: View {
    public typealias Item = FirmwareRoulette.Item
    let catalog: [Item]
    let downloaded: [Item]
    let current: String?                        // the firmware id playing
    let currentName: String
    let progress: FirmwareStore.Progress?
    let play: @MainActor (Item) async -> Bool
    let spinAtStart: Bool
    let forcePick: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mode = FirmwareRoulette.mode()
    @State private var recent = FirmwareRoulette.recent()
    @State private var strip: [Item] = []
    @State private var at = 0
    @State private var busy = false
    @State private var rolling = false
    @State private var msg: Msg?
    @State private var bad = false
    @State private var shakes: CGFloat = 0

    enum Msg: Equatable { case getting(Item), ok(String), bad(String), info(String) }

    static let cell: CGFloat = 50, gap: CGFloat = 6
    static var step: CGFloat { cell + gap }
    static let red = Color(red: 1, green: 0.36, blue: 0.36)

    /// spinAtStart: one spin once it shows; forcePick: the firmware id it lands on (DEBUG screenshots)
    public init(catalog: [Item], downloaded: [Item], current: String?, currentName: String,
                progress: FirmwareStore.Progress?, spinAtStart: Bool = false, forcePick: String? = nil,
                play: @escaping @MainActor (Item) async -> Bool) {
        self.catalog = catalog
        self.downloaded = downloaded
        self.current = current
        self.currentName = currentName
        self.progress = progress
        self.spinAtStart = spinAtStart
        self.forcePick = forcePick
        self.play = play
    }

    private var now: FirmwareRoulette.Mode { FirmwareRoulette.modeNow(mode, downloaded: downloaded.count) }
    private var pool: [Item] { now == .down ? downloaded : catalog }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                die
                reel
                chips
            }
            if let msg { message(msg).padding(.top, 10).transition(.opacity) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(
            LinearGradient(colors: [Palette.sheetAccent.opacity(0.16), Palette.sheetRaised], startPoint: .topLeading,
                           endPoint: UnitPoint(x: 0.7, y: 1))))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.sheetLine, lineWidth: 1))
        .onAppear { if strip.isEmpty { idle() } }
        .onChange(of: catalog.count) { if !busy { idle() } }
        .task { if spinAtStart { try? await Task.sleep(for: .seconds(1.5)); await spin() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Firmware roulette")
    }

    // MARK: parts

    private var die: some View {
        Button { Task { await spin() } } label: {
            // (turns while the reel runs; upright again when it stops)
            TimelineView(.animation(paused: !rolling || reduceMotion)) { t in
                Image(systemName: "die.face.5").font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Palette.sheetBackground)
                    .rotationEffect(.degrees(rolling && !reduceMotion
                                             ? t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.5) * 720 : 0))
            }
        }
        .buttonStyle(PressDown())
        .accessibilityLabel("Spin: play a random firmware")
    }

    private var reel: some View {
        GeometryReader { g in
            HStack(spacing: Self.gap) {
                ForEach(Array(strip.enumerated()), id: \.offset) { _, f in
                    FirmwareThumb(id: f.id, name: f.name, corner: 10).frame(width: Self.cell, height: Self.cell)
                }
            }
            .fixedSize()
            .offset(x: g.size.width / 2 - Self.cell / 2 - CGFloat(at) * Self.step)
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
        }
        .frame(height: 64)
        .background(Palette.sheetBackground)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(bad ? Self.red : Palette.sheetAccent, lineWidth: 2)
            .frame(width: Self.cell + 8, height: Self.cell + 8))
        .modifier(Shake(n: shakes))
        .accessibilityHidden(true)
    }

    private var chips: some View {
        VStack(spacing: 6) {
            chip(.cat, "Catalog", catalog.count)
            chip(.down, "Downloaded", downloaded.count)
        }
        .fixedSize()
    }

    private func chip(_ m: FirmwareRoulette.Mode, _ title: String, _ n: Int) -> some View {
        let on = m == now
        return Button {
            mode = m
            FirmwareRoulette.setMode(m)
            if !busy { idle() }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                Spacer(minLength: 0)
                Text("\(n)").opacity(0.8)
            }
            .font(RFMFonts.ui(12, 700))
            .foregroundStyle(on ? Palette.sheetBackground : Palette.sheetMuted)
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(on ? Palette.sheetAccent : Palette.sheetBackground))
        }
        .buttonStyle(.plain)
        .disabled(n == 0)
        .opacity(n == 0 ? 0.4 : 1)
        .accessibilityLabel("\(title), \(n)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func message(_ m: Msg) -> some View {
        let green = Color(red: 0.62, green: 0.93, blue: 0.75)
        let (text, fg, bg): (String, Color, Color) = switch m {
        case .getting(let f): ("Getting \(f.name)\(percent(f).map { " · \($0)%" } ?? "")", green, Color.green.opacity(0.12))
        case .ok(let n): (n, green, Color.green.opacity(0.12))
        case .bad(let t): (t, Color(red: 1, green: 0.76, blue: 0.76), Self.red.opacity(0.14))
        case .info(let t): (t, Palette.sheetMuted, Palette.sheetBackground)
        }
        HStack(spacing: 10) {
            if case .getting(let f) = m { ring(f).frame(width: 16, height: 16) }
            if case .ok = m { Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)) }
            Text(text).font(RFMFonts.ui(14, 600)).lineLimit(2)
            Spacer(minLength: 0)
            if case .bad = m {
                Button("Spin again") { Task { await spin() } }
                    .font(RFMFonts.ui(13, 700)).foregroundStyle(Color(red: 0.23, green: 0.09, blue: 0.09))
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(Capsule().fill(Color(red: 1, green: 0.76, blue: 0.76)))
                    .buttonStyle(.plain)
            }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(bg))
        .accessibilityElement(children: .combine)
    }

    private func fraction(_ f: Item) -> Double? { progress?.id == f.id ? progress?.fraction : nil }
    private func percent(_ f: Item) -> Int? { fraction(f).map { Int(($0 * 100).rounded()) } }

    private func ring(_ f: Item) -> some View {
        ZStack {
            Circle().stroke(lineWidth: 2.5).opacity(0.25)
            Circle().trim(from: 0, to: max(0.04, fraction(f) ?? 0.04)).stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: fraction(f))
        }
    }

    // MARK: spinning

    /// the reel at rest: the pool's first few
    private func idle() {
        strip = Array(pool.prefix(7))
        at = min(3, max(0, strip.count / 2))
    }

    private func spin() async {
        guard !busy else { return }
        let list = pool
        withAnimation { bad = false }
        guard let f = list.first(where: { $0.id == forcePick }) ?? FirmwareRoulette.pick(list, current: current, recent: recent) else {
            withAnimation { msg = .info(list.isEmpty ? "Nothing to spin." : "Only the one playing is here.") }
            return
        }
        busy = true
        recent = FirmwareRoulette.remember(recent, f.id)
        FirmwareRoulette.setRecent(recent)
        withAnimation { msg = nil }
        // the reel: 26 from the pool, the pick, two after it; the pick lands under the frame
        let any = { list.randomElement() ?? f }
        strip = (0..<26).map { _ in any() } + [f, any(), any()]
        at = 3
        if reduceMotion {
            at = 26
        } else {
            rolling = true
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.timingCurve(0.12, 0.72, 0.2, 1, duration: 1.1)) { at = 26 }
            try? await Task.sleep(for: .milliseconds(1100))
            rolling = false
        }
        if !f.installed { withAnimation { msg = .getting(f) } }
        let ok = await play(f)
        busy = false
        if ok {
            withAnimation { msg = .ok(f.name) }
        } else {
            let keeps = currentName.isEmpty ? "" : " \(currentName) keeps playing."
            withAnimation { msg = .bad("Couldn't get \(f.name).\(keeps)"); bad = true }
            if !reduceMotion { withAnimation(.linear(duration: 0.35)) { shakes += 1 } }
        }
    }
}

/// the big dice's up-down press
private struct PressDown: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        let p = c.isPressed
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.35)).offset(y: p ? 1 : 4)
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.sheetAccent).offset(y: p ? 3 : 0)
            c.label.offset(y: p ? 3 : 0)
        }
        .frame(width: 64, height: 64)
        .padding(.bottom, 4)
        .animation(.easeOut(duration: 0.08), value: p)
        .contentShape(Rectangle())
    }
}

/// a side-to-side shake, once per step of n
private struct Shake: GeometryEffect {
    var n: CGFloat
    var animatableData: CGFloat {
        get { n }
        set { n = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 5 * sin(n * .pi * 4), y: 0))
    }
}

/// the dice button in the Firmware page's header: brings the roulette up and puts it away
public struct RouletteHeaderButton: View {
    let on: Bool
    let action: () -> Void
    public init(on: Bool, action: @escaping () -> Void) {
        self.on = on
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            Image(systemName: "die.face.5").font(.system(size: 19, weight: .semibold))
                .foregroundStyle(on ? Palette.sheetBackground : Palette.sheetAccent)
                .frame(width: 38, height: 38)
                .background(Circle().fill(on ? Palette.sheetAccent : Palette.sheetSurface))
                .overlay(Circle().strokeBorder(on ? Color.clear : Palette.sheetBorder, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Hide firmware roulette" : "Firmware roulette")
    }
}
