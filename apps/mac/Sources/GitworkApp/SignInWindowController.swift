import AppKit
import GitworkCore

/// Sign-in (decision 005): the server, then the email, then the 6-digit code from the email. The
/// email's link can also open the app (`gitwork://sign-in#server=…&email=…&code=…`).
@MainActor
final class SignInWindowController: NSWindowController, NSTextFieldDelegate {
    private let onSignedIn: (URL, String) -> Void
    private let serverField = NSTextField()
    private let emailField = NSTextField()
    private let codeField = NSTextField()
    private let button = NSButton(title: "Email Me a Code", target: nil, action: nil)
    private let status = NSTextField(wrappingLabelWithString: "")
    private let codeRow = NSStackView()
    private var sentTo: (server: URL, email: String)?
    private var busy = false

    init(onSignedIn: @escaping (URL, String) -> Void) {
        self.onSignedIn = onSignedIn
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Sign In to Gitwork"
        super.init(window: window)
        build()
        window.center()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func label(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        l.textColor = .secondaryLabelColor
        return l
    }

    private func build() {
        let title = NSTextField(labelWithString: "Gitwork")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        let subtitle = NSTextField(wrappingLabelWithString: "Project management on GitHub. Sign in to your Gitwork server.")
        subtitle.textColor = .secondaryLabelColor

        serverField.placeholderString = "https://gitwork.example.com"
        serverField.stringValue = UserDefaults.standard.string(forKey: "lastServer") ?? ""
        emailField.placeholderString = "you@example.com"
        emailField.stringValue = UserDefaults.standard.string(forKey: "lastEmail") ?? ""
        codeField.placeholderString = "123456"
        codeField.font = .monospacedDigitSystemFont(ofSize: 18, weight: .medium)
        codeField.delegate = self
        for f in [serverField, emailField, codeField] { f.setAccessibilityLabel(f.placeholderString) }
        serverField.setAccessibilityLabel("Server")
        emailField.setAccessibilityLabel("Email")
        codeField.setAccessibilityLabel("Code")

        codeRow.orientation = .vertical
        codeRow.alignment = .leading
        codeRow.spacing = 4
        codeRow.addArrangedSubview(label("CODE FROM THE EMAIL"))
        codeRow.addArrangedSubview(codeField)
        codeRow.isHidden = true

        button.target = self
        button.action = #selector(submit)
        button.keyEquivalent = "\r"
        button.bezelStyle = .push
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let stack = NSStackView(views: [title, subtitle, label("SERVER"), serverField, label("EMAIL"), emailField, codeRow, button, status])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(16, after: subtitle)
        stack.setCustomSpacing(12, after: serverField)
        stack.setCustomSpacing(12, after: emailField)
        stack.setCustomSpacing(12, after: codeRow)
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 24, right: 28)
        for v in [serverField, emailField, codeField, subtitle, status] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
            serverField.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56),
            emailField.widthAnchor.constraint(equalTo: serverField.widthAnchor),
            codeField.widthAnchor.constraint(equalTo: serverField.widthAnchor),
            subtitle.widthAnchor.constraint(equalTo: serverField.widthAnchor),
            status.widthAnchor.constraint(equalTo: serverField.widthAnchor),
        ])
        window?.contentView = content
        window?.initialFirstResponder = serverField.stringValue.isEmpty ? serverField : emailField
    }

    /// "gitwork.example.com" → https; "localhost:3000" → http.
    static func normalizeServer(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return nil }
        if !s.contains("://") {
            let local = s.hasPrefix("localhost") || s.hasPrefix("127.0.0.1")
            s = (local ? "http://" : "https://") + s
        }
        guard let url = URL(string: s), let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }

    private func setStatus(_ s: String, error: Bool = false) {
        status.stringValue = s
        status.textColor = error ? .systemRed : .secondaryLabelColor
    }

    @objc private func submit() {
        guard !busy else { return }
        if let sent = sentTo, !codeRow.isHidden, emailField.stringValue == sent.email {
            verify(server: sent.server, email: sent.email, code: codeField.stringValue)
        } else {
            sendCode()
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        // Six digits typed: sign in without a click.
        let digits = codeField.stringValue.filter(\.isNumber)
        if digits.count == 6, let sent = sentTo { verify(server: sent.server, email: sent.email, code: digits) }
    }

    private func sendCode() {
        guard let server = Self.normalizeServer(serverField.stringValue) else { return setStatus("Enter your Gitwork server's address.", error: true) }
        let email = emailField.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        guard email.contains("@") else { return setStatus("Enter your email.", error: true) }
        busy = true
        setStatus("Sending…")
        Task {
            defer { busy = false }
            do {
                try await APIClient(server: server, token: nil).sendCode(email: email)
                UserDefaults.standard.set(server.absoluteString, forKey: "lastServer")
                UserDefaults.standard.set(email, forKey: "lastEmail")
                sentTo = (server, email)
                codeRow.isHidden = false
                button.title = "Sign In"
                window?.makeFirstResponder(codeField)
                setStatus("We emailed a code to \(email). It expires in 10 minutes.")
            } catch {
                setStatus(error.isOffline ? "Can't reach \(server.host ?? "the server"). Check the address." : error.message, error: true)
            }
        }
    }

    private func verify(server: URL, email: String, code: String) {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6, !busy else { return }
        busy = true
        setStatus("Signing in…")
        Task {
            defer { busy = false }
            do {
                let token = try await APIClient(server: server, token: nil).verify(email: email, code: digits)
                onSignedIn(server, token)
            } catch {
                codeField.stringValue = ""
                setStatus(error.apiError.status == 401 || error.apiError.status == 400 ? "That code did not work. Check it, or send a new one." : error.message, error: true)
            }
        }
    }

    /// `gitwork://sign-in#server=…&email=…&code=…`. The fragment never reaches a server.
    func handle(link: URL) {
        guard let fragment = URLComponents(url: link, resolvingAgainstBaseURL: false)?.fragment,
              let items = URLComponents(string: "x:?" + fragment)?.queryItems else { return }
        let value = { (name: String) in items.first { $0.name == name }?.value ?? "" }
        guard let server = Self.normalizeServer(value("server")) else { return }
        let email = value("email"), code = value("code")
        // Any app or page can open a gitwork:// link. Sign in on our own only for the server and
        // email this Mac asked a code for; anything else waits for the user to read it and click.
        let expected = sentTo ?? UserDefaults.standard.string(forKey: "lastServer").flatMap(Self.normalizeServer).map {
            ($0, UserDefaults.standard.string(forKey: "lastEmail") ?? "")
        }
        serverField.stringValue = server.absoluteString
        emailField.stringValue = email
        codeField.stringValue = code
        codeRow.isHidden = false
        sentTo = (server, email)
        button.title = "Sign In"
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if let expected, expected.0 == server, expected.1 == email.lowercased() {
            verify(server: server, email: email, code: code)
        } else {
            setStatus("Check the server and email, then click Sign In.")
        }
    }
}
