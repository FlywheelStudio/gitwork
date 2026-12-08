import AppKit
import GitworkCore

/// The signed-in session: one server, one user, the open workspace, its store and docs.
///
/// CPU rule: nothing runs while the app is in the background. The sync poll (every 5 s, as on the
/// web) and the doc presence heartbeat run only while the app is active, and both fire at once when
/// it becomes active again.
@MainActor
final class AppModel {
    static let pollInterval: TimeInterval = 5

    let server: URL
    private(set) var client: APIClient
    let cache: CacheStore
    private(set) var me: Me?
    private(set) var workspace: WorkspaceSummary?
    private(set) var store: BoardStore?
    private(set) var docs: DocsList?
    private(set) var offline = false

    /// Fired when the board, docs, workspace or connection state changes.
    var onChange: (() -> Void)?
    var onSignedOut: (() -> Void)?

    private var pollTimer: Timer?
    private var active = false

    init(server: URL, token: String) {
        self.server = server
        self.client = APIClient(server: server, token: token)
        self.cache = CacheStore.forServer(server)
        // Paint from the cache first: no network before the first frame.
        me = cache.load(Me.self, "me.json")
        if let me { selectWorkspace(Self.preferredWorkspace(in: me.workspaces), refresh: false) }
    }

    private static func preferredWorkspace(in list: [WorkspaceSummary]) -> WorkspaceSummary? {
        let saved = UserDefaults.standard.string(forKey: "workspace")
        return list.first { $0.id == saved } ?? list.first
    }

    // MARK: Lifecycle

    /// Checks the session and the workspace list. A 401 signs out.
    func start() {
        Task {
            do {
                let fresh = try await client.me()
                if fresh.user.id != me?.user.id && me != nil {
                    // A different person on this server: drop the old one's cache.
                    cache.removeAll()
                }
                me = fresh
                cache.save(fresh, "me.json")
                if workspace == nil || !fresh.workspaces.contains(where: { $0.id == workspace?.id }) {
                    selectWorkspace(Self.preferredWorkspace(in: fresh.workspaces))
                }
                setOffline(false)
                onChange?()
            } catch {
                if error.isUnauthenticated { signOut(callServer: false) } else { setOffline(error.isOffline) }
            }
        }
    }

    func selectWorkspace(_ ws: WorkspaceSummary?, refresh: Bool = true) {
        workspace = ws
        UserDefaults.standard.set(ws?.id, forKey: "workspace")
        guard let ws else { store = nil; docs = nil; onChange?(); return }
        let cached = cache.snapshot(workspace: ws.id)
        let snapshot = cached.flatMap { try? APIClient.decode(BoardSnapshot.self, $0.data) }
        let store = BoardStore(cached: snapshot, etag: snapshot == nil ? nil : cached?.etag, fetch: liveFetch(client: client, workspace: ws.id))
        let cache = self.cache
        store.onSnapshot = { data, etag in cache.saveSnapshot(workspace: ws.id, data: data, etag: etag) }
        store.onChange = { [weak self, weak store] in
            guard let self, let store else { return }
            if let e = store.lastError, e.isUnauthenticated { self.signOut(callServer: false); return }
            self.setOffline(store.lastError?.isOffline == true)
            self.onChange?()
        }
        self.store = store
        docs = cache.load(DocsList.self, "ws-\(ws.id)-docs.json")
        onChange?()
        if refresh {
            store.poll()
            loadDocs()
        }
    }

    func loadDocs() {
        guard let ws = workspace else { return }
        Task {
            do {
                var list = try await client.docs(workspace: ws.id)
                if list.repos.contains(where: { $0.status == "unsynced" }) {
                    // Decision 038: opening Docs loads repos that never synced.
                    try? await client.refreshDocs(workspace: ws.id)
                    list = try await client.docs(workspace: ws.id)
                }
                guard workspace?.id == ws.id else { return }
                if list != docs {
                    docs = list
                    cache.save(list, "ws-\(ws.id)-docs.json")
                    onChange?()
                }
            } catch {
                setOffline(error.isOffline)
            }
        }
    }

    private func setOffline(_ value: Bool) {
        let wasOffline = offline
        guard value != offline else { return }
        offline = value
        onChange?()
        if wasOffline && !value { DraftSync.shared.flush(model: self) }
    }

    // MARK: Activity

    func appBecameActive() {
        active = true
        store?.poll()
        pollTimer?.invalidate()
        let t = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.store?.poll() }
        }
        // Tolerance lets macOS coalesce wake-ups with other timers.
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    func appResignedActive() {
        active = false
        pollTimer?.invalidate()
        pollTimer = nil
    }

    var isActive: Bool { active }

    // MARK: Sign-out

    func signOut(callServer: Bool = true) {
        pollTimer?.invalidate()
        pollTimer = nil
        let client = self.client
        if callServer { Task { await client.signOut() } }
        Keychain.removeToken(for: server)
        // Cached boards and docs are this user's view: never leave them for the next person.
        cache.removeAll()
        UserDefaults.standard.removeObject(forKey: "workspace")
        onSignedOut?()
    }
}
