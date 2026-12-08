import Foundation

/// One workspace's tasks, ported from apps/web/src/lib/board-store.ts (decisions 026, 033).
///
/// - `base` is the last snapshot the server sent. It holds only what this viewer may see.
/// - Pending edits are layered over `base` until the server answers, so a poll that started before
///   an edit never shows the old value again.
/// - A poll whose request started before an edit finished is discarded: its snapshot may predate it.
@MainActor
public final class BoardStore {
    public typealias Patch = @Sendable (TaskView) -> TaskView
    public typealias Fetch = @Sendable (_ etag: String?) async throws(APIError) -> (snapshot: BoardSnapshot, etag: String, raw: Data)?

    public private(set) var base: BoardSnapshot?
    private var etag: String?
    private var pending: [(id: Int, task: String, patch: Patch)] = []
    private var nextId = 1
    private var writes = 0
    private var merged: BoardSnapshot?
    private var inFlight: Task<Void, Never>?
    private var undoStack: [(label: String, run: @MainActor () async -> Void)] = []

    public private(set) var syncing = false
    public private(set) var lastError: APIError?
    public private(set) var lastSyncedAt: Date?

    private let fetch: Fetch
    /// Called after every change the UI should show.
    public var onChange: (() -> Void)?
    /// Called with each new snapshot's raw bytes and ETag, for the disk cache.
    public var onSnapshot: ((Data, String) -> Void)?

    public init(cached: BoardSnapshot?, etag: String?, fetch: @escaping Fetch) {
        self.base = cached
        self.etag = etag
        self.fetch = fetch
    }

    private func emit() {
        merged = nil
        onChange?()
    }

    /// The snapshot with pending edits applied. The same value between changes.
    public var snapshot: BoardSnapshot? {
        if let merged { return merged }
        guard var s = base else { return nil }
        guard !pending.isEmpty, case .linked(var board) = s.board else { merged = base; return base }
        var byTask: [String: [Patch]] = [:]
        for p in pending { byTask[p.task, default: []].append(p.patch) }
        board.tasks = board.tasks.map { t in (byTask[t.id] ?? []).reduce(t) { acc, patch in patch(acc) } }
        s.board = .linked(board)
        merged = s
        return s
    }

    public var linked: LinkedBoard? {
        if case .linked(let b) = snapshot?.board { return b }
        return nil
    }

    /// Fetches a new snapshot if the server has one. Concurrent calls share one request.
    @discardableResult
    public func poll() -> Task<Void, Never> {
        if let inFlight { return inFlight }
        let t = Task { [weak self] in
            guard let self else { return }
            await self.doPoll()
            self.inFlight = nil
        }
        inFlight = t
        return t
    }

    private func doPoll() async {
        let startedAt = writes
        syncing = true
        do {
            let result = try await fetch(etag)
            syncing = false
            if writes != startedAt {
                // An edit finished while this request ran; its answer may not include the edit.
                etag = nil
                lastError = nil
                emit()
                return
            }
            let first = lastSyncedAt == nil
            let hadError = lastError != nil
            lastError = nil
            lastSyncedAt = Date()
            if result == nil && (first || hadError) { emit() }
            if let result {
                base = result.snapshot
                etag = result.etag
                onSnapshot?(result.raw, result.etag)
                emit()
            }
        } catch {
            syncing = false
            let changed = lastError?.code != error.code
            lastError = error
            if changed { emit() }
        }
    }

    /// Applies `patch` at once, then runs `request`. On success the server's task replaces the local
    /// one; on failure the patch is dropped (the edit rolls back) and the error is rethrown.
    @discardableResult
    public func mutate(task: String, patch: @escaping Patch, undo: (label: String, run: @MainActor () async -> Void)? = nil,
                       request: @escaping @Sendable () async throws(APIError) -> TaskView) async throws(APIError) -> TaskView {
        let id = nextId
        nextId += 1
        pending.append((id, task, patch))
        emit()
        defer {
            pending.removeAll { $0.id == id }
            writes += 1
            emit()
        }
        let result = try await request()
        upsert(result)
        if let undo { undoStack.append(undo) }
        return result
    }

    /// Puts a task from a write response into the base snapshot (new or changed).
    public func upsert(_ task: TaskView) {
        guard var s = base, case .linked(var board) = s.board else { return }
        if let i = board.tasks.firstIndex(where: { $0.id == task.id }) { board.tasks[i] = task } else { board.tasks.append(task) }
        s.board = .linked(board)
        base = s
        // The ETag no longer matches what we hold; the next poll must fetch.
        etag = nil
        emit()
    }

    public var canUndo: Bool { !undoStack.isEmpty }

    /// Undoes the newest edit. Returns its label, or nil when there is nothing to undo.
    public func undo() async -> String? {
        guard let entry = undoStack.popLast() else { return nil }
        await entry.run()
        return entry.label
    }
}

/// Decodes a /sync body off the main thread and wraps it for the store.
public func liveFetch(client: APIClient, workspace: String) -> BoardStore.Fetch {
    { @Sendable etag async throws(APIError) in
        guard let (data, newEtag) = try await client.sync(workspace: workspace, etag: etag) else { return nil }
        let decoded = await Task.detached(priority: .userInitiated) { try? APIClient.decode(BoardSnapshot.self, data) }.value
        guard let snapshot = decoded else {
            throw APIError(status: 200, code: "decode", message: "The server sent a board this app does not understand. Update the app.", body: data)
        }
        return (snapshot, newEtag, data)
    }
}
