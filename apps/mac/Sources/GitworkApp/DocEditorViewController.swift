import AppKit
import GitworkCore

/// One open doc. Shows the cached copy at once, then the server's; keeps every edit as a local
/// draft until GitHub has it (decision 013); ⌘S saves with the conflict check (decision 036).
@MainActor
final class DocEditorViewController: NSViewController, NSTextStorageDelegate, NSTextViewDelegate {
    let model: AppModel
    let repo: String
    let path: String
    let textView = DocTextView.make()
    private let styler = MarkdownStyler()
    private let bar = NSStackView()
    private let barText = NSTextField(wrappingLabelWithString: "")
    private let barButtons = NSStackView()
    private let header = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")

    /// The version the text came from: the save's `baseSha`.
    private(set) var base: Doc?
    private var baseSha: String?
    private var draftWork: DispatchWorkItem?
    private var presenceTimer: Timer?
    private var loadingText = false
    private var saving = false

    init(model: AppModel, repo: String, path: String) {
        self.model = model
        self.repo = repo
        self.path = path
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var workspace: String { model.workspace?.id ?? "" }
    var text: String { textView.string }
    var isDirty: Bool { base?.text.map { !$0.utf8.elementsEqual(text.utf8) } ?? !text.isEmpty }

    override func loadView() {
        header.font = .systemFont(ofSize: 12, weight: .medium)
        header.textColor = .secondaryLabelColor
        header.lineBreakMode = .byTruncatingMiddle
        statusLabel.font = Theme.small
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .right
        let top = NSStackView(views: [header, statusLabel])
        top.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        header.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        barText.font = Theme.small
        bar.orientation = .horizontal
        bar.addArrangedSubview(barText)
        bar.addArrangedSubview(barButtons)
        bar.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.18).cgColor
        bar.isHidden = true

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.delegate = self
        textView.textStorage?.delegate = self
        textView.typingAttributes = styler.typingAttributes

        let stack = NSStackView(views: [top, bar, scroll])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        for v in [top, bar, scroll] { v.translatesAutoresizingMaskIntoConstraints = false; v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        view = stack
        open()
    }

    // MARK: Loading

    private func open() {
        header.stringValue = path
        // 1. The cache and any draft: on screen before the network answers.
        let cached = model.cache.doc(workspace: workspace, repo: repo, path: path)
        let draft = model.cache.draft(workspace: workspace, repo: repo, path: path)
        if let cached { apply(doc: cached) }
        if let draft {
            baseSha = draft.baseSha
            setText(draft.text)
            setStatus(draft.queued ? "Draft · saves when online" : "Draft · not on GitHub yet")
        }
        // 2. The server's copy.
        let client = model.client, ws = workspace, repo = repo, path = path
        Task {
            do {
                let fresh = try await client.doc(workspace: ws, repo: repo, path: path)
                model.cache.saveDoc(fresh, workspace: ws)
                if let draft = model.cache.draft(workspace: ws, repo: repo, path: path) {
                    base = fresh
                    textView.isEditable = fresh.editable
                    if fresh.sha != draft.baseSha {
                        showBar("This doc changed on GitHub since your draft started. Saving checks for a conflict first.", buttons: [])
                    }
                } else if !isDirty || base == nil {
                    apply(doc: fresh)
                }
                showEditors(fresh.editors)
                startPresence()
            } catch {
                if base == nil { setStatus(error.isOffline ? "Offline · not cached on this Mac" : error.message) }
                else if error.isOffline { setStatus("Offline · showing the cached copy") }
                else { setStatus(error.message) }
            }
        }
    }

    private func apply(doc: Doc) {
        base = doc
        baseSha = doc.sha
        textView.isEditable = doc.editable
        if let t = doc.text {
            setText(t)
            setStatus(doc.editable ? (doc.pending.map { "Saves go to pull request #\($0.number)" } ?? "") : "Read only")
        } else {
            setText("")
            setStatus("This file cannot be edited here (not UTF-8, or larger than 1 MB).")
        }
        if let pr = doc.pending { showBar("Edits to this doc wait in pull request #\(pr.number).", buttons: [("Open Pull Request", { NSWorkspace.shared.open(URL(string: pr.url)!) })]) }
    }

    private func setText(_ t: String) {
        guard let storage = textView.textStorage else { return }
        loadingText = true
        textView.separator = DocText.lineSeparator(of: t)
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: t)
        storage.endEditing()
        styler.styleAll(storage)
        loadingText = false
        textView.undoManager?.removeAllActions()
    }

    // MARK: Editing

    /// Edits recorded while the storage processes them; styled in `textDidChange`, before the next
    /// display, so no frame shows unstyled text.
    private var pendingEdit: (range: NSRange, delta: Int, count: Int)?

    nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated {
            guard !loadingText else { return }
            if let p = pendingEdit {
                pendingEdit = (NSUnionRange(p.range, editedRange), p.delta + delta, p.count + 1)
            } else {
                pendingEdit = (editedRange, delta, 1)
            }
        }
    }

    func textDidChange(_ notification: Notification) {
        guard let edit = pendingEdit, let storage = textView.textStorage else { return }
        pendingEdit = nil
        if edit.count > 1 {
            styler.styleAll(storage)
        } else {
            let loc = min(edit.range.location, storage.length)
            styler.styleEdit(storage, edited: NSRange(location: loc, length: min(edit.range.length, storage.length - loc)), delta: edit.delta)
        }
        scheduleDraft()
    }

    /// Writes the draft to disk 0.6 s after typing stops: one file write per pause, not per key.
    private func scheduleDraft() {
        draftWork?.cancel()
        setStatus("Editing…")
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.writeDraft() } }
        draftWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func writeDraft() {
        draftWork?.cancel()
        draftWork = nil
        guard let sha = baseSha else { return }
        if isDirty {
            let existing = model.cache.draft(workspace: workspace, repo: repo, path: path)
            model.cache.saveDraft(DocDraft(workspace: workspace, repo: repo, path: path, baseSha: sha, text: text, queued: existing?.queued ?? false))
            setStatus("Draft · ⌘S saves to GitHub")
        } else {
            model.cache.removeDraft(workspace: workspace, repo: repo, path: path)
            setStatus("")
        }
    }

    // MARK: Saving

    @objc func saveDocument(_ sender: Any?) {
        guard !saving, let sha = baseSha, base?.editable != false else { return }
        guard isDirty else { return setStatus("No changes") }
        writeDraft()
        save(DocDraft(workspace: workspace, repo: repo, path: path, baseSha: sha, text: text))
    }

    private func save(_ draft: DocDraft) {
        saving = true
        setStatus("Saving…")
        hideBar()
        Task {
            let outcome = await DocSaver.save(draft, client: model.client, cache: model.cache)
            saving = false
            handle(outcome, sent: draft)
        }
    }

    func handle(_ outcome: DocSaveOutcome, sent: DocDraft) {
        switch outcome {
        case .committed(let sha), .unchanged(let sha):
            savedAs(sha: sha, text: sent.text)
            setStatus(outcome == .unchanged(sha: sha) ? "No changes" : "Saved to GitHub")
        case let .pendingReview(pr, sha):
            savedAs(sha: sha ?? sent.baseSha, text: sent.text)
            showBar("The branch is protected, so your edit is in pull request #\(pr.number).", buttons: [("Open Pull Request", { NSWorkspace.shared.open(URL(string: pr.url)!) })])
            setStatus("In review")
        case .conflict(let theirs):
            setStatus("Conflict")
            showBar("Someone changed this doc on GitHub since you opened it. Your text is kept as a draft.", buttons: [
                ("Use Their Version", { [weak self] in self?.takeTheirs(theirs) }),
                ("Save Mine Over It", { [weak self] in self?.overwrite(theirs: theirs) }),
            ])
        case .offline:
            setStatus("Offline · saves when you reconnect")
        case .failed(let e):
            setStatus("Not saved")
            showBar(e.message + " Your text is kept as a draft.", buttons: [])
        }
    }

    private func savedAs(sha: String, text saved: String) {
        guard var doc = base else { return }
        doc.sha = sha
        doc.text = saved
        base = doc
        baseSha = sha
        model.cache.saveDoc(doc, workspace: workspace)
        // Edits typed while the save ran are still a draft.
        if isDirty { writeDraft() } else { model.cache.removeDraft(workspace: workspace, repo: repo, path: path) }
    }

    private func takeTheirs(_ theirs: DocConflict.Current) {
        hideBar()
        model.cache.removeDraft(workspace: workspace, repo: repo, path: path)
        if var doc = base, let t = theirs.text {
            doc.sha = theirs.sha
            doc.text = t
            apply(doc: doc)
            model.cache.saveDoc(doc, workspace: workspace)
        }
        setStatus("Showing their version")
    }

    private func overwrite(theirs: DocConflict.Current) {
        baseSha = theirs.sha
        save(DocDraft(workspace: workspace, repo: repo, path: path, baseSha: theirs.sha, text: text))
    }

    // MARK: Bar and status

    private func setStatus(_ s: String) { statusLabel.stringValue = s }

    private func showBar(_ message: String, buttons: [(String, () -> Void)]) {
        barText.stringValue = message
        for v in barButtons.arrangedSubviews { v.removeFromSuperview() }
        for (title, run) in buttons {
            let b = ClosureButton(title: title, run: run)
            b.bezelStyle = .push
            b.controlSize = .small
            barButtons.addArrangedSubview(b)
        }
        bar.isHidden = false
    }

    private func hideBar() { bar.isHidden = true }

    private func showEditors(_ editors: [DocEditor]) {
        guard !editors.isEmpty else { return }
        let names = editors.map(\.name).joined(separator: ", ")
        header.stringValue = "\(path) · also open: \(names)"
    }

    // MARK: Presence (45 s TTL on the server; refreshed every 30 s while the app is active)

    private var observers: [NSObjectProtocol] = []

    private func startPresence() {
        presenceTimer?.invalidate()
        presenceTimer = nil
        guard base?.editable == true, model.isActive else {
            watchActivation()
            return
        }
        watchActivation()
        heartbeat()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.heartbeat() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        presenceTimer = t
    }

    /// No timer while the app is in the background: the presence lapses (45 s), and returns on activation.
    private func watchActivation() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.startPresence() }
        })
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.presenceTimer?.invalidate()
                self?.presenceTimer = nil
            }
        })
    }

    private func heartbeat() {
        guard model.isActive else { return }
        let client = model.client, ws = workspace, repo = repo, path = path
        Task {
            if let editors = try? await client.heartbeat(workspace: ws, repo: repo, path: path) { showEditors(editors) }
        }
    }

    func close() {
        writeDraft()
        presenceTimer?.invalidate()
        presenceTimer = nil
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        let client = model.client, ws = workspace, repo = repo, path = path
        if base?.editable == true { Task { await client.leave(workspace: ws, repo: repo, path: path) } }
    }
}

/// A button that runs a closure.
final class ClosureButton: NSButton {
    private var run: (() -> Void)?

    convenience init(title: String, run: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        self.run = run
        target = self
        action = #selector(fire)
    }

    @objc private func fire() { run?() }
}
