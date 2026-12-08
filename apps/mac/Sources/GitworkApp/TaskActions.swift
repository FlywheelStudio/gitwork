import AppKit
import GitworkCore

/// Task edits (decision 027): each shows at once through BoardStore.mutate and rolls back if the
/// server refuses. Bulk edits run one by one, as on the web.
@MainActor
final class TaskActions {
    private let model: AppModel
    var onError: ((String) -> Void)?
    var onNotice: ((String) -> Void)?

    init(model: AppModel) { self.model = model }

    private var context: (store: BoardStore, client: APIClient, ws: String)? {
        guard let store = model.store, let ws = model.workspace else { return nil }
        return (store, model.client, ws.id)
    }

    var canWrite: Bool { model.store?.snapshot?.canWrite == true }

    /// Sets a single-select field (status, priority) on every task. nil clears it.
    func setOption(_ tasks: [TaskView], field: FieldView, optionId: String?) {
        guard canWrite, let c = context else { return onError?("Your role cannot edit tasks.") ?? () }
        let name = field.options?.first { $0.id == optionId }?.name ?? ""
        for t in tasks {
            let previous = BoardGrouping.optionId(of: t, field: field)
            if previous == optionId { continue }
            let fieldId = field.id
            let value: FieldValue? = optionId.map { .singleSelect(optionId: $0, name: name) }
            let input: FieldInput? = optionId.map { .singleSelect($0) }
            let taskId = t.id
            let client = c.client, ws = c.ws
            Task {
                do {
                    try await c.store.mutate(task: taskId, patch: { var x = $0; x.fields[fieldId] = value; return x },
                                             undo: ("Set \(field.name.lowercased())", {
                                                 self.setOption([t], field: field, optionId: previous)
                                             })) { @Sendable () async throws(APIError) in
                        try await client.updateTask(workspace: ws, id: taskId, .init(fields: [fieldId: input]))
                    }
                } catch {
                    onError?(error.message)
                }
            }
        }
    }

    func toggleState(_ t: TaskView) {
        guard canWrite, let c = context else { return onError?("Your role cannot edit tasks.") ?? () }
        guard t.kind == "issue" else { return onError?("Draft items are edited on GitHub.") ?? () }
        let close = !t.isClosed
        let id = t.id, client = c.client, ws = c.ws
        Task {
            do {
                try await c.store.mutate(task: id, patch: { var x = $0; x.state = close ? "closed" : "open"; return x },
                                         undo: (close ? "Close" : "Reopen", {
                                             if let now = self.model.store?.linked?.tasks.first(where: { $0.id == id }) { self.toggleState(now) }
                                         })) { @Sendable () async throws(APIError) in
                    try await client.updateTask(workspace: ws, id: id, .init(state: close ? "closed" : "open", stateReason: .some(close ? "completed" : "reopened")))
                }
            } catch {
                onError?(error.message)
            }
        }
    }

    func setTitle(_ t: TaskView, _ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != t.title else { return }
        guard canWrite, let c = context else { return onError?("Your role cannot edit tasks.") ?? () }
        let id = t.id, client = c.client, ws = c.ws, old = t.title
        Task {
            do {
                try await c.store.mutate(task: id, patch: { var x = $0; x.title = trimmed; return x },
                                         undo: ("Rename", {
                                             if let now = self.model.store?.linked?.tasks.first(where: { $0.id == id }) { self.setTitle(now, old) }
                                         })) { @Sendable () async throws(APIError) in
                    try await client.updateTask(workspace: ws, id: id, .init(title: trimmed))
                }
            } catch {
                onError?(error.message)
            }
        }
    }

    func create(title: String, repo: String, statusField: FieldView?, optionId: String?) async -> TaskView? {
        guard let c = context else { return nil }
        let fields: [String: FieldInput?]? = statusField.flatMap { f in optionId.map { [f.id: .singleSelect($0)] } }
        do {
            let task = try await c.client.createTask(workspace: c.ws, repo: repo, title: title, body: nil, fields: fields)
            c.store.upsert(task)
            return task
        } catch {
            onError?(error.message)
            return nil
        }
    }

    func undo() {
        guard let store = model.store else { return }
        Task {
            if let label = await store.undo() { onNotice?("Undid: \(label)") } else { onNotice?("Nothing to undo.") }
        }
    }

    // MARK: Copy

    func copy(_ s: String, what: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        onNotice?("Copied \(what)")
    }

    func appURL(_ t: TaskView) -> String {
        guard let ws = model.workspace else { return "" }
        let id = t.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? t.id
        return model.server.absoluteString + "/w/\(ws.id)/tasks/\(id)"
    }
}
