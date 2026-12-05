// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 RemoteFM1 contributors
// Get firmware (PLAN.md section 9): the .rfm1 files the app can download, from a list of feeds.
//
//   a feed       a URL the app reads: a site catalog (remotefm1.com/catalog.json: firmwares[], those with an rfm1
//                object can be downloaded, its file relative to the catalog's URL) or a GitHub release (the API's
//                releases/latest: its <id>-<version>.rfm1 assets, with size and sha256 digest). More feeds (a firmware
//                author's own) are more entries in FirmwareFeed.defaults
//   the ids      a firmware goes by its manifest's id. The site gives some another one (the Hub's: krisjangle, the
//                manifest's kris_jangle): FeedSnapshot.manifestIDs takes the id from its file
//   the merge    one entry per firmware id: its newest version (FirmwareVersion), the downloads of that version from
//                every feed kept as alternatives; names, authors and descriptions filled in from a site catalog's
//                entry of the same id
//   the state    an entry against the imported files (ImportedFirmware: the manifest's id and version): Install,
//                Installed, or Update when every file of that id is older
//
// FirmwareStore (FirmwareStore.swift) fetches, caches, downloads and installs.

import Foundation

/// version order: dot parts as numbers ("1.6.1" < "1.6.10", "1.0" == "1.0.0"), a pre-release below its release
/// ("0.12.0-beta.12" < "0.12.0"), pre-release parts as semver compares them; a leading "v" and "+build" ignored
public enum FirmwareVersion {
    public static func less(_ a: String, _ b: String) -> Bool { compare(a, b) == .orderedAscending }

    public static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let (ac, ap) = split(a), (bc, bp) = split(b)
        let r = parts(ac, bc, pad: true)
        if r != .orderedSame { return r }
        switch (ap.isEmpty, bp.isEmpty) {
        case (true, true): return .orderedSame
        case (true, false): return .orderedDescending
        case (false, true): return .orderedAscending
        case (false, false): return parts(ap, bp, pad: false)
        }
    }

    static func split(_ v: String) -> (String, String) {
        var s = Substring(v.trimmingCharacters(in: .whitespaces))
        if s.first == "v" || s.first == "V" { s = s.dropFirst() }
        if let plus = s.firstIndex(of: "+") { s = s[..<plus] }
        guard let dash = s.firstIndex(of: "-") else { return (String(s), "") }
        return (String(s[..<dash]), String(s[s.index(after: dash)...]))
    }

    /// pad: a missing part counts as 0 (the release part); else fewer parts sort first (semver's pre-release)
    static func parts(_ a: String, _ b: String, pad: Bool) -> ComparisonResult {
        let x = a.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let y = b.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        for i in 0..<max(x.count, y.count) {
            if i >= x.count || i >= y.count {
                guard pad else { return x.count < y.count ? .orderedAscending : .orderedDescending }
                let r = one(i < x.count ? x[i] : "0", i < y.count ? y[i] : "0")
                if r != .orderedSame { return r }
                continue
            }
            let r = one(x[i], y[i])
            if r != .orderedSame { return r }
        }
        return .orderedSame
    }

    static func one(_ a: String, _ b: String) -> ComparisonResult {
        switch (Int(a), Int(b)) {
        case let (x?, y?): x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
        case (.some, nil): .orderedAscending             // (a number below a word, as semver)
        case (nil, .some): .orderedDescending
        case (nil, nil): a.compare(b, options: .numeric)
        }
    }
}

/// a place the app reads the list from
public struct FirmwareFeed: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case site       // a catalog.json like remotefm1.com's
        case github     // a GitHub release (api.github.com/repos/<owner>/<repo>/releases/latest)
        case catalog    // RemoteFM1FW's catalog/catalog.json: card text and a thumbnail by manifest id (no downloads)
    }

    public var kind: Kind
    public var url: URL
    public var name: String                 // what the footer calls it

    public var id: String { url.absoluteString }

    public init(kind: Kind, url: URL, name: String) {
        self.kind = kind
        self.url = url
        self.name = name
    }

    public static let remotefm1 = FirmwareFeed(kind: .site, url: URL(string: "https://remotefm1.com/catalog.json")!,
                                               name: "remotefm1.com")
    public static let releases = FirmwareFeed(
        kind: .github, url: URL(string: "https://api.github.com/repos/Quixotic7/RemoteFM1FW/releases/latest")!,
        name: "the RemoteFM1FW releases on GitHub")
    /// every RemoteFM1FW release, newest first (the older versions; read when a page needs them, not with the feeds)
    public static let allReleases = URL(string: "https://api.github.com/repos/Quixotic7/RemoteFM1FW/releases?per_page=100")!

    /// RemoteFM1FW's card text and thumbnails (catalog/SCHEMA.md); its images sit beside it in images/
    public static let fwCatalog = FirmwareFeed(
        kind: .catalog, url: URL(string: "https://raw.githubusercontent.com/Quixotic7/RemoteFM1FW/main/catalog/catalog.json")!,
        name: "the RemoteFM1FW catalog")
    /// the feeds the app reads, in order (the first one's details win, a later one fills what it left empty)
    public static let defaults = [remotefm1, releases, fwCatalog]
}

/// a firmware the app can download
public struct AvailableFirmware: Codable, Sendable, Hashable, Identifiable {
    public struct Download: Codable, Sendable, Hashable {
        public var url: URL
        public var feed: String             // the feed's name
        public var sha256: String           // lower-case hex; "" when the feed gives none
        public var size: Int                // 0 when the feed gives none
        public var fileName: String
    }

    public var id: String                   // the firmware's id (its manifest's)
    public var name = ""
    public var version = ""
    public var author = ""
    public var category = ""
    public var summary = ""                 // one line
    public var about = ""                   // the description
    public var license = ""
    public var sourceURL = ""
    public var site = ""
    /// (the site catalog's `editor`) the firmware's own web editor / manager page; "" none
    public var editor = ""
    /// (RemoteFM1FW's catalog) the thumbnail's address; "" none
    public var image = ""
    /// (RemoteFM1FW's catalog) the firmware's USB MIDI port name, which its editor looks for; "" not given
    public var port = ""
    public var repo = ""                    // "owner/name" on GitHub
    public var beta = false
    /// a Fantasy CFW (the catalogs' "virtual"; the file's manifest is the authority once installed)
    public var isVirtual = false
    /// (remotefm1.com's rfm1 "ain") audio in: 0 none or not said, 1 wants it, 2 needs it (the manifest's, once installed)
    public var audioIn = 0
    public var downloads: [Download] = []   // the same version from each feed, the first tried first
    /// (the RemoteFM1FW releases) when this version was first released; nil: not known
    public var released: Date?

    public init(id: String) { self.id = id }

    private enum CodingKeys: String, CodingKey {
        case id, name, version, author, category, summary, about, license, sourceURL, site, editor, image, repo, beta, isVirtual, downloads
        case released, port, audioIn
    }

    /// (a cache from an older build lacks the newer fields: those take their defaults)
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        func s(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil ?? "" }
        name = s(.name); version = s(.version); author = s(.author); category = s(.category); summary = s(.summary)
        about = s(.about); license = s(.license); sourceURL = s(.sourceURL); site = s(.site); editor = s(.editor)
        image = s(.image)
        port = s(.port)
        repo = s(.repo)
        beta = (try? c.decodeIfPresent(Bool.self, forKey: .beta)) ?? nil ?? false
        isVirtual = (try? c.decodeIfPresent(Bool.self, forKey: .isVirtual)) ?? nil ?? false
        downloads = (try? c.decodeIfPresent([Download].self, forKey: .downloads)) ?? nil ?? []
        released = (try? c.decodeIfPresent(Date.self, forKey: .released)) ?? nil
        audioIn = (try? c.decodeIfPresent(Int.self, forKey: .audioIn)) ?? nil ?? 0
    }

    public var size: Int { downloads.first { $0.size > 0 }?.size ?? 0 }
    public var sha256: String { downloads.first { !$0.sha256.isEmpty }?.sha256 ?? "" }
    public var fileName: String { downloads.first?.fileName ?? "\(id)-\(version).rfm1" }
    public var displayName: String { name.isEmpty ? Self.name(fromID: id) : name }

    /// "coralflower" -> "Coralflower"
    public static func name(fromID id: String) -> String { id.prefix(1).uppercased() + id.dropFirst() }

    /// the empty fields taken from o (a site catalog's entry for this id, or another feed's). otherVersion: o
    /// describes another version (its source link then is the repo's, not that version's tag)
    mutating func fill(from o: AvailableFirmware, sameVersion: Bool) {
        func take(_ k: WritableKeyPath<AvailableFirmware, String>) { if self[keyPath: k].isEmpty { self[keyPath: k] = o[keyPath: k] } }
        take(\.name); take(\.author); take(\.category); take(\.summary); take(\.about); take(\.license)
        take(\.site); take(\.repo); take(\.editor); take(\.image); take(\.port)
        if sourceURL.isEmpty {
            sourceURL = sameVersion || o.repo.isEmpty ? o.sourceURL : "https://github.com/\(o.repo)"
        }
        if sameVersion && o.beta { beta = true }
        if o.isVirtual { isVirtual = true }
        audioIn = max(audioIn, o.audioIn)
    }

    /// RemoteFM1FW's catalog entry's card text and image over what another feed said
    mutating func takeCatalog(_ c: AvailableFirmware) {
        if !c.summary.isEmpty { summary = c.summary }
        if !c.about.isEmpty { about = c.about }
        if !c.image.isEmpty { image = c.image }
        if !c.editor.isEmpty { editor = c.editor }
        if !c.port.isEmpty { port = c.port }
        if c.isVirtual { isVirtual = true }
    }
}

/// what an entry is to this device
public enum InstallState: Equatable, Sendable {
    case notInstalled
    case installed(String)                  // the version here
    case update(String)                     // the newest version here, older than the entry's

    public var installedVersion: String? {
        switch self {
        case .notInstalled: nil
        case .installed(let v), .update(let v): v
        }
    }
}

extension AvailableFirmware {
    /// against the imported files: the same file, else the newest valid file of the same id
    public func state(_ files: [ImportedFirmware]) -> InstallState {
        let shas = Set(downloads.map(\.sha256).filter { !$0.isEmpty })
        let here = files.filter { $0.error == nil && ($0.coreID == id || shas.contains($0.sha256)) }
        if let f = here.first(where: { shas.contains($0.sha256) }) { return .installed(f.version) }
        guard let newest = here.max(by: { FirmwareVersion.less($0.version, $1.version) }) else { return .notInstalled }
        if FirmwareVersion.less(newest.version, version) { return .update(newest.version) }
        // the same version, another file: a rebuild (RemoteFM1FW keeps a firmware's own version when only the
        // .rfm1 glue changed, e.g. the faster screen of 2026-11-02; the SHA-256 tells): offered as an update
        if !shas.isEmpty, FirmwareVersion.compare(newest.version, version) == .orderedSame { return .update(newest.version) }
        return .installed(newest.version)
    }

    /// a built-in core of this id, of this version or newer (not offered: the built-in one runs natively)
    public func builtIn(_ cores: [CoreInfo]) -> Bool {
        cores.contains { !$0.imported && $0.firmwareID == id && !FirmwareVersion.less($0.version, version) }
    }
}

/// one feed as last read
public struct FeedSnapshot: Codable, Sendable, Equatable {
    public var feed: FirmwareFeed
    public var fetched: Date
    public var firmware: [AvailableFirmware]            // the downloadable ones
    public var details: [String: AvailableFirmware]     // a site catalog: every firmware's details by id (no downloads)
    /// a GitHub release's tag and title ("current 2026-11-07": changes with each publish; the catalog images key on
    /// it); nil: not a release, or a cache from an older build
    public var release: String?

    public init(feed: FirmwareFeed, fetched: Date, firmware: [AvailableFirmware], details: [String: AvailableFirmware] = [:],
                release: String? = nil) {
        self.feed = feed
        self.fetched = fetched
        self.firmware = firmware
        self.details = details
        self.release = release
    }

    /// the site catalogs' entries under their manifest's id, where the site gives another (the Hub's krisjangle): the
    /// id of the release file with the same SHA-256, else the one in the entry's own file name (so also with the
    /// releases offline or at another version). Never by how alike two ids look; an id the site already has for
    /// another firmware isn't taken. The snapshots (and their cache) keep the site's ids
    static func manifestIDs(_ snaps: [FeedSnapshot]) -> [FeedSnapshot] {
        var bySHA: [String: Set<String>] = [:]
        for s in snaps where s.feed.kind == .github {
            for e in s.firmware where !e.sha256.isEmpty { bySHA[e.sha256, default: []].insert(e.id) }
        }
        return snaps.map { s in
            guard s.feed.kind == .site else { return s }
            var s = s
            for (i, e) in s.firmware.enumerated() {
                let same = bySHA[e.sha256] ?? []
                guard !same.contains(e.id), let id = same.count == 1 ? same.first : idAndVersion(e.fileName)?.0,
                      id != e.id, s.details[id] == nil, !s.firmware.contains(where: { $0.id == id }) else { continue }
                s.firmware[i].id = id
                if var d = s.details.removeValue(forKey: e.id) { d.id = id; s.details[id] = d }
            }
            return s
        }
    }

    /// every snapshot's details as one, by id: the first feed's entry, its empty fields filled from the later ones;
    /// RemoteFM1FW's catalog's text and image always (the owner: "Always use the Catalog descriptions and thumbnails")
    public static func details(_ feeds: [FeedSnapshot]) -> [String: AvailableFirmware] {
        let snaps = manifestIDs(feeds)
        var out: [String: AvailableFirmware] = [:]
        for s in snaps {
            for (k, v) in s.details {
                if var have = out[k] { have.fill(from: v, sameVersion: false); out[k] = have } else { out[k] = v }
            }
        }
        for s in snaps where s.feed.kind == .catalog {
            for (k, v) in s.details { out[k]?.takeCatalog(v) }
        }
        return out
    }

    public struct ParseError: Error, Equatable {}

    /// a feed's response read (a firmware whose fields don't parse is left out)
    public static func parse(_ data: Data, feed: FirmwareFeed, fetched: Date = Date()) throws -> FeedSnapshot {
        let dec = JSONDecoder()
        switch feed.kind {
        case .site:
            guard let j = try? dec.decode(SiteJSON.self, from: data) else { throw ParseError() }
            var list: [AvailableFirmware] = [], details: [String: AvailableFirmware] = [:]
            for case let f? in j.firmwares.map(\.value) where !f.id.isEmpty {
                var e = AvailableFirmware(id: f.id)
                e.name = f.name ?? ""
                e.version = f.version ?? ""
                e.author = f.authorFull ?? f.author ?? ""
                e.category = f.category ?? ""
                e.summary = f.tag ?? ""
                e.about = f.what ?? f.blurb ?? ""
                e.license = f.license ?? ""
                e.sourceURL = f.source ?? ""
                e.site = f.site ?? ""
                e.editor = f.editor ?? ""
                e.repo = f.repo ?? ""
                e.beta = f.beta ?? false
                e.isVirtual = f.virtual ?? f.rfm1?.virtual ?? false
                e.audioIn = ["wants": 1, "needs": 2][f.rfm1?.ain ?? ""] ?? 0
                details[f.id] = e
                guard let r = f.rfm1, let path = r.url ?? r.file, let url = URL(string: path, relativeTo: feed.url)?.absoluteURL
                else { continue }
                if let v = r.version, !v.isEmpty, v != e.version {
                    e.version = v
                    e.beta = v.contains("-")
                    if !e.repo.isEmpty { e.sourceURL = "https://github.com/\(e.repo)" }
                }
                if let a = r.authors, !a.isEmpty, f.authorFull == nil { e.author = a.joined(separator: ", ") }
                e.downloads = [.init(url: url, feed: feed.name, sha256: (r.sha256 ?? "").lowercased(), size: r.size ?? 0,
                                     fileName: r.fileName ?? url.lastPathComponent)]
                list.append(e)
            }
            return FeedSnapshot(feed: feed, fetched: fetched, firmware: list, details: details)
        case .github:
            guard let j = try? dec.decode(ReleaseJSON.self, from: data) else { throw ParseError() }
            var list: [AvailableFirmware] = []
            for a in j.assets {
                guard let (id, version) = Self.idAndVersion(a.name), let url = URL(string: a.browser_download_url) else { continue }
                var e = AvailableFirmware(id: id)
                e.version = version
                let d = a.digest ?? ""
                e.downloads = [.init(url: url, feed: feed.name, sha256: d.hasPrefix("sha256:") ? String(d.dropFirst(7)).lowercased() : "",
                                     size: a.size ?? 0, fileName: a.name)]
                list.append(e)
            }
            // (RemoteFM1FW since 2026-11-06: Latest is a rolling release tagged "current", updated in place and titled
            // with the dated tag of its last publish; tag and title together change with every publish)
            let key = [j.tag_name, j.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            return FeedSnapshot(feed: feed, fetched: fetched, firmware: list, release: key.isEmpty ? nil : key)
        case .catalog:
            guard let j = try? dec.decode(FWCatalogJSON.self, from: data) else { throw ParseError() }
            var details: [String: AvailableFirmware] = [:]
            for (id, item) in j.firmwares {
                guard let f = item.value, !id.isEmpty else { continue }
                var e = AvailableFirmware(id: id)
                e.name = f.name ?? ""
                e.author = f.author ?? ""
                e.category = f.category ?? ""
                e.summary = f.tag ?? ""
                e.about = f.what ?? ""
                e.site = f.site ?? ""
                if let u = f.editor.flatMap(URL.init(string:)), u.scheme == "https" { e.editor = u.absoluteString }
                e.port = f.port ?? ""
                e.beta = f.beta ?? false
                e.isVirtual = f.virtual ?? false
                if let i = f.image, let u = URL(string: i, relativeTo: feed.url)?.absoluteURL, u.scheme == "https" {
                    e.image = u.absoluteString
                }
                details[id] = e
            }
            return FeedSnapshot(feed: feed, fetched: fetched, firmware: [], details: details)
        }
    }

    /// every version in a list of GitHub releases (newest release first): by id, one entry a version (the newest
    /// release's file), newest version first
    public static func versions(_ data: Data, feed: String) throws -> [String: [AvailableFirmware]] {
        guard let list = try? JSONDecoder().decode([Lossy<ReleaseJSON>].self, from: data) else { throw ParseError() }
        var out: [String: [AvailableFirmware]] = [:]
        let iso = ISO8601DateFormatter()
        // (not the rolling "current" release: everything in it is also in a dated one, and its date would overwrite
        // each newer version's)
        for case let r? in list.map(\.value) where !(r.draft ?? false) && r.tag_name != "current" {
            let published = r.published_at.flatMap { iso.date(from: $0) }
            for a in r.assets {
                guard let (id, version) = idAndVersion(a.name), let url = URL(string: a.browser_download_url),
                      url.scheme == "https" else { continue }
                // (newest release first, the releases cumulative: an older release with this version moves its date back)
                if let i = out[id]?.firstIndex(where: { $0.version == version }) {
                    if let p = published { out[id]![i].released = p }
                    continue
                }
                var e = AvailableFirmware(id: id)
                e.version = version
                e.beta = version.contains("-")
                e.released = published
                let d = a.digest ?? ""
                e.downloads = [.init(url: url, feed: feed, sha256: d.hasPrefix("sha256:") ? String(d.dropFirst(7)).lowercased() : "",
                                     size: a.size ?? 0, fileName: a.name)]
                out[id, default: []].append(e)
            }
        }
        for k in out.keys { out[k]?.sort { FirmwareVersion.less($1.version, $0.version) } }
        return out
    }

    /// "<id>-<version>.rfm1" (the id may hold dashes: the version starts at the first "-" before a digit)
    static func idAndVersion(_ name: String) -> (String, String)? {
        guard name.lowercased().hasSuffix(".rfm1") else { return nil }
        let stem = name.dropLast(5)
        var i = stem.startIndex
        while let dash = stem[i...].firstIndex(of: "-") {
            let next = stem.index(after: dash)
            if next < stem.endIndex, stem[next].isNumber || (stem[next] == "v" && stem.index(after: next) < stem.endIndex
                                                             && stem[stem.index(after: next)].isNumber) {
                let id = String(stem[..<dash]).lowercased()
                return id.isEmpty ? nil : (id, String(stem[next...]))
            }
            i = next
        }
        return nil
    }

    /// every feed's list as one: one entry per id, its newest version; the same version from several feeds keeps
    /// each download (in feed order); details filled in from the site catalogs. Sorted by name
    public static func merge(_ feeds: [FeedSnapshot]) -> [AvailableFirmware] {
        let snaps = manifestIDs(feeds)
        let details = Self.details(snaps)
        var out: [String: AvailableFirmware] = [:]
        for s in snaps {
            for var e in s.firmware {
                if let d = details[e.id] {
                    e.fill(from: d, sameVersion: FirmwareVersion.compare(d.version, e.version) == .orderedSame)
                }
                guard var have = out[e.id] else {
                    out[e.id] = e
                    continue
                }
                switch FirmwareVersion.compare(e.version, have.version) {
                case .orderedDescending:
                    e.fill(from: have, sameVersion: false)
                    out[e.id] = e
                case .orderedSame:
                    for d in e.downloads where !have.downloads.contains(where: { $0.url == d.url }) { have.downloads.append(d) }
                    have.fill(from: e, sameVersion: true)
                    out[e.id] = have
                case .orderedAscending:
                    have.fill(from: e, sameVersion: false)
                    out[e.id] = have
                }
            }
        }
        var catalog: [String: AvailableFirmware] = [:]
        for s in snaps where s.feed.kind == .catalog { for (k, v) in s.details where catalog[k] == nil { catalog[k] = v } }
        return out.values.map { e in
            var e = e
            if let c = catalog[e.id] { e.takeCatalog(c) }
            if e.name.isEmpty { e.name = AvailableFirmware.name(fromID: e.id) }
            if e.version.contains("-") { e.beta = true }
            return e
        }
        .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }
}

/// a value that may not decode (left out, not the whole list)
private struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from d: Decoder) throws { value = try? T(from: d) }
}

/// remotefm1.com/catalog.json (the fields used)
private struct SiteJSON: Decodable {
    var firmwares: [Lossy<Item>]

    struct Item: Decodable {
        var id: String
        var name, version, author, authorFull, category, tag, what, blurb, license, source, repo, site, editor: String?
        var beta, virtual: Bool?
        var rfm1: RFM1?
    }

    struct RFM1: Decodable {
        var file, url, sha256, version, fileName, sourceUrl, ain: String?
        var size: Int?
        var virtual: Bool?
        var authors: [String]?
    }
}

/// a GitHub release (the fields used)
private struct ReleaseJSON: Decodable {
    var tag_name: String?
    var name: String?                           // (the rolling "current" release: titled with its latest dated tag)
    var draft: Bool?
    var published_at: String?
    var assets: [Asset]

    struct Asset: Decodable {
        var name: String
        var size: Int?
        var digest: String?
        var browser_download_url: String
    }
}

/// RemoteFM1FW's catalog/catalog.json, schema 1 (the fields used)
private struct FWCatalogJSON: Decodable {
    var firmwares: [String: Lossy<Item>]

    struct Item: Decodable {
        var name, tag, what, category, author, site, image, editor, port: String?
        var beta, virtual: Bool?
    }
}
