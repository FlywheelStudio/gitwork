import Foundation
import Testing
@testable import GitworkCore

func makeTask(_ id: String, title: String = "Task", status: String? = nil) -> TaskView {
    TaskView(id: id, kind: "issue", title: title, state: "open", stateReason: nil, number: 1,
             repo: RepoRef(nodeId: "R", fullName: "o/r"), url: nil, labels: [], assignees: [],
             fields: status.map { ["F": .singleSelect(optionId: $0, name: $0)] } ?? [:],
             parentId: nil, blockedBy: [], updatedAt: "2026-01-01T00:00:00Z")
}

func makeSnapshot(_ tasks: [TaskView]) -> BoardSnapshot {
    BoardSnapshot(role: "member", canWrite: true, viewer: .init(githubLinked: true), board: .linked(LinkedBoard(
        board: .init(title: "B", url: "", available: true), repos: [], fields: [],
        mapping: FieldMapping(kanbanFieldId: "F"), tasks: tasks, lastRepoNodeId: nil)))
}

/// A scripted /sync: each call takes the next answer.
actor FakeSync {
    var answers: [(BoardSnapshot, String)?]
    var etags: [String?] = []
    var gate: CheckedContinuation<Void, Never>?
    var held = false

    init(_ answers: [(BoardSnapshot, String)?]) { self.answers = answers }

    func next(_ etag: String?) async -> (BoardSnapshot, String)? {
        etags.append(etag)
        if held { await withCheckedContinuation { gate = $0 } }
        return answers.isEmpty ? nil : answers.removeFirst()
    }

    func hold() { held = true }
    func release() { held = false; gate?.resume(); gate = nil }
    func seen() -> [String?] { etags }
}

@MainActor
func store(_ cached: BoardSnapshot?, _ fake: FakeSync) -> BoardStore {
    BoardStore(cached: cached, etag: "e0") { @Sendable etag async throws(APIError) in
        guard let (s, e) = await fake.next(etag) else { return nil }
        return (s, e, Data())
    }
}

@MainActor
@Suite struct BoardStoreTests {
    @Test func paintsFromTheCacheBeforeAnyRequest() {
        let s = store(makeSnapshot([makeTask("a")]), FakeSync([]))
        #expect(s.linked?.tasks.map(\.id) == ["a"])
    }

    @Test func aPollWithA304KeepsTheSnapshotAndSendsTheETag() async {
        let fake = FakeSync([nil])
        let s = store(makeSnapshot([makeTask("a")]), fake)
        await s.poll().value
        #expect(await fake.seen() == ["e0"])
        #expect(s.linked?.tasks.count == 1)
    }

    @Test func aPollReplacesTheBase() async {
        let fake = FakeSync([(makeSnapshot([makeTask("a"), makeTask("b")]), "e1"), nil])
        let s = store(makeSnapshot([makeTask("a")]), fake)
        await s.poll().value
        #expect(s.linked?.tasks.count == 2)
        await s.poll().value
        #expect(await fake.seen() == ["e0", "e1"])
    }

    @Test func concurrentPollsShareOneRequest() async {
        let fake = FakeSync([nil])
        let s = store(makeSnapshot([]), fake)
        let a = s.poll(), b = s.poll()
        await a.value
        await b.value
        #expect(await fake.seen().count == 1)
    }

    @Test func anEditShowsAtOnceAndTheServerAnswerReplacesIt() async throws {
        let s = store(makeSnapshot([makeTask("a", title: "Old")]), FakeSync([]))
        var during: String?
        let server = makeTask("a", title: "New (server)")
        _ = try await s.mutate(task: "a", patch: { var t = $0; t.title = "New"; return t }) { @Sendable () async throws(APIError) in
            server
        }
        during = s.linked?.tasks.first?.title
        #expect(during == "New (server)")
    }

    @Test func aRefusedEditRollsBack() async {
        let s = store(makeSnapshot([makeTask("a", title: "Old")]), FakeSync([]))
        var sawOptimistic = false
        s.onChange = { if s.linked?.tasks.first?.title == "New" { sawOptimistic = true } }
        do {
            _ = try await s.mutate(task: "a", patch: { var t = $0; t.title = "New"; return t }) { @Sendable () async throws(APIError) -> TaskView in
                throw APIError(status: 403, code: "forbidden", message: "No", body: Data())
            }
            Issue.record("expected a throw")
        } catch {
            #expect(error.code == "forbidden")
        }
        #expect(sawOptimistic)
        #expect(s.linked?.tasks.first?.title == "Old")
    }

    @Test func aPollThatStartedBeforeAnEditFinishedIsDiscarded() async throws {
        let stale = makeSnapshot([makeTask("a", title: "Stale")])
        let fake = FakeSync([(stale, "e1"), nil])
        let s = store(makeSnapshot([makeTask("a", title: "Old")]), fake)
        await fake.hold()
        let poll = s.poll()
        // Let the poll reach the fake.
        while await fake.seen().isEmpty { await Task.yield() }
        _ = try await s.mutate(task: "a", patch: { var t = $0; t.title = "Mine"; return t }) { @Sendable () async throws(APIError) in
            makeTask("a", title: "Mine")
        }
        await fake.release()
        await poll.value
        #expect(s.linked?.tasks.first?.title == "Mine")
        // The next poll fetches without an ETag.
        await s.poll().value
        #expect(await fake.seen().last == .some(nil))
    }

    @Test func anOfflineErrorKeepsTheCachedBoard() async {
        let s = BoardStore(cached: makeSnapshot([makeTask("a")]), etag: nil) { @Sendable _ async throws(APIError) in
            throw APIError.offline(URLError(.notConnectedToInternet))
        }
        await s.poll().value
        #expect(s.lastError?.isOffline == true)
        #expect(s.linked?.tasks.count == 1)
    }
}
