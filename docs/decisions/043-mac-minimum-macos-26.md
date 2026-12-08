# 043 — The Mac app requires macOS 26

Date: 2026-12-08 · Status: Accepted (owner: "set it at macos 26") · Supersedes the macOS 14
minimum in [013](013-native-mac-app.md) and the CI runner in [040](040-mac-app-v1.md)

## Context
Decision 042 makes Liquid Glass the default look. On the Mac, Liquid Glass (`NSGlassEffectView`)
needs macOS 26. With a macOS 14 minimum, the app would need a second, older look for 14–25.

## Decision
- The Mac app's minimum is macOS 26: `.macOS(.v26)` in `apps/mac/Package.swift` (Swift tools 6.2,
  the first that knows `.v26`) and `LSMinimumSystemVersion` 26.0 in `Info.plist`.
- The Homebrew cask (`apps/mac/packaging/gitwork.rb`) says `depends_on macos: ">= :tahoe"`.
- CI runs the Swift suite on the `macos-26` runner. A `macos-15` runner cannot run a binary built
  for macOS 26.

## Alternatives considered
- **Keep macOS 14 with an `NSVisualEffectView` fallback:** reaches more Macs, but every glass
  surface needs two code paths and two sets of tests.

## Consequences
- Macs that cannot run macOS 26 cannot run the app. They use the web app.
- No `#available` checks for Liquid Glass APIs.
- The Classic style still uses `NSVisualEffectView` by choice, not as a fallback.
