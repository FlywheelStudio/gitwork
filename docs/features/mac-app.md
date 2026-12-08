# Mac app v1 (Phase 6)

Native macOS client for any Gitwork server. Decisions 013, 040 and 041. Build and run: `apps/mac/CLAUDE.md`.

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
- **Updates:** Sparkle, checked when the app becomes active, at most once a day (decision 041).
  "Check for Updates…" and an automatic-check switch in the app menu.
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
  - `Updater` wraps `SPUUpdater`: starts 2 s after launch, scheduler off, checks on activation when
    `UpdatePolicy` allows. A build without `SUPublicEDKey` has no updater.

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
| App bundle (universal) | 2.1 MB; 4.5 MB with Sparkle |

With Sparkle (2026-12-08, same machine, interleaved): first rows painted, median of 8 launches, 322 ms
without and 312 ms with; background CPU 0.01 s in 60 s; memory 25.2 MB. No measurable cost.

## Testing
- `pnpm test:mac` (CI: the `mac` job on `macos-26`).
- `RoundTripTests`: every case in `packages/core/fixtures/docs/round-trip.json` at the string level.
- `EditorRoundTripTests`: the same cases through `DocTextView`, each op typed as an editor edit with
  the styler running. Also Return and paste separators, no substitutions, styling never changes text.
- `BoardStoreTests`: pending patches, discarded stale polls, 304 handling, rollback on failure.
- `DecodeTests`: real server JSON for sync, docs, doc, and a save error.
- `KeymapTests`, `FrontmatterTests` (including a UTF-16 emoji offset case).
- `UpdatePolicyTests`: no updater without a real 32-byte key; at most one check a day.
- CI bundles the app (`ARCHS=arm64 scripts/bundle.sh`) and checks the signature strictly.
- Update end to end, run once by hand (2026-12-08) with a throwaway key and a local feed: 0.1.0 found
  0.1.1, downloaded it, checked the EdDSA signature and replaced itself on quit; the result passed
  `codesign --verify --deep --strict`. A zip whose signature did not match was refused.
- Mutation checks run once: dropping strict UTF-8 fails `invalid-utf8`; an always-LF separator fails
  `crlf` and `frontmatter-crlf-add`.
- Web: `e2e/identity.spec.ts` checks the verify page's app link.

## Gotchas
- An ad-hoc signed build makes the Keychain ask again after each rebuild. Sign with `SIGN_IDENTITY`.
- An app launched from a terminal cannot take focus, so active-only timers never start. Use
  `--perf-active` to measure them.
- A SwiftPM resource bundle breaks codesigning of the hand-built `.app`; generated data goes in Swift
  source files.
- Sparkle downloads by itself only when `SUAllowsAutomaticUpdates` is set: with Sparkle's scheduler
  off, it otherwise treats automatic installs as not allowed.
- Keep SwiftPM output out of iCloud (`--scratch-path ~/Library/Caches/gitwork-mac`).

## Releasing
One-time setup:
1. Sparkle key: done 2026-12-08. The private key is in the owner's login Keychain (`generate_keys`);
   the public key is `release.sh`'s default. Back up the private key
   (`generate_keys -x <file>`, then into a password manager). Without it, updates stop.
2. A "Developer ID Application" certificate (Xcode → Settings → Accounts → Manage Certificates), and
   `xcrun notarytool store-credentials <profile>`: that profile name is `NOTARY_PROFILE`.
3. Tap repo: done 2026-12-08, https://github.com/FlywheelStudio/homebrew-tap (`Casks/gitwork.rb`).

Each release, from an up-to-date `main`:
`VERSION=X.Y.Z DEVELOPER_ID=… NOTARY_PROFILE=… apps/mac/scripts/release.sh`,
check the output, rerun with `--publish`, then commit the printed cask to the tap.
`SKIP_NOTARIZE=1` rehearses without an Apple account and refuses `--publish`.

## Not in v1
macOS notifications (wait for the inbox, Track E), estimate/due/cycle edits, the timeline (1.1).
