# 041 — Mac app updates through Sparkle, checked on activation

Date: 2026-12-08 · Status: Accepted (owner said yes to Sparkle, 2026-12-08) · Supersedes the
"Sparkle pending" part of 040

## Context
Decision 013 named Sparkle for updates. Decision 040 shipped v1 without it, because the workspace
rule is to ask before adding an SDK. The owner said yes. Decision 040 also says nothing runs while
the app is in the background, and Sparkle's default scheduler is a background timer.

## Decision
- **Sparkle 2.10.1, exact pin**, the app's only third-party package. `Package.resolved` holds the
  binary's checksum.
- **Checks on activation, at most once a day.** Sparkle's scheduler is off
  (`SUEnableAutomaticChecks` false). When the app becomes active and the last check is 24 h old, the
  app asks Sparkle for a background check. "Check for Updates…" and a "Check for Updates
  Automatically" switch are in the app menu. Users may also tick "install automatically" in
  Sparkle's update window (`SUAllowsAutomaticUpdates`).
- **The updater starts 2 s after launch**, so the first paint never waits on it.
- **Every update carries an EdDSA signature** checked against `SUPublicEDKey`, plus the Developer ID
  signature. The public key goes in at bundle time (`SPARKLE_PUBLIC_KEY`); a build without it has no
  updater, so development builds never update themselves.
- **Feed:** `https://github.com/FlywheelStudio/gitwork/releases/download/mac-appcast/appcast.xml`, an
  asset of a fixed release tag that each release replaces. Zips live under `mac-vX.Y.Z` releases,
  marked not-latest so the server's "latest release" stays the server.
- **The app is not sandboxed**, so Sparkle's XPC services are left out of the bundle.
- **Releases:** `apps/mac/scripts/release.sh` signs with Developer ID, notarizes, staples, writes
  the appcast and the Homebrew cask. It publishes only with `--publish`.

## Alternatives considered
- **Sparkle's own daily timer:** simpler, but a wake-up while the app is in the background.
- **Appcast at `releases/latest/download/…`:** "latest" in this repo is the server release.
- **Appcast committed to `main`:** each release would need a PR before users see it.
- **No updater, Homebrew only:** most users would never update.

## Consequences
- Bundle size: 2.1 MB → 4.5 MB (universal). No measurable change to launch time, background CPU or
  memory (features/mac-app.md).
- The owner keeps the EdDSA private key (`generate_keys`, login Keychain) and a backup of it. Losing
  it means users must reinstall by hand.
- Release builds come from `main`: `BUILD` is the commit count and must only grow.
