// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// The firmware update prompt (the owner, 2026-12-11: players kept running old firmware without knowing an update was
// out): when a firmware starts in the standalone app (not the AU), and Get firmware has a newer version of it, one
// question: download it? "Not now" is remembered per firmware and version, so only a newer release asks again.

import Foundation

public struct FirmwareUpdatePrompt: Equatable, Sendable {
    public var id: String                       // the firmware's (Get firmware's entry)
    public var name: String
    public var have: String                     // the version running
    public var version: String                  // the version out

    static let skippedKey = "firmwareUpdate.skipped."

    /// what to ask when `running` starts, nil: nothing newer (or a built-in core already has the newest). files: the
    /// imported firmware; builtIn: the cores built into the app
    public static func make(running c: CoreInfo, available: [AvailableFirmware], files: [ImportedFirmware],
                            builtIn: [CoreInfo]) -> FirmwareUpdatePrompt? {
        guard let e = available.first(where: { $0.id == c.firmwareID }), !e.builtIn(builtIn) else { return nil }
        switch e.state(files) {
        case .update:                                       // (a newer version, or a rebuild of the same one)
            break
        case .notInstalled where !c.imported && FirmwareVersion.less(c.version, e.version):
            break                                           // (a built-in core older than the catalog's)
        default:
            return nil
        }
        return FirmwareUpdatePrompt(id: e.id, name: e.displayName, have: c.version, version: e.version)
    }

    public var title: String { "\(name) update" }

    public var message: String {
        let out = have == version ? "A new build of \(name) \(version) is out." : "\(name) \(version) is out. You have \(have)."
        return out + " Download it now? Your sounds carry over, and a safety copy of the current memory is kept first."
    }

    /// "Not now" was picked for this version before
    public func skipped(_ d: UserDefaults = .standard) -> Bool { d.string(forKey: Self.skippedKey + id) == version }
    public func skip(_ d: UserDefaults = .standard) { d.set(version, forKey: Self.skippedKey + id) }
}
