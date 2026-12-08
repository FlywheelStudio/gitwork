import Foundation
import Testing
@testable import GitworkCore

/// The models decode JSON a real server sent (captured from `pnpm dev` with
/// packages/db/scripts/seed-demo.ts), not shapes written by hand.
@Suite struct DecodeTests {
    static func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)"))
    }

    @Test func decodesASyncSnapshot() throws {
        let s = try APIClient.decode(BoardSnapshot.self, Self.fixture("sync.json"))
        guard case .linked(let b) = s.board else { Issue.record("expected a linked board"); return }
        #expect(b.tasks.count == 4)
        #expect(b.mapping.kanbanFieldId == "F_status")
        #expect(b.fields.first { $0.id == "F_status" }?.options?.count == 4)
        let t = b.tasks[0]
        #expect(t.shortId == "app#1")
        if case .singleSelect(_, let name)? = t.fields["F_status"] { #expect(!name.isEmpty) } else { Issue.record("status missing") }
    }

    @Test func anUnlinkedBoardDecodes() throws {
        let s = try APIClient.decode(BoardSnapshot.self, Data(#"{"role":"member","canWrite":false,"viewer":{"githubLinked":false},"board":{"linked":false}}"#.utf8))
        #expect(s.board == .unlinked)
    }

    @Test func aSnapshotSurvivesTheDiskCacheRoundTrip() throws {
        let s = try APIClient.decode(BoardSnapshot.self, Self.fixture("sync.json"))
        let again = try APIClient.decode(BoardSnapshot.self, JSONEncoder().encode(s))
        #expect(again == s)
    }

    @Test func decodesDocsAndKeepsCRLF() throws {
        let list = try APIClient.decode(DocsList.self, Self.fixture("docs.json"))
        #expect(list.repos.contains { $0.status == "ok" && !$0.files.isEmpty })
        struct W: Decodable { var doc: Doc }
        let doc = try APIClient.decode(W.self, Self.fixture("doc.json")).doc
        #expect(doc.text?.contains("\r\n") == true)
        #expect(DocText.lineSeparator(of: doc.text!) == .crlf)
    }

    @Test func parsesTheErrorEnvelope() throws {
        let http = HTTPURLResponse(url: URL(string: "http://x")!, statusCode: 409, httpVersion: nil, headerFields: nil)!
        let e = APIClient.failure(try Self.fixture("save-error.json"), http)
        #expect(e.code == "github_not_setup")
        #expect(e.message.hasPrefix("The GitHub App"))
    }

    @Test func parsesConflictData() throws {
        let body = Data(#"{"error":{"current":{"sha":"abc","text":"theirs"},"code":"doc_conflict","message":"Someone changed this doc"}}"#.utf8)
        let http = HTTPURLResponse(url: URL(string: "http://x")!, statusCode: 409, httpVersion: nil, headerFields: nil)!
        let e = APIClient.failure(body, http)
        #expect(e.code == "doc_conflict")
        let c = try JSONDecoder().decode(DocConflict.self, from: e.body)
        #expect(c.current.text == "theirs")
    }

    @Test func encodesFieldClearsAsNull() throws {
        let u = APIClient.TaskUpdate(fields: ["F": .singleSelect("o"), "G": nil])
        let json = String(data: try JSONEncoder().encode(u), encoding: .utf8)!
        #expect(json.contains(#""G":null"#))
        #expect(json.contains(#""optionId":"o""#))
        #expect(!json.contains("title"))
    }

    @Test func cacheStoresDraftsAndSnapshots() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gw-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = CacheStore.forServer(URL(string: "https://gw.example.com:8443")!, root: dir)
        #expect(cache.directory.lastPathComponent == "gw.example.com-8443")
        let before = cache.drafts().count
        cache.saveDraft(DocDraft(workspace: "w", repo: "r", path: "a.md", baseSha: "s", text: "a\r\nb"))
        cache.saveSnapshot(workspace: "w", data: Data("{}".utf8), etag: "\"e\"")
        cache.flush()
        #expect(cache.drafts().count == before + 1)
        #expect(cache.draft(workspace: "w", repo: "r", path: "a.md")?.text == "a\r\nb")
        #expect(cache.snapshot(workspace: "w")?.etag == "\"e\"")
        cache.removeDraft(workspace: "w", repo: "r", path: "a.md")
        cache.flush()
        #expect(cache.drafts().count == before)
    }
}
