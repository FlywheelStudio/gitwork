# 040 — Mac app v1: one SwiftPM package, code sign-in, poll only while active

Date: 2026-12-08 · Status: Accepted (owner: "build gitwork as a macos app. make it LIGHTNING fast,
low CPU usage. like flo-state.") · Builds on 013 and 014 · Sparkle: superseded by 041 · The macOS minimum and the `macos-15` CI runner: superseded by [043](043-mac-minimum-macos-26.md)

## Context
Decision 013 set the Mac app's shape (AppKit, TextKit 2, docs + list + kanban, offline reads and doc
drafts). The roadmap put Phase 6 after the live GitHub check and Track E. The owner asked for the Mac
app now, so Phase 6 moves ahead of both. This record fixes the choices 013 left open.

## Decision
- **One SwiftPM package, no Xcode project, no third-party packages.** `GitworkCore` (Foundation
  only: models, API client, store, text and frontmatter port, keymap) and `GitworkApp` (AppKit +
  TextKit 2; no SwiftUI, no web view). `apps/mac/scripts/bundle.sh` builds and signs the `.app`.
- **Sign-in by email code.** The app calls Better Auth's email-OTP sign-in and keeps the bearer token
  from the `set-auth-token` header in the Keychain, one entry per server. Any self-hosted server works.
- **The sign-in email's verify page offers "Open in Gitwork for Mac".** The link is
  `gitwork://sign-in#server=…&email=…&code=…`. The app verifies it only if it asked that server for a
  code for that email; otherwise it fills the form and waits. This stops a link from someone else
  signing the user in to an account they did not choose (login CSRF).
- **Nothing runs in the background.** The sync poll (5 s, with the ETag, as on the web) and the doc
  presence heartbeat (30 s) run only while the app is active, and fire at once when it comes back.
- **Paint from disk first.** The last snapshot, docs list and doc texts are cached per server under
  `~/Library/Application Support/Gitwork/<host>/`. Sign-out deletes them.
- **The keymap is generated.** `packages/core/scripts/export-keymap.mjs` writes
  `KeymapData.swift` from `packages/core/src/keymap.ts`; CI fails if it is stale. A Swift source
  file, not a resource bundle, because a SwiftPM resource bundle breaks signing of a hand-built app.
- **Text works in UTF-16 offsets** (`NSString`, `NSRegularExpression`), as the browser does. Swift's
  `Character` treats `\r\n` as one character and would shift every offset in a CRLF file.
- **Deferred to later releases:**
  - macOS notifications: decision 014 ties them to the inbox, which Track E builds. The app adds them
    when the server has an inbox to read.
  - Estimate, due date and cycle edits, and the timeline (1.1 in 013): the app says "edit in the
    browser" and opens the task there.
  - Sparkle updates: the workspace rule is to ask before adding an SDK. v1 has no updater; the
    bundle script is ready for it.
  - Developer ID signing, notarization and the Homebrew cask need the owner's Apple account.

## Alternatives considered
- **An Xcode project:** a large generated file in review, and builds that need Xcode open. flo-state
  shows a package plus a bundle script is enough.
- **Open the browser for sign-in and catch a callback:** more moving parts than a 6-digit code, and
  the server has no OAuth-style callback for apps.
- **Poll in the background, slower:** costs wake-ups while the user is not looking. Catching up on
  activation is cheap with the ETag (one 304).

## Consequences
- The app needs no server change except the verify-page link.
- Task edits need a connection (as 013 says); doc edits save as drafts and sync on reconnect.
- CI gains a `macos-15` job that runs the Swift tests, the round-trip fixtures included.
