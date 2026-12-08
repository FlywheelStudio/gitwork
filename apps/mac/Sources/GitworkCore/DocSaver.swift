import Foundation

/// What happened to a doc save (decision 036: one commit, conflict check, pull request fallback).
public enum DocSaveOutcome: Sendable, Equatable {
    /// On GitHub. `sha` is the new blob: the base for the next save.
    case committed(sha: String)
    /// A protected branch: the edit went to a pull request.
    case pendingReview(pr: DocWriteResult.PR, sha: String?)
    case unchanged(sha: String)
    /// Someone changed the doc on GitHub since `baseSha`. Nothing was written; the draft stays.
    case conflict(theirs: DocConflict.Current)
    /// Not sent. The draft stays queued and goes out on reconnect.
    case offline
    case failed(APIError)
}

public enum DocSaver {
    /// Saves a draft. Removes it from the cache only when GitHub has the text.
    public static func save(_ draft: DocDraft, client: APIClient, cache: CacheStore) async -> DocSaveOutcome {
        let outcome: DocSaveOutcome
        do {
            let r = try await client.saveDoc(workspace: draft.workspace, repo: draft.repo, path: draft.path, baseSha: draft.baseSha, text: draft.text)
            switch r.status {
            case "committed": outcome = .committed(sha: r.sha ?? draft.baseSha)
            case "pending_review": outcome = r.pr.map { .pendingReview(pr: $0, sha: r.sha) } ?? .failed(APIError(status: 200, code: "decode", message: "No pull request in the answer.", body: Data()))
            default: outcome = .unchanged(sha: r.sha ?? draft.baseSha)
            }
        } catch {
            if error.isOffline {
                var queued = draft
                queued.queued = true
                cache.saveDraft(queued)
                return .offline
            }
            if error.code == "doc_conflict", let c = try? JSONDecoder().decode(DocConflict.self, from: error.body) {
                return .conflict(theirs: c.current)
            }
            return .failed(error)
        }
        cache.removeDraft(workspace: draft.workspace, repo: draft.repo, path: draft.path)
        return outcome
    }
}
