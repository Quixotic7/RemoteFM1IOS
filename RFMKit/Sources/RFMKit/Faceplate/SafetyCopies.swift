// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// PLAN.md section 18 step 1 in the sheet (the app's Firmware and States pages, the AU's): Start fresh… asked again
// inline, and the Safety copies list (date, reason) with Restore, asked again inline.

#if os(iOS)
import SwiftUI

/// a question on its own lines, then Cancel and the red button (longer than SheetConfirm's one line)
struct SheetAsk: View {
    let question: String
    let action: String
    let cancel: () -> Void
    let confirm: () -> Void
    /// another answer, above the two (the States page: "Get 0.28 and load")
    var other: (title: String, action: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).font(RFMFonts.ui(13, 600)).foregroundStyle(Palette.sheetText)
                .fixedSize(horizontal: false, vertical: true)
            if let other {
                HStack {
                    Spacer(minLength: 0)
                    SheetButton(other.title, accent: true, action: other.action)
                }
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                SheetButton("Cancel", action: cancel)
                Button(action: confirm) {
                    Text(action).font(RFMFonts.ui(14, 700)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 44)
                        .background(Capsule().fill(SheetConfirm.red))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

/// "Start fresh…" (the firmware's memory started over): a row; tapped, the question in its place
public struct ResetFirmwareRow: View {
    let name: String
    var divider = true
    let reset: () -> Void
    @Binding var asking: Bool

    public init(name: String, asking: Binding<Bool>, divider: Bool = true, reset: @escaping () -> Void) {
        self.name = name
        _asking = asking
        self.divider = divider
        self.reset = reset
    }

    public var body: some View {
        Group {
            if asking {
                SheetAsk(question: "Start \(name) fresh, with a clean memory? The current memory is kept in Safety copies first.",
                         action: "Start fresh", cancel: { withAnimation { asking = false } },
                         confirm: { withAnimation { asking = false }; reset() })
            } else {
                SheetRow("Start fresh…", divider: false, chevron: false) { withAnimation { asking = true } }
            }
        }
        .overlay(alignment: .bottom) { if divider { Palette.sheetLine.frame(height: 1) } }
    }
}

/// the safety copies of a firmware, newest first: date, reason, Restore (asked again)
public struct SafetyCopiesList: View {
    let copies: [FlashHistory.Snapshot]
    let restore: (FlashHistory.Snapshot) -> Void
    @Binding var asking: String?

    public init(copies: [FlashHistory.Snapshot], asking: Binding<String?>,
                restore: @escaping (FlashHistory.Snapshot) -> Void) {
        self.copies = copies
        _asking = asking
        self.restore = restore
    }

    public var body: some View {
        if copies.isEmpty {
            SheetNote("No safety copies yet: one is kept before an update, a delete, a reset or a restore, and every "
                      + "few minutes while the memory changes.")
        } else {
            SheetList {
                ForEach(Array(copies.enumerated()), id: \.element.id) { i, s in
                    let divider = i < copies.count - 1
                    if asking == s.id {
                        SheetAsk(question: "Restore the copy of \(Self.date(s.date))? A copy of the current memory is kept first.",
                                 action: "Restore", cancel: { withAnimation { asking = nil } },
                                 confirm: { withAnimation { asking = nil }; restore(s) })
                            .overlay(alignment: .bottom) { if divider { Palette.sheetLine.frame(height: 1) } }
                    } else {
                        row(s, divider: divider)
                    }
                }
            }
        }
    }

    private func row(_ s: FlashHistory.Snapshot, divider: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.date(s.date)).font(RFMFonts.ui(15, 600)).foregroundStyle(Palette.sheetText).lineLimit(1)
                Text(s.reason + (s.version.isEmpty ? "" : " · \(s.version)"))
                    .font(RFMFonts.ui(12, 500)).foregroundStyle(Palette.sheetMuted2).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button { withAnimation { asking = s.id } } label: {
                Text("Restore").font(RFMFonts.ui(14, 700)).foregroundStyle(Palette.sheetAccent)
                    .padding(.horizontal, 6).frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Restore the copy of \(Self.date(s.date))")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { if divider { Palette.sheetLine.frame(height: 1) } }
    }

    static func date(_ d: Date) -> String { d.formatted(date: .abbreviated, time: .shortened) }
}
#endif

#if os(iOS)
/// (section 18 step 4) a firmware came up after a version change with an empty memory: the copy from before, offered
public struct WipedMemoryCard: View {
    let copy: FlashHistory.Snapshot
    let firmware: String
    let answer: (Bool) -> Void

    public init(copy: FlashHistory.Snapshot, firmware: String, answer: @escaping (Bool) -> Void) {
        self.copy = copy
        self.firmware = firmware
        self.answer = answer
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(firmware) started with an empty memory").font(RFMFonts.ui(16, 700)).foregroundStyle(Palette.sheetText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("This version may not read what \(copy.version.isEmpty ? "the last version" : copy.version) saved. "
                 + "Your memory from before the update is kept: restore it, or keep the new one.")
                .font(RFMFonts.ui(13)).foregroundStyle(Palette.sheetMuted2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SheetButton("Restore it", accent: true) { answer(true) }
                SheetButton("Keep the new one") { answer(false) }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.sheetBackground.opacity(0.98)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.sheetAccent, lineWidth: 1.5))
        .padding(.horizontal, 16)
        .environment(\.colorScheme, .dark)
    }
}
#endif
