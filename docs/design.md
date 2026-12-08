# Design system

Status: spec, not built. Decision [041](decisions/041-liquid-glass-user-styles.md). Applies to the
web app and the Mac app.

Gitwork looks like Apple's Liquid Glass by default. Each user can change how it looks. The
options follow the model of the Rex terminal (Superlogical): an interface style, a separate light
theme and dark theme, and a density. Gitwork takes Rex's option model only. It does not copy Rex's
theme names, colors or material files.

## Glossary

One word per meaning. Use these words in code, UI and docs.

| Word | Meaning |
|---|---|
| **Appearance** | Light, dark, or the system setting. |
| **Theme** | A named color set for one appearance. Each user picks one light theme and one dark theme. |
| **Style** | How chrome surfaces are drawn: Glass, Tinted Glass, Solid, System or Classic. |
| **Material** | The tokens one style produces for one surface: tint, blur, rim, shadow, radius. |
| **Density** | Comfortable or Compact: row height, padding, type size. |
| **Chrome** | The navigation and control layer: sidebar, toolbar, popovers, command menu, side panel, dialogs. |
| **Content** | What the user works on: list rows, board cards, the timeline, the docs editor. |
| **Accent** | The one color for selection, focus and the primary action. The theme sets it; the user can override it. |

## Principles

1. **Glass is for chrome only.** Apple: Liquid Glass "forms a distinct functional layer for
   controls and navigation elements … that floats above the content layer", and "Don't use Liquid
   Glass in the content layer." List rows, cards, the timeline and the editor are always opaque.
2. **Glass sparingly.** One glass surface per region. Do not put glass on glass. A popover opened
   from the glass sidebar uses its own glass surface; it does not nest inside the sidebar's.
3. **Speed first.** The budgets in [features/speed.md](features/speed.md) hold in every style. A
   blur over a scrolling virtualized list repaints every frame. A sticky header over the list
   therefore uses the scroll-edge treatment (opaque fill with a fade), not a blur.
4. **Legibility beats translucency.** Text on any surface meets WCAG AA (4.5:1). Accessibility
   settings turn glass off (see Accessibility).
5. **Color is quiet.** Apple: "Be judicious with your use of color in controls and navigation so
   they stay legible." The accent marks selection, focus and the one primary action per view.
   Status, priority and labels keep their own colors in content, not in chrome.

## Per-user options

Settings → Appearance. Every option previews live. The command menu has "Change theme…", "Change
style…" and "Toggle dark mode". Decision 028's keymap gets no new keys.

| Option | Values | Default |
|---|---|---|
| Appearance | System, Light, Dark | System |
| Light theme | Paper, Linen, Mint, Dawn | Paper |
| Dark theme | Graphite, Ink, Forest, Plum | Graphite |
| Style | Glass, Tinted Glass, Solid, System, Classic | Glass |
| Density | Comfortable, Compact | Comfortable |
| Accent | Theme, or one of 8 swatches | Theme |
| Sidebar text size | 12–15 pt | 13 pt |
| Sidebar position | Left, Right | Left |
| Reduce transparency | Off, On (forces Solid) | Off; the OS setting also turns it on |

### Styles

Rex's five interface styles map to Gitwork's five styles:

| Gitwork style | Rex style it follows | Chrome surfaces |
|---|---|---|
| **Glass** (default) | Modern | Liquid Glass, regular variant: blur, a light theme-canvas tint, a specular rim, a soft shadow. |
| **Tinted Glass** | Blend Theme | Glass with a strong tint from the theme's canvas, so chrome takes the theme's color. |
| **Solid** | Use Theme | No glass. Theme surfaces at full opacity with hairline strokes. |
| **System** | System | Neutral system materials. The theme colors content and the accent only. |
| **Classic** | Sequoia | The macOS 14–15 look: a translucent sidebar, an opaque toolbar, no rim or specular light. |

Every style has two window states, the same as Rex: **active** and **inactive**. An inactive window
(the browser tab or Mac window without focus) lowers the tint and rim strength and greys the
accent in chrome.

### Themes

Gitwork's own eight themes. Each theme sets five base colors. The other tokens derive from them
(see Tokens). Ratios are WCAG contrast, checked 2026-12-08.

| Theme | Appearance | Canvas | Surface | Content | Secondary | Accent | Content / canvas | Accent / surface |
|---|---|---|---|---|---|---|---|---|
| Paper | light | `#f5f6f8` | `#ffffff` | `#1c1d21` | `#5c606b` | `#4f5fe8` | 15.6 | 5.1 |
| Linen | light | `#f4f1ea` | `#fbf9f4` | `#2a2620` | `#6a6257` | `#b4552d` | 13.3 | 4.7 |
| Mint | light | `#eef5f2` | `#fafdfb` | `#1b2722` | `#56675f` | `#1f7f5b` | 14.0 | 4.8 |
| Dawn | light | `#f6f1f6` | `#fdfafd` | `#261d29` | `#6b5f6f` | `#9a45af` | 14.6 | 5.3 |
| Graphite | dark | `#16171b` | `#1e2025` | `#e8e9ed` | `#9a9ea8` | `#8b97ff` | 14.8 | 6.2 |
| Ink | dark | `#0f1420` | `#161d2d` | `#dbe3f2` | `#93a0b8` | `#6fa0ff` | 14.3 | 6.5 |
| Forest | dark | `#121a16` | `#19241f` | `#dfe9e3` | `#91a59a` | `#5fcf9a` | 14.3 | 8.3 |
| Plum | dark | `#1a1420` | `#231b2b` | `#ece3f0` | `#a596ad` | `#d08af0` | 14.4 | 6.8 |

Secondary text is at least 5.3:1 on canvas and surface in every theme. Text on a solid accent
button (white on light themes, `#101114` on dark) is at least 4.9:1.

The code stores the colors in OKLCH, so Display P3 screens get the wider gamut and other screens get
the hex values above. A theme contrast test (see Testing) guards the ratios.

## Tokens

Three layers. Each layer reads only the layer below it.

### 1. Theme tokens → the existing shadcn variables

A theme sets the shadcn variables that `globals.css` already defines. `components/ui/` stays as
the shadcn CLI writes it.

| Semantic token | Derived from | Sets |
|---|---|---|
| canvas | canvas | `--background` |
| surface | surface | `--card`, `--sidebar` |
| surfaceRaised | surface, 4% toward content | `--popover` |
| surfaceSubtle | canvas, 4% toward content | `--muted`, `--secondary` |
| content | content | `--foreground`, `--card-foreground`, `--popover-foreground` |
| contentSecondary | secondary | `--muted-foreground` |
| contentTertiary | secondary, 35% toward canvas | placeholder text |
| stroke / strokeSubtle | content at 12% / 7% | `--border`, `--input` |
| control / controlHover | content at 6% / 10% | `--accent` (shadcn's hover fill) |
| accentSolid / accentOnSolid | accent | `--primary`, `--primary-foreground`, `--ring` |
| accentContainer | accent at 14% | selected rows |
| danger, success, warning | fixed per appearance | `--destructive`, status colors |

The `<html>` element carries `data-theme="paper"` and the `dark` class. The theme CSS is one
block per theme: `[data-theme="paper"] { … }`.

### 2. Material tokens → chrome only

A separate set, prefixed `--gw-glass-`. The style, appearance and window state choose the values.
Only the chrome wrappers in `components/kit.tsx` read them (`GlassPanel`, `Toolbar`,
`PopoverSurface`). Pages never read them.

| Token | Glass, light | Glass, dark | Purpose |
|---|---|---|---|
| `--gw-glass-tint` | canvas at 55% | canvas at 50% | The fill behind the blur. Tinted Glass uses 80%. |
| `--gw-glass-blur` | 24px | 28px | Backdrop blur. |
| `--gw-glass-saturate` | 1.8 | 1.6 | Keeps colors behind glass lively. |
| `--gw-glass-rim-top` | white at 60% | white at 18% | The specular highlight on the top edge. |
| `--gw-glass-rim-edge` | content at 8% | white at 10% | The 0.5 px outline. |
| `--gw-glass-shadow` | `0 8px 32px` content at 10% | `0 8px 32px` black at 40% | Lift above content. |
| `--gw-glass-radius` | 14px (panels), 10px (popovers), 999px (capsules) | same | Corner shape. |

Inactive windows: tint +15 points, rim at half strength.

### 3. Density tokens

| Token | Comfortable | Compact |
|---|---|---|
| `--gw-row` | 40px (today's list) | 32px |
| `--gw-pad` | 12px | 8px |
| `--gw-text` | 14px | 13px |
| `--gw-card-gap` | 8px | 6px |

The virtualized list reads `--gw-row` for its row height, so the measure and the CSS agree.

## Web

```css
.gw-glass {
  background: var(--gw-glass-tint);
  -webkit-backdrop-filter: blur(var(--gw-glass-blur)) saturate(var(--gw-glass-saturate));
  backdrop-filter: blur(var(--gw-glass-blur)) saturate(var(--gw-glass-saturate));
  border-radius: var(--gw-glass-radius);
  box-shadow:
    inset 0 1px 0 var(--gw-glass-rim-top),
    inset 0 0 0 0.5px var(--gw-glass-rim-edge),
    var(--gw-glass-shadow);
}
@supports not ((backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px))) {
  .gw-glass { background: var(--popover); }
}
@media (prefers-reduced-transparency: reduce), (prefers-contrast: more) {
  .gw-glass { background: var(--popover); backdrop-filter: none; -webkit-backdrop-filter: none; }
}
```

- **No SVG refraction.** `backdrop-filter: url(#…)` does not work in every browser. Glass on the
  web is blur, saturation, tint and rim.
- **Safari needs `-webkit-backdrop-filter`.**
- **`prefers-reduced-transparency` does not work in every browser.** The user setting "Reduce
  transparency" is the fallback, and it always works.
- **Pre-paint.** Today `app/layout.tsx` sets `dark` from the system before first paint. The new
  script reads the `gw_ui` cookie (appearance, both themes, style, density) and sets `dark`,
  `data-theme`, `data-style` and `data-density` on `<html>`. With no cookie, it falls back to
  today's behavior.

## Mac

Decision 013 sets macOS 14 as the minimum (`Package.swift`: `.macOS(.v14)`). Liquid Glass needs
macOS 26.

| Style | macOS 26 and later | macOS 14–25 |
|---|---|---|
| Glass, Tinted Glass | `NSGlassEffectView` (`style`, `tintColor`, `cornerRadius`, `contentView`); nearby glass views share an `NSGlassEffectContainerView` | `NSVisualEffectView` (`.sidebar`, `.menu`, `.popover` materials, behind-window blending) |
| Solid | Opaque `NSView` with theme colors | same |
| System | System materials, no tint | `NSVisualEffectView`, no tint |
| Classic | `NSVisualEffectView`, also on 26 | same |

- Read `NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency` and
  `accessibilityDisplayShouldIncreaseContrast`; either one forces Solid. Observe
  `accessibilityDisplayOptionsDidChangeNotification`.
- The Mac app reads the same user options from `/api/v1/me/preferences` and caches them for
  offline start.
- **Open question for Erik:** keep macOS 14 with the fallback above (recommended), or raise the
  minimum to macOS 26. Decision 013 stays as it is until Erik decides.

## Storage and API

- **Table `user_preferences`:** `user_id` (primary key), `appearance`, `light_theme`,
  `dark_theme`, `style`, `density`, `accent`, `sidebar_text_size`, `sidebar_position`,
  `reduce_transparency`, `updated_at`. One row per user; a missing row means the defaults.
- **`GET` and `PUT /api/v1/me/preferences`.** The validator rejects unknown values (400). Users
  change only their own row. The write adds an `audit_log` row in the same `db.batch()`, the same as
  every write.
- **Cookie `gw_ui`.** The server sets it on sign-in and on every `PUT`. It holds the options the
  pre-paint script needs, nothing else. It is not a secret and is not `HttpOnly`.
- Workspaces and instance admins cannot force a style. This is out of scope for v1.

## Accessibility

| Setting | Effect |
|---|---|
| Reduce Transparency (OS), `prefers-reduced-transparency`, or the user option | Every style draws as Solid. |
| Increase Contrast, `prefers-contrast: more` | Solid, plus strokes at 2× strength. |
| Reduce Motion, `prefers-reduced-motion` | No glass morph or scale animations; fades only. |
| Forced colors (Windows) | Glass off; system colors. |

## Testing

- **Theme contrast (unit):** for every theme, content, secondary and accent meet 4.5:1 on canvas
  and surface; text on a solid accent button meets 4.5:1.
- **Preferences API:** success, 401, 400 (unknown theme or style), and the audit row. Both DB
  drivers.
- **E2E:** change the theme and style in Settings; reload; no flash (the `<html>` attributes
  are there before hydration); `prefers-reduced-transparency` emulation draws chrome solid.
- **Speed:** `e2e/speed.spec.ts` runs with Glass on, which is the default. The 150 ms switch and
  16 ms focus budgets hold.
- **Mac:** XCTest for option decoding and the fallback choice per OS version.

## App icon

Files in `design/icon/`:

| File | Use |
|---|---|
| `layers/background.svg`, `layers/columns.svg`, `layers/glyph.svg` | Square 1024 layers, no mask, for Icon Composer (macOS 26). Apple: the system applies the rounded mask, and pre-masked layers spoil the specular highlights. |
| `gitwork-icon.svg` | Master for macOS 14–25: draws its own rounded shape (824 px body, 100 px inset), rim and shadow. |
| `gitwork-icon-1024.png` | The 1024 render of the master. |
| `AppIcon.iconset/`, `AppIcon.icns` | All ten sizes, 16 to 1024. `apps/mac/scripts/bundle.sh` copies `apps/mac/Resources/AppIcon.icns` into the app. |

The mark: a git commit graph that forms a checkmark (three commits, two edges) over three faint
board columns, on an indigo gradient. It uses no GitHub mark and no wordmark ("Gitwork" is a
working name, decision 015). It reads at 16 px.

Rebuild after you change the master:

1. Render `gitwork-icon.svg` to `gitwork-icon-1024.png` with any SVG renderer (Chrome was used).
   Render at 1024 only; small renders in Chrome came out broken.
2. Run `design/icon/build.sh`. It downscales with `sips` and packs with `iconutil`.

Follow-ups:
- Build the Icon Composer file from the three layers, with the default, dark and mono
  appearances. Icon Composer is in `Xcode.app/Contents/Applications/`.
- Optional: `apps/web/src/app/apple-icon.png` (180 px), so Safari's "Add to Dock" uses the icon.
