import Foundation

/// The offline cache (decision 013): the last snapshot, doc list, and docs per server, in
/// ~/Library/Application Support/Gitwork/<server>/. The app paints from it before the network
/// answers, and reads from it while offline. Writes run on one background queue.
public final class CacheStore: @unchecked Sendable {
    public let directory: URL
    private let queue = DispatchQueue(label: "gitwork.cache", qos: .utility)

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: directory.appendingPathComponent("drafts"), withIntermediateDirectories: true)
    }

    /// One folder per server: "gitwork.example.com", "localhost-3000".
    public static func forServer(_ server: URL, root: URL? = nil) -> CacheStore {
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Gitwork")
        var key = server.host ?? "server"
        if let port = server.port { key += "-\(port)" }
        if !server.path.isEmpty && server.path != "/" { key += server.path.replacingOccurrences(of: "/", with: "_") }
        return CacheStore(directory: base.appendingPathComponent(key, isDirectory: true))
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    public func read(_ name: String) -> Data? { try? Data(contentsOf: url(name), options: .mappedIfSafe) }

    public func write(_ name: String, _ data: Data) {
        let target = url(name)
        queue.async { try? data.write(to: target, options: .atomic) }
    }

    public func remove(_ name: String) {
        let target = url(name)
        queue.async { try? FileManager.default.removeItem(at: target) }
    }

    /// Waits for queued writes (tests, and before the app quits).
    public func flush() { queue.sync {} }

    public func removeAll() {
        queue.sync { try? FileManager.default.removeItem(at: directory) }
    }

    // MARK: Typed entries

    public func snapshot(workspace: String) -> (data: Data, etag: String?)? {
        guard let data = read("ws-\(workspace)-sync.json") else { return nil }
        let etag = read("ws-\(workspace)-sync.etag").flatMap { String(data: $0, encoding: .utf8) }
        return (data, etag)
    }

    public func saveSnapshot(workspace: String, data: Data, etag: String) {
        write("ws-\(workspace)-sync.json", data)
        write("ws-\(workspace)-sync.etag", Data(etag.utf8))
    }

    public func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        read(name).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public func save<T: Encodable>(_ value: T, _ name: String) {
        if let data = try? JSONEncoder().encode(value) { write(name, data) }
    }

    static func docKey(workspace: String, repo: String, path: String) -> String {
        // A stable, file-safe name; FNV-1a keeps it short without CryptoKit.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in "\(workspace)\u{0}\(repo)\u{0}\(path)".utf8 {
            hash ^= UInt64(b)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    public func doc(workspace: String, repo: String, path: String) -> Doc? {
        load(Doc.self, "docs/\(Self.docKey(workspace: workspace, repo: repo, path: path)).json")
    }

    public func saveDoc(_ doc: Doc, workspace: String) {
        save(doc, "docs/\(Self.docKey(workspace: workspace, repo: doc.repoNodeId, path: doc.path)).json")
    }
}

/// A doc edit not yet on GitHub (decision 013: doc edits save as local drafts and run the normal
/// conflict check on reconnect). Kept until a save succeeds or the user discards it.
public struct DocDraft: Codable, Sendable, Equatable {
    public var workspace: String
    public var repo: String
    public var path: String
    /// The blob sha the edit started from: the save's conflict check.
    public var baseSha: String
    public var text: String
    public var savedAt: Date
    /// The user asked to save while offline: save it to GitHub on reconnect.
    public var queued: Bool

    public init(workspace: String, repo: String, path: String, baseSha: String, text: String, savedAt: Date = Date(), queued: Bool = false) {
        self.workspace = workspace
        self.repo = repo
        self.path = path
        self.baseSha = baseSha
        self.text = text
        self.savedAt = savedAt
        self.queued = queued
    }
}

extension CacheStore {
    private func draftName(_ workspace: String, _ repo: String, _ path: String) -> String {
        "drafts/\(Self.docKey(workspace: workspace, repo: repo, path: path)).json"
    }

    public func draft(workspace: String, repo: String, path: String) -> DocDraft? {
        load(DocDraft.self, draftName(workspace, repo, path))
    }

    public func saveDraft(_ d: DocDraft) { save(d, draftName(d.workspace, d.repo, d.path)) }

    public func removeDraft(workspace: String, repo: String, path: String) { remove(draftName(workspace, repo, path)) }

    /// Every draft on this server, oldest first.
    public func drafts() -> [DocDraft] {
        flush()
        let dir = directory.appendingPathComponent("drafts")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { try? JSONDecoder().decode(DocDraft.self, from: Data(contentsOf: $0)) }.sorted { $0.savedAt < $1.savedAt }
    }
}
