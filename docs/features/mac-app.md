# Mac app v1 (Phase 6)

Native macOS client for any Gitwork server. Decisions 013 and 040. Build and run: `apps/mac/CLAUDE.md`.

## What it does
- **Sign-in:** server URL → email → 6-digit code, or the "Open in Gitwork for Mac" link on the web
  verify page. One session per server, kept in the Keychain.
- **Tasks:** grouped list and kanban (drag a card to change status), a task panel with status,
  priority, close/reopen and the description. Edits are optimistic with undo (⌘Z). New task (`c`),
  copy reference, copy branch name, open in browser.
- **Keyboard:** the web keymap (decision 028), generated into Swift. Command menu (⌘K), pickers,
  search. Commands the app does not have yet (estimate, due date, cycle, timeline) say so and offer
  the browser.
- **Docs:** each linked repo as a folder with its tree (decision 038). Markdown opens in a TextKit 2
  editor with live styling (decision 037). ⌘S commits; a conflict shows "Use Their Version" and
  "Save Mine Over It". Other files open in the browser.
- **Offline:** the board, docs list and opened docs show from the disk cache. Doc edits save as
  drafts every 0.6 s and sync when the connection comes back. Task edits need a connection.

## How it works
- `GitworkCore` (Foundation only):
  - `APIClient`: bearer token, no cookies, no URL cache. Parses both `/api/v1` and Better Auth errors.
  - `BoardStore`: port of `apps/web/src/lib/board-store.ts`. Base snapshot plus pending patches;
    a poll that started before an edit finished is discarded; ETag polls; concurrent polls share
    one request; undo stack.
  - `CacheStore`: `~/Library/Application Support/Gitwork/<host-port>/`; writes on a background queue.
  - `DocText`, `Frontmatter`: byte-exact port of `packages/core` text and frontmatter code, in UTF-16
    offsets. Strict UTF-8 decoding (a file that is not valid UTF-8 opens read-only; a BOM is kept).
  - `DocSaver`: save → committed / pending review / unchanged / conflict / offline / failed.
- `GitworkApp` (AppKit):
  - `AppModel` paints from the cache, then checks the session (`/me`); a 401 signs out.
  - The sync poll (5 s) and the presence heartbeat (30 s) run only while the app is active.
  - `DocTextView`: TextKit 2, every automatic substitution off, Return and paste use the file's own
    line separator. `MarkdownStyler` sets attributes only and restyles only the edited lines unless a
    code fence or the front matter changes.
  - List and kanban rows are fixed-height, frame-laid-out cells in `NSTableView`.

## Server side
- `apps/web/src/app/sign-in/verify/verify-link.tsx` adds the `gitwork://sign-in#server&email&code`
  link. The fragment never reaches a server. The app auto-verifies only if the server and email
  match its own last code request (login-CSRF guard).
- No API change. The app uses `/api/v1` (me, sync, tasks, docs, presence) and Better Auth's
  email-OTP and bearer plugins.

## Data
- Keychain: service `so.flywheel.gitwork.session`, account = server URL.
- Disk cache per server: `me.json`, board snapshot + ETag per workspace, docs list, doc texts, drafts.
  Sign-out, or a different user on the same server, deletes it.

## Measured (release build, arm64, 2,000-task board, 2026-12-08)
| Measure | Result |
|---|---|
| Warm launch to first rows painted | 263–287 ms |
| First launch after a rebuild | about 1.2 s (macOS checks the new binary once) |
| CPU in the background, 60 s | 0.01 s |
| CPU while active and polling, 60 s (12 requests, all 304) | 0.04 s |
| Memory (physical footprint) | 25–31 MB |
| App bundle | 1.0 MB |

## Testing
- `pnpm test:mac` (CI: the `mac` job on `macos-15`).
- `RoundTripTests`: every case in `packages/core/fixtures/docs/round-trip.json` at the string level.
- `EditorRoundTripTests`: the same cases through `DocTextView`, each op typed as an editor edit with
  the styler running. Also Return and paste separators, no substitutions, styling never changes text.
- `BoardStoreTests`: pending patches, discarded stale polls, 304 handling, rollback on failure.
- `DecodeTests`: real server JSON for sync, docs, doc, and a save error.
- `KeymapTests`, `FrontmatterTests` (including a UTF-16 emoji offset case).
- Mutation checks run once: dropping strict UTF-8 fails `invalid-utf8`; an always-LF separator fails
  `crlf` and `frontmatter-crlf-add`.
- Web: `e2e/identity.spec.ts` checks the verify page's app link.

## Gotchas
- An ad-hoc signed build makes the Keychain ask again after each rebuild. Sign with `SIGN_IDENTITY`.
- An app launched from a terminal cannot take focus, so active-only timers never start. Use
  `--perf-active` to measure them.
- A SwiftPM resource bundle breaks codesigning of the hand-built `.app`; generated data goes in Swift
  source files.
- Keep SwiftPM output out of iCloud (`--scratch-path ~/Library/Caches/gitwork-mac`).

## Not in v1
macOS notifications (wait for the inbox, Track E), estimate/due/cycle edits, the timeline (1.1),
Sparkle updates (owner decision pending), Developer ID signing, notarization and the Homebrew cask
(owner's Apple account).
