import AppKit
import GitworkCore

/// Saves drafts the user asked to save while offline, once the server answers again
/// (decision 013). A conflict leaves the draft in place: the doc shows it when opened.
@MainActor
final class DraftSync {
    static let shared = DraftSync()
    private var running = false

    func flush(model: AppModel) {
        guard !running else { return }
        let queued = model.cache.drafts().filter(\.queued)
        guard !queued.isEmpty else { return }
        running = true
        Task {
            var saved = 0, kept = 0
            for d in queued {
                switch await DocSaver.save(d, client: model.client, cache: model.cache) {
                case .committed, .pendingReview, .unchanged: saved += 1
                case .offline: kept += 1
                case .conflict, .failed:
                    // Stop retrying it on its own; the editor shows the conflict on open.
                    var held = d
                    held.queued = false
                    model.cache.saveDraft(held)
                    kept += 1
                }
            }
            running = false
            model.onChange?()
            if saved > 0 { NSSound(named: "Glass")?.play() }
            _ = kept
        }
    }
}
