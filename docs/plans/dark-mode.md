# Dark mode — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fermata has a light and a dark appearance, chosen in Settings › Appearance (System, Light, Dark), applied live to every window. Every colour comes from one palette. In dark, each email is shown darkened, in its own colours, or in its own dark version, with "Show original" and "Always for" its sender.

**Architecture:**
- **`FermataScreens`** holds everything that decides:
  - the palette, as plain data: a name, a light value and a dark value for each colour, plus the pairs of colours the app draws on each other;
  - the rules that work colours out: account colours in dark, event blocks;
  - the theme preference and its launch option, beside the mail layout;
  - the body rule (which of the three ways an email is shown) and the rewrite that darkens one;
  - the body report behind the debug command.

  It imports no UI framework, so the Mac app, the iOS app and the stylesheet for message bodies all read the same list.
- **`FermataCore`** gains one Fermata-only table, the senders whose mail shows in its original colours, and a read-only way to open the store for the report.
- **The app** turns palette names into `Color` and `NSColor`, both resolved by the window's appearance. It sets the theme on `NSApp.appearance`, which reaches every window, menu and panel at once. AppKit views re-apply their layer colours when their appearance changes. Message bodies are prepared again for the new appearance and reloaded.

**Tech Stack:** as today: Swift 6, SwiftUI, AppKit, WKWebView, GRDB, Swift Testing. No new package.

**Spec:** [`docs/SPEC.md`](../SPEC.md) section 13, with sections 5, 6 and 9. Layout: `design/mock/Dark*.dc.html` and `design/mock/Appearance.dc.html`; colours: `design/mock/DarkPalette.dc.html`. GitHub issue 2.

**Status:** approved by the owner as written on 2026-12-03, with every recommendation below accepted. To be executed subagent-driven.
- Branch `feat/dark-mode` (worktree `.claude/worktrees/dark-mode`) starts from `feat/list-only-layout` at 83232e1, as the owner chose. On top of it is 7dc115b, the owner's spec and mock commit (1b5cf04 on `phase-3-google`), cherry-picked.
- `scripts/check.sh` passed on that base on 2026-12-03.
- When `feat/list-only-layout` gets new commits or lands on `main`, this branch is rebased onto where it landed.

## Answers from the owner (2026-12-03)

The owner approved the plan as is: each question below is answered by its recommendation, and the tasks are written to those answers. Q6: no separate migration commit, so the migration lands with DM6.

### Q1. Colours the app draws that the palette has no name for

The palette table in section 13 has 33 names. The app also draws these roles. Each needs a name before the light-only step (DM2), or that step changes how the light app looks.

| Proposed name | Light (today's value) | Dark | Used for | Where the dark value comes from |
| --- | --- | --- | --- | --- |
| `onAccent` | `#FFFFFF` | `#FFFFFF` | Text and marks on `accent`: the selected message, today in the calendar, primary buttons, counts | Section 13: "White text on it" |
| `avatar` | `#E4E4EA` | `#3A3A3E` | Initials circle in the reading pane and the inspector | `DarkMain.dc.html` |
| `pressed` | `#E4E4EA` | `#3A3A3E` | A quiet toggle that is on (the Compose toolbar) | Proposed, the same as `avatar` |
| `ring` | `#8E8E96` | `#7A7A82` | Unticked radio ring, a dashed free slot in Compose, a dashed mail suggestion in Calendar, a trail marker | `DarkAppearance`, `DarkCompose`, `DarkCalendar` |
| `goodBackground` | `#E6F4EA` | `#173A25` | Approved banner, a "quiet" sender | Proposed |
| `goodText` | `#0B3D1E` | `#9DDCB4` | Text on it (8.0:1 in dark) | Proposed |
| `badBackground` | `#FDE7E5` | `#44201C` | A sign-in error, a "still mailing" sender | Proposed |
| `badText` | `#7A1410` | `#FFB4AB` | Text on it (8.4:1 in dark) | Proposed |
| `errorText` | `#B3261E` | `#FF8A80` | One-line errors (opening an attachment, sending) and a refused call in the trail (7.5:1 on `content`) | Proposed |
| `allowedText` | `#1F7A4D` | `#5DC98F` | An allowed call in the trail (6.8:1 on `elevated`) | Proposed |
| `weekend` | `#ECECEE` at 45% | `#FFFFFF` at 3.5% | Weekend columns in the week view | `DarkCalendar.dc.html` |
| `segmentShadow` | `#000000` at 12% | `#000000` at 50% | Shadow under the selected segment | `DarkMain.dc.html` |
| `sketchMid` | `#B9B9C0` | `#6A6A70` | The small windows drawn on the Appearance cards | `DarkAppearance.dc.html` |
| `sketchFaint` | `#C9C9D0` | `#4A4A4F` | The same | `DarkAppearance.dc.html` |
| `sketchSoft` | `#DCDCE1` | `#4A4A4F` | The same | `DarkAppearance.dc.html` |
| `imageBox` | `#F2F2F4` | `#2C2C2F` | The box that stands in for a blocked image in a message body | Proposed |
| `imageBoxEdge` | `#E2E2E6` | `#3A3A3E` | Its edge | Proposed |
| `imageBoxText` | `#8A8A8E` | `#A6A6AD` | Its alt text | Proposed |

- Two of these carry an alpha. The palette's values become `#RRGGBB` or `#RRGGBBAA`, and the table in section 13 takes the same form.
- The mock draws two dashed edges: `dashed` (`#B9B9C0`) for a suggestion in the reading pane, and `ring` (`#8E8E96`) for a free slot and a calendar suggestion. `dashed`'s "Used for" would become "Dashed edge of a suggestion in the reading pane".
- The darkest grey on the Appearance cards is `secondary` in both appearances, so it needs no name of its own.

**Recommendation:** add these 18 rows to the table in section 13 as listed. A "Proposed" value is checked by the contrast test (DM3) and shown to you in the dark snapshots before you sign off. The alternative is to map each role to the nearest existing name. That changes the light app, for example the free-slot edge from `#8E8E96` to `#B9B9C0`, and the light-only step exists to rule that out.

### Q2. Pairs that miss the spec's own contrast targets

Section 13 asks for 4.5:1 for text and 3:1 for icons and marks, in both appearances. With the table's values, these pairs fall short:

| Pair | Light | Dark |
| --- | --- | --- |
| `secondary` on `selectedRow` | 4.33 | 4.40 |
| `accentText` on `field` | 4.35 | passes |
| `accentText` on `accentTint` | 4.31 | passes |
| `accentText` on `sidebar` (as text; as an icon it passes 3:1) | 4.20 | passes |
| `imageBoxText` on `imageBox` (Q1) | 3.08 | passes |

Only the pairs the app actually draws go into the palette's pair list. DM2 finds which of these it draws. Any of them used as text fails the test on day one, light values included.

**Recommendation:** for each pair that is drawn and falls short, I propose the smallest change to one value that passes, and you approve it before it goes into the table. The light-only proof then says "no pixel changed except where an approved value changed". The alternative is to mark such pairs as known exceptions, which the test reports but does not fail on.

Account colours in light (orange on white is 2.25:1) are left out of the test. Section 13 adjusts account colours in dark only, and in light they are data.

### Q3. Account colours: the rule and the palette rows disagree

Section 13 says that in dark, an account colour below 3:1 against `content` is lightened until it reaches 3:1. The table's rows don't follow that:
- **Blue** `#3B6FE0` already has 3.68:1 on dark `content`, so the rule leaves it alone. The table lightens it to `#6C96F2` (5.90:1).
- **Purple** lightened to exactly 3:1 is much darker than the table's `#A77BD6` (5.22:1).
- **Orange** is untouched by both.

What the rows do is closer to a lightness floor. In OKLCH, blue goes from lightness 0.57 to 0.68 and purple from 0.40 to 0.66; orange is at 0.76 and stays. The hue is kept each time, and the chroma drops a little.

**Recommendation:** make the rule "in dark, raise an account colour's OKLCH lightness to at least 0.67, keeping its hue, and lower its chroma only as far as needed to stay in sRGB". Change section 13's sentence to match. The test holds three things:
- every colour in the account palette, and a sweep of hues, reaches at least 3:1 on dark `content`;
- the three sample colours land close to their rows;
- the tolerance is shown to you with the first result.

The alternative is to keep "until 3:1" and change the table's dark blue and purple to what that rule gives: blue stays `#3B6FE0`, and purple becomes a darker violet near 3:1.

### Q4. Event blocks: one rule for light as well?

Today a light event block is looked up for the three sample colours only. Any other calendar colour gets a grey block (`field` with `text`). That includes the other three colours new accounts are given (`#2E8B57`, `#C2410C`, `#B03A78`) and every colour Google sends. Section 13 asks for a rule in dark.

The table's light rows fit a rule as well as the dark ones do. In OKLCH:
- light: background lightness about 0.92 to 0.94 with low chroma, and text about 0.34 to 0.38;
- dark: background about 0.31, and text about 0.86;
- the hue of the calendar's colour throughout.

**Recommendation:** one rule for both appearances, brought in after the light-only proof (DM3) so that proof stays clean. The three sample colours come out close to their rows, and calendars in other colours turn from grey to a tint of their own colour in light too. I'll show you that change in snapshots. The alternative is the rule in dark only, with light kept as today.

### Q5. "Show original" for one email: remembered?

Section 13 stores the per-sender choice. It doesn't say whether the choice for one email survives closing it or quitting.

**Recommendation:** for one email it lasts while Fermata runs and is not stored. "Always for" is what persists. The alternative is to store it per message, which needs a second Fermata-only table.

### Q6. Your store and the new migration

A Debug build uses the release app's container, so it opens your real store.
- Once a `feat/dark-mode` build opens your store normally, it applies the new migration (DM6).
- After that, builds from branches without the migration (`main`, `phase-3-google`, `feat/list-only-layout`, `v2-ios-mail`, `feat/about-updates`) refuse your store with the newer-schema error (RF1-5) until they carry it.

**Recommendation:**
- My runs use fixtures (`-fixtures`, `-screen`) and never open your store. The one exception is the report in DM1, which opens it read-only and never migrates.
- The migration first reaches your store when you start the manual checks.
- If you want the other branches to stay usable after that, the migration can go first in its own small commit that you merge to `main` ahead of the rest. Tell me if you want that split.

## How this plan is staged

1. **Gate 1, passed 2026-12-03.** The owner approved the plan as is. DM0 records the decisions.
2. **Gate 2: the body rule, proved on your mail (DM1).** You run the report and review it. No body work (DM5, DM6) starts before you have. The palette work (DM2 to DM4) touches no body code and goes on meanwhile.
3. **The light-only proof (DM2).** Every colour moves to the palette while the app is still fixed to light. Snapshots of every screen, before and after, must not differ. Only then are dark values added (DM3).
4. **Order after that:**
   1. DM3, the dark values and the contrast test.
   2. DM4, the theme and the live switch. It makes the app usable in dark for everything except bodies.
   3. DM5, bodies.
   4. DM6, Show original.
   5. DM7, the snapshot set and the final check.

   Bodies come after the live switch because a body on screen has to follow the same switch. Show original comes after bodies because it switches between their forms.
5. **Live checks are yours.** They are listed in the tasks and in the Done-when check. No test touches a live account, and every test fixture is invented mail with made-up names.

## Calls made in this plan

Open to change at review.

1. **The palette's shape.** `FermataScreens/Appearance/Palette.swift`:
   - `PaletteColour` has a `name`, a `light` value and a `dark` value, each an `RGBA`.
   - `Palette.all` lists them in the table's order.
   - `Palette.pairs` lists every foreground the app draws on each background, as text or as a mark.

   A test reads the table in section 13 of `docs/SPEC.md` and requires `Palette.all` to equal it, name for name and value for value, so the spec stays the source.
2. **The app keeps `Theme`'s names.** `Theme.text`, `Theme.rail` and the others stay, so most views don't change; each is now a palette colour instead of a hex value.
   - AppKit uses `NSColor.palette(.text)`.
   - Both are dynamic (`NSColor(name:dynamicProvider:)`), so whatever draws them resolves them against the view's appearance.
   - Layer colours (`CGColor`) don't follow by themselves. The AppKit views set them again in `viewDidChangeEffectiveAppearance`.
3. **The switch is `NSApp.appearance`:** `nil` for System, `.aqua` for Light, `.darkAqua` for Dark.
   - One assignment reaches every window, sheet, menu, panel and alert, SwiftUI and AppKit alike.
   - System follows the Mac live with no code of ours.
   - The Dock icon is not affected, as section 13 asks.
   - `.preferredColorScheme(.light)` goes from all four scenes.
4. **Bodies are prepared per appearance.** `BodyPolicy.document(for:…)` gains an `appearance` argument, and the rule and the rewrite are pure functions in `FermataScreens`.
   - In light, the document is byte for byte today's, and a test holds that.
   - When the appearance changes, the reading pane prepares the body again and reloads it; the pane keeps its scroll position.
   - The other way, one document carrying both appearances in CSS media queries, would save a reload but makes the rewrite and its tests much harder.
5. **What the rule reads**, all of it in the sanitised HTML. The sanitiser keeps `<style>` blocks, `<meta name="color-scheme">`, `bgcolor` and inline styles, so all of it is there.
   - **Own dark version:**
     - a `color-scheme` or `supported-color-schemes` meta tag that includes `dark`;
     - a CSS `color-scheme` that includes `dark`;
     - an `@media (prefers-color-scheme: dark)` rule.
   - **Own colours:** a background on the body, a table, a cell or any block element, from `bgcolor`, a `background` image, an inline `background…` style, or a `<style>` rule. The background must not be white or near-white, or it must be an image.
   - **Near-white:** relative luminance of at least 0.9 and OKLCH chroma under 0.02. The DM1 report shows how many emails sit close to that line, so the threshold can move before DM5.
   - **A highlight, not a page background:** a background on an inline element (`span`, `font`, `a`, `b`, `i`, `u`, `em`, `strong`, `mark`).
   - **Darkened:** everything else, and plain-text mail, which the reading pane already draws as paragraphs in `Theme.text`.
6. **What the rewrite does** to a darkened email, beyond section 13's six points:
   - It drops white and near-white block backgrounds, so no text goes light on a white box.
   - "The black and dark-grey text that mail programs write by default" means `black`, `windowtext`, and any neutral (chroma under 0.02) with OKLCH lightness under 0.45. That covers `#000`, `#1F1F1F`, `#222222`, `#333333` and `#444444`.
   - A link the sender coloured keeps its hue and is lightened like any other text colour.
7. **An email in its own colours** draws in a web view set to `.aqua`, inside a light page: `content` and `text` at their light values, corners of 10 pt and at most 640 pt wide, as in `DarkOriginal.dc.html`. Under it is one line: "This email sets its own colours, so Fermata shows it as the sender made it." **An email with its own dark version** draws in a web view that follows the app, with no rewrite.
8. **The per-sender choice** is a table, `original_colours_sender`:
   - `id`, a UUID primary key;
   - `address`, lower-cased and unique;
   - `original`, a boolean;
   - `modified_at`.

   Undo sets `original` to false and stamps the time rather than deleting the row. In v2, CloudKit can then sync an undo by modified-at; a deleted row leaves nothing to compare.
9. **Data colours live in one file.** The six colours new accounts are given, and the grey used when an account is unknown, move into `FermataScreens/Settings/AccountColours.swift`. The colour check skips that file and `Palette.swift`. It also skips `Assets.xcassets/AccentColor.colorset`, which an app test holds equal to `accent` in both appearances.
10. **The colour check scans:**
    - every folder under `App/` except test targets, so the iOS app's `App/FermataTouch` is checked once `v2-ios-mail` merges;
    - `Packages/FermataScreens/Sources`.

    Tests are not scanned, because they compare against values.

    **What counts as a literal:**
    - a `#` hex colour in code or in a string;
    - `rgb(`, `rgba(` or `hsl(` in a string;
    - a named colour (`.white`, `.black`, `.gray`, `Color.red`, `NSColor.systemBlue`, and the rest);
    - a colour built from components (`Color(red:…)`, `Color(.sRGB, …)`, `NSColor(srgbRed:…)`, `NSColor(white:…)`);
    - a system semantic colour (`NSColor.labelColor`, `Color.primary`).

    `.clear` is allowed. A small fixture folder with one file per kind proves the check catches each one, and that `.whitespaces`, `#if` and `&#123;` don't trip it.
11. **The debug command** runs inside the app. The app is sandboxed, and macOS keeps a shell out of its container, which is also why `-snapshot` writes to `/private/tmp`.
    - `scripts/body-report.sh` builds the Debug app and runs it with `-bodyReport`.
    - The app opens the store read-only, without migrating, runs the rule over every stored body, prints the report and quits.
    - It prints counts, and sender names with counts, and nothing else (DM1).
12. **Snapshots:**
    - `scripts/snapshots.sh <folder> [light|dark]` launches the Debug app once per screen with `-screen`, `-theme` and `-snapshot`.
    - `scripts/compare-snapshots.swift <a> <b>` reports, per image, how many pixels differ and by how much.
    - WebKit draws message bodies in another process, so `cacheDisplay` is likely to leave them blank. DM2's first step checks. If it does, `DebugSnapshot` draws each visible web view's `takeSnapshot` into its window image.
    - Snapshots use fixtures. Anything that reads the wall clock (the now line) reads `AppModel.now`, which fixtures fix, so two runs give the same pixels.

## Global Constraints

- macOS 27.0; iOS 27.0 for `FermataCore`, `FermataSync` and `FermataScreens`, which must build for both, using only API available on both. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency, in every package.
- `FermataCore`, `FermataSync` and `FermataScreens` import no UI framework. The palette, the colour rules, the body rule and the rewrite are plain Swift in `FermataScreens`; only `Color`, `NSColor` and the web view live in the app.
- Every `.swift` file in `App/Fermata` imports SwiftUI or AppKit (`scripts/check.sh` checks).
- No colour literal outside the palette (new, DM2). Data colours are the exception (call 9).
- Fermata-only state uses a UUID primary key and a modified-at, and is listed in `AppDatabase.fermataOnlyTables` and in spec section 5.
- Message bodies render with JavaScript disabled and remote content blocked unless the sender is on the allow list. Deciding and darkening run no script and fetch nothing. The Content-Security-Policy and the rule list don't change.
- The theme is a preference: UserDefaults, never the store, not synced.
- No analytics, no telemetry, no Fermata server.
- Tests run headless. No test touches a live account. Body fixtures are invented mail with made-up names and `example.test` addresses, never real mail.
- UI copy in British English, word for word from the mock: "Theme", "System", "Light", "Dark", "Follows your Mac, and changes with it.", "Always light.", "Always dark.", "Show original", "Back to dark", "Always for <name>", "Undo".
- Commits: commitizen style, grouped by functionality, no attribution lines. `scripts/check.sh` passes before every commit.

**Commands used below:**
- **Package tests:** `TZ=America/Los_Angeles swift test --package-path Packages/<Package> --filter <Suite>`
- **App tests:** `scripts/generate-project.sh && xcodebuild test -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:FermataTests/<Suite>`
- After adding a file to a package, delete `build/DerivedData` before the app test run (backlog: Xcode misses new package files).

## Review Focus

Failure modes the spec implies but states no test for.

1. **RF-DM-1 Light changes by accident.** Moving about a hundred colour uses by hand invites a slip, such as `field` where `panel` was meant. DM2's pixel comparison of every screen catches it. In light, the body document must be byte for byte today's (DM5).
2. **RF-DM-2 Layer colours stay behind.** A message cell drawn in light keeps its chip and unread dot in light colours after the switch, because a `CGColor` doesn't follow the appearance. Test in DM4: a cell made in light, then switched to dark, shows the dark values.
3. **RF-DM-3 The theme leaks into sent mail.** Text typed in dark must not go out light grey, and the dark background must never be written into the message. Test in DM4: the same draft in light and in dark gives the same HTML, with no colour on text nobody coloured.
4. **RF-DM-4 A darkened email hides text.** An email that sets dark text on a dark-blue box with no background on any block falls through to "darkened". So does a near-white background beside dark text. Neither may end with text under 4.5:1. Test in DM5: every colour the rewrite leaves in a darkened document is checked against what it sits on.
5. **RF-DM-5 The report leaks mail.** Test in DM1: the report over an invented store holds no subject, no body text and no address for a sender with a name, and it leaves the database file unchanged.
6. **RF-DM-6 A body on screen misses the switch.** The web view holds a document prepared for the old appearance. Test in DM5: after the window's appearance changes, the body's computed background is the new `content`.

## File Structure

```
Packages/FermataScreens/Sources/FermataScreens/
  Appearance/
    Palette.swift            PaletteColour, RGBA, Palette.all, Palette.pairs
    ColourMath.swift         sRGB ↔ OKLCH, relative luminance, contrast ratio, CSS colour parsing
    AccountColours.swift     dark adjustment of an account or calendar colour (Q3)
    EventColours.swift       event block background and text from a calendar colour (Q4)
  Settings/
    AppTheme.swift           system, light, dark: titles and lines from the mock
    MailLayout.swift         AppPreferences gains `theme`
    AccountColours.swift     data: colours for new accounts, the unknown-account grey (call 9)
  Shell/LaunchOptions.swift  + `-theme`
  Mail/
    BodyLook.swift           the rule: darkened, own colours (with the reason), own dark
    BodyDarkening.swift      the rewrite, and the body stylesheet from the palette
    BodyPolicy.swift         document(for:appearance:…); the image box styled from the palette
    BodyReport.swift         counts by look, reason, writing program and sender
    ReadingPaneModel.swift   Show original / Back to dark / Always for / Undo
Packages/FermataScreens/Tests/FermataScreensTests/
  PaletteTests.swift, ContrastTests.swift, AccountColourTests.swift, EventColourTests.swift,
  AppThemeTests.swift, BodyLookTests.swift, BodyDarkeningTests.swift, BodyReportTests.swift,
  ReadingPaneOriginalTests.swift
  Fixtures/Bodies/*.html     invented mail, one per case
Packages/FermataCore/Sources/FermataCore/Store/
  Migrations.swift           + "dark-original-colours"
  AppDatabase.swift          + the table in fermataOnlyTables; openReadOnly(at:)
  OriginalColoursStore.swift
  BodyReportQueries.swift    the rows the report reads: From name and address, sanitised HTML, has plain text
App/Fermata/
  Shell/Theme.swift          colours now from the palette; sizes and type unchanged
  Shell/PaletteColours.swift Color(palette:) and NSColor.palette(_:), dynamic
  Shell/ThemeApplier.swift   AppPreferences.theme → NSApp.appearance
  Shell/DebugBodyReport.swift  #if DEBUG: -bodyReport
  Shell/DebugSnapshot.swift  + web view contents
  Settings/AppearanceSettings.swift  + the Theme section
  Mail/MessageBodyView.swift, ReadingPane.swift, OriginalColoursBar.swift
  Mail/MessageCellView.swift, MessageRowView.swift, MessageList.swift  layer colours follow the appearance
  Compose/ComposeEditor.swift  body text in the dynamic `text`
  (and every view that holds a colour literal today: DM2's inventory)
App/FermataTests/
  PaletteColourTests.swift, ThemeTests.swift, BodyAppearanceTests.swift
  MessageCellViewTests.swift, HTMLWriterTests.swift  (new cases)
scripts/
  check.sh                   + the colour check
  check-colours.sh           the check itself, and its fixture folder in scripts/check-colours-fixtures/
  body-report.sh, snapshots.sh, compare-snapshots.swift
```

---

## Task DM0: Record the decisions

After gate 1. Docs only.

**Files:** `docs/SPEC.md`, `PLAN.md`, `CLAUDE.md`, this plan.

- [x] **Step 1: Write the answers** to Q1 to Q6 under "Answers from the owner", and rewrite the tasks they change. (Approved as is; no task changed.)
- [ ] **Step 2: Spec.**
  - Section 9 gains the "Dark mode" row (drafted in this worktree).
  - Section 13's table gains the Q1 rows; its values take an alpha.
  - Q3's sentence changes if the answer is the lightness floor.
  - Q2's approved values go in when DM2 finds them.
- [ ] **Step 3: PLAN.md** notes dark mode under "Work outside the phases" (drafted). The new Global Constraint in `PLAN.md` and `CLAUDE.md` (drafted) is committed with the check that enforces it, in DM2.
- [ ] **Step 4: Commit.**
  1. `git commit -m "docs(spec): record dark mode in the decisions"`
  2. `git commit -m "docs(plans): add the dark mode plan"`

## Task DM1: Prove the body rule on real mail

Section 13: "If it does not, the rule changes before anything else is built." This task ends at gate 2.

**Files:**
- Create:
  - `Mail/BodyLook.swift` and `Mail/BodyReport.swift`, in `FermataScreens`;
  - `Appearance/ColourMath.swift`, the colour parsing and luminance half;
  - `Store/BodyReportQueries.swift` and `openReadOnly(at:)`, in `FermataCore`;
  - `App/Fermata/Shell/DebugBodyReport.swift`;
  - `scripts/body-report.sh`.
- Tests: `BodyLookTests`, `BodyReportTests`, `ColourMathTests`, and in `FermataCore` `BodyReportQueriesTests`.
- Fixtures, all invented, one file per case:
  - written by people: `gmail-reply.html`, `apple-mail.html`, `outlook-desktop.html` (`WordSection1`, `MsoNormal`, `body` with `background:white`), `outlook-web.html`;
  - small cases: `highlight.html`, `coloured-link.html`, `near-white-body.html`;
  - newsletters and receipts: `newsletter-table-bgcolor.html`, `receipt-background-image.html`, `style-block-hero.html`;
  - their own dark version: `meta-color-scheme.html`, `supported-color-schemes.html`, `media-prefers-dark.html`.

**Interfaces** (produced, used by DM5 and DM6):

```swift
public enum BodyLook: Equatable, Sendable {
    case darkened
    case ownColours(OwnColoursReason)
    case ownDark
}
public enum OwnColoursReason: String, Sendable, CaseIterable {
    case backgroundColour      // bgcolor or a background style on the body, a table, a cell or a block
    case backgroundImage
    case styleRule             // a background set in a <style> block
}
public enum BodyLookRule {
    public static func look(ofSanitisedHTML html: String) -> BodyLook
}
public enum WritingProgram: String, Sendable, CaseIterable { case gmail, appleMail, outlook, other }
public struct BodyReport: Sendable {
    public init(rows: some Sequence<BodyReportRow>)
    public func text(sendersPerGroup: Int?) -> String      // nil prints every sender
}
```

**What the report prints:**
- totals: bodies stored, HTML, plain text only, not downloaded yet;
- for each look, its count and, for own colours, the count per reason;
- for each writing program (read from markers in the HTML: Gmail's `gmail_` classes, Apple Mail's body style, Outlook's `MsoNormal`), its count per look. Mail people wrote in Gmail, Apple Mail or Outlook that lands in "own colours" is what section 13 says must not happen, so those senders are listed on their own;
- for each look, its senders, as the From name (or the address when the message has no name) with a count, the 50 largest unless `--all` is passed;
- added after the final review (I3): of the HTML bodies the rule darkens, how many darkening can't read as the browser does and so shows in their own colours (DM5 fix round 2), per writing program, and their senders with the program, the 50 largest unless `--all` is passed. The looks above stay the rule's.

Nothing else: no subject, no body text, no date, no address for a sender with a name.

- [ ] **Step 1: Write the failing tests.**

  `BodyLookTests`, one per fixture:
  - the three written-by-people fixtures and `outlook-web` → `.darkened`;
  - `highlight` → `.darkened`: a yellow `span` is a highlight;
  - `near-white-body` (`#FAFAFA`) → `.darkened`;
  - `newsletter-table-bgcolor` → `.ownColours(.backgroundColour)`;
  - `receipt-background-image` → `.ownColours(.backgroundImage)`;
  - `style-block-hero` → `.ownColours(.styleRule)`;
  - the three own-dark fixtures → `.ownDark`;
  - `ownDarkWinsOverOwnColours`: a newsletter with a background and a dark media rule → `.ownDark`.

  `BodyReportTests`:
  - `countsByLookReasonAndProgram`;
  - `sendersSortedByCountThenName`;
  - `peopleMailKeptInOwnColoursIsListed`;
  - **RF-DM-5** `printsNoSubjectBodyOrNamedAddress`: the output holds none of the fixtures' subjects, a sentence from each body, or `ana@example.test` while Ana has a name.

  `BodyReportQueriesTests`:
  - `readsWithoutMigratingOrWriting`: a store file at an older migration is read; afterwards its migrations table and its bytes are unchanged;
  - `openReadOnlyRefusesWrites`.
- [ ] **Step 2: Run them.** Package tests, FermataScreens `BodyLookTests|BodyReportTests|ColourMathTests` and FermataCore `BodyReportQueriesTests`. Expected: compile errors, then FAIL.
- [ ] **Step 3: Implement.** The rule reads attributes, inline styles and `<style>` text with the same small tag reader style the sanitiser uses; no HTML library. `-bodyReport` exists only in Debug builds.
- [ ] **Step 4: Run it once on fixtures.** Run `scripts/body-report.sh --fixtures`, which reads a temporary store filled with the fixture set, and check the output by eye.
- [ ] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 6: Commit.**
  1. `git commit -m "feat(screens): sort message bodies by how they show in dark"`
  2. `git commit -m "chore(app): add the body report for checking the dark mode rule"`
- [ ] **Step 7: Owner, gate 2.** Run `scripts/body-report.sh` (add `--all` for every sender) with Fermata quit, and read it. Expected:
  - people's mail, from Gmail, Apple Mail and Outlook, is darkened;
  - newsletters and receipts keep their own colours.

  Tell me which senders are in the wrong group. I change the rule or the near-white threshold, add an invented fixture for each case, and you run it again. DM5 starts when you're satisfied.

## Task DM2: Every colour from the palette, with the app still light

The light-only proof. The app keeps `.preferredColorScheme(.light)` throughout, and each palette entry's dark value is its light value until DM3.

**Files:**
- Create:
  - `Appearance/Palette.swift` and `Settings/AccountColours.swift`, in `FermataScreens`;
  - `App/Fermata/Shell/PaletteColours.swift`;
  - `scripts/check-colours.sh` with its fixture folder;
  - `scripts/snapshots.sh` and `scripts/compare-snapshots.swift`.
- Modify:
  - `Theme.swift`;
  - `DebugSnapshot.swift`;
  - `scripts/check.sh`;
  - `BodyPolicy.swift`, for the image box only;
  - every file in the inventory below;
  - `PLAN.md` and `CLAUDE.md`, for the constraint.
- Tests: `PaletteTests`, `PaletteColourTests`, the `accentAssetMatchesPalette` app test.

**Inventory of today's literals**, from the survey on 2026-12-03:
- 22 colours in `Theme.swift`, plus its 6 event-tint values;
- 47 hex values elsewhere, 14 of them account-colour data;
- 53 uses of `.white` or `.black`;
- one colour built from components.

The name each one becomes:

| Today | Where | Becomes |
| --- | --- | --- |
| 22 colours and the 6 event-tint values | `Theme.swift` | Their palette names: `text`, `secondary`, …, `eventBlue`, `eventBlueText`, … |
| `goodBackground`, `goodText`, `badBackground`, `badText` | `Theme.swift` | Q1's names |
| `.white` behind a card on another surface | `TodayRail`, `InviteCard`, `EventInspector`, `TrailRail`, `SweepRail`, `AccountsSettings`, `AppearanceSettings`, the quick reply in `ReadingPane`, an invite or suggestion block in `WeekView`, a free slot in `FreeTimesBlock` | `elevated` |
| `.white` window content | `ComposeWindow`, `FreeTimesBlock`, `MessageList` (table and rows), the inner ring of a selected event in `WeekView` | `content` |
| `.white` text and marks on the accent | `MailSidebar`, `CalendarSidebar`, `WeekView`, `MessageListColumn`, `InviteCard`, `ComposeWindow`, `SweepRail`, `ApprovalQueueList`, `FreeTimesBlock`, the selected row in `MessageCellView`, the Appearance cards | `onAccent` |
| `.white` chip on a selected row | `ApprovalQueueList`, `ChipView` | `chipOnSelection` |
| `.white` selected segment; `.black.opacity(0.12)` | `ModeSwitch`, `CalendarScreen` | `segmentPill`; `segmentShadow` |
| `#1D1D1F`, `#5E5E63` | `MessageCellView`, `ChipView`, `GroupCellView`, `ComposeEditor`, `AppearanceSettings` | `text`, `secondary` |
| `#0A7C86` | Unread dot; selected row fill (`MessageRowView`) | `accentText`; `accent` |
| `#F0F0F3`, `#E9E9ED`, `#E4F2F3` | `ChipView`; `MonthView`, `WeekView`; `AppearanceSettings` | `field`, `hourLine`, `accentTint` |
| `#E4E4EA` | `ReadingPane`, `EventInspector`; `ComposeWindow` | `avatar`; `pressed` |
| `#8E8E96` | `AppearanceSettings`, `WeekView`, `FreeTimesBlock`, `TrailRail` | `ring` |
| `#B3261E`, `#1F7A4D` | `AttachmentOpener`, `ComposeWindow`, `TrailRail` | `errorText`, `allowedText` |
| `Color(.sRGB, 236/255 …, opacity: 0.45)` | `WeekView` | `weekend` |
| `#B9B9C0`, `#C9C9D0`, `#DCDCE1` | `AppearanceSettings` | `sketchMid`, `sketchFaint`, `sketchSoft` |
| `#F2F2F4`, `#E2E2E6`, `#8A8A8E` (CSS) | `BodyPolicy`'s image box | `imageBox`, `imageBoxEdge`, `imageBoxText` |
| `"#5E5E63"` when an account or calendar is unknown | `MessageListModel`, `InviteCardModel`, `TodayRailModel`, `WeekLayout`, `SweepModel`, `ComposeFields`, `ApprovalReviewPane`, `AccountsSettings` | `AccountColours.unknown` (data) |
| The six colours for new accounts | `AccountsSettingsModel.accountPalette` | `AccountColours.forNewAccounts` (data) |

- [ ] **Step 1: Snapshot tooling, and the "before" set.**
  1. Add the web view drawing to `DebugSnapshot`, `scripts/snapshots.sh` and `scripts/compare-snapshots.swift`.
  2. Take the set of every screen at 1440 × 940 from the DM1 commit, into `build/snapshots/before`:
     - Mail in both layouts, with an HTML email open and with the invite card;
     - Calendar, as week, day and month;
     - Compose;
     - Settings: Accounts, Appearance, Agents and Shortcuts;
     - Subscriptions, Sweep's rail, and Needs approval;
     - About and Acknowledgements;
     - the Add iCloud account sheet with an error.
  3. Run the script twice in a row and compare the two sets: expected 0 pixels differ. If not, find what moves (the clock, a caret) and pin it before going on.
  4. Commit: `git commit -m "build(app): snapshot every screen and compare two sets"`
- [ ] **Step 2: Write the failing tests.**

  `PaletteTests`:
  - `namesAreUnique`;
  - `matchesTheSpecTable`: names and light values from section 13, in order; dark values join in DM3;
  - `everyPairNamesTwoColours`.

  `PaletteColourTests`, in the app:
  - `colourResolvesTheLightValue`;
  - `accentAssetMatchesPalette`.

  `scripts/check-colours.sh scripts/check-colours-fixtures`: reports one hit per kind of literal, and none in the file of things that must not trip it. Run it on `App/` and `FermataScreens` today and keep its output: expected, every literal in the inventory above, and nothing else.
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement, one screen group at a time**: shell and sidebars, Mail and the AppKit list, Calendar, Compose, Settings, Subscriptions and Approvals, About, the body's image box. After each group, take its snapshots and compare them with "before". Expected: 0 pixels differ, apart from values you approved under Q2.
- [ ] **Step 5: Add the check to `scripts/check.sh`** (a "colours" section after "boundaries"). In the same commit, add this line to the Global Constraints of both `PLAN.md` and `CLAUDE.md`, after the line on message bodies: "No colour literal outside the palette (spec section 13). Views, AppKit cells and the stylesheet for message bodies name a palette colour; `scripts/check.sh` fails on a colour written anywhere else in an app folder or in `FermataScreens`. Colours that are data, such as an account's or a calendar's, are the exception."
- [ ] **Step 6: The whole set, after.**
  1. Take the full set into `build/snapshots/after` and compare it with `before`. Expected: 0 pixels differ in every image, or only within an approved Q2 change, each listed.
  2. Write the comparison's output under "Execution notes" and send you the summary.
- [ ] **Step 7: Run `scripts/check.sh`.** Expected: exit 0, with the colours section.
- [ ] **Step 8: Commit.**
  1. `git commit -m "refactor(screens): add the palette as data"`
  2. `git commit -m "refactor(app): draw every colour from the palette"`
  3. `git commit -m "build: fail the check on a colour outside the palette"`

## Task DM3: Dark values and the contrast test

The app stays fixed to light, so nothing visible changes yet, except Q4's light event blocks if you chose the rule for both.

**Files:**
- Modify: `Palette.swift`, which gets the dark values and the full pair list.
- Create: `Appearance/AccountColours.swift`, `Appearance/EventColours.swift`, and the OKLCH half of `ColourMath.swift`.
- Tests: `ContrastTests`, `AccountColourTests`, `EventColourTests`, and `PaletteTests` (now dark values too).

**Interfaces:**

```swift
public enum Appearance: Sendable { case light, dark }
public extension PaletteColour { func value(in appearance: Appearance) -> RGBA }
public enum AccountColour {
    /// Light: the colour as stored. Dark: lightness raised to the floor (Q3), hue kept.
    public static func shown(_ stored: RGBA, in appearance: Appearance) -> RGBA
}
public enum EventColours {
    public static func block(for calendar: RGBA, in appearance: Appearance) -> (background: RGBA, text: RGBA)
}
```

- [ ] **Step 1: Write the failing tests.**
  - `ContrastTests.everyPairMeetsItsTarget`: for each pair in `Palette.pairs`, in each appearance, the ratio is at least 4.5 for text and 3 for marks, with alpha composited over the surface below. A failure names the pair, the appearance and the ratio.
  - `AccountColourTests`:
    - `lightIsUnchanged`;
    - `darkReachesThreeToOne`: the six colours for new accounts, plus 36 hues at three lightnesses;
    - `samplesLandNearTheirRows`;
    - `hueIsKept`.
  - `EventColourTests`:
    - `textMeetsFourAndAHalfOnItsBlock`, in both appearances, for the same sweep;
    - `samplesLandNearTheirRows`.
  - `PaletteTests.matchesTheSpecTable`, now with dark values.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Views that draw account colours and event blocks call `AccountColour.shown` and `EventColours.block` with the window's appearance (DM4 passes it in; here it is always light).
- [ ] **Step 4: Light snapshots** compared with DM2's "after". Expected: 0 pixels differ, or, if Q4 is the rule for both, differences only in event blocks, shown to you side by side.
- [ ] **Step 5: Run `scripts/check.sh`.** Expected: exit 0, with the contrast test in FermataScreens' run.
- [ ] **Step 6: Commit.**
  1. `git commit -m "feat(screens): add the dark palette and the contrast test"`
  2. `git commit -m "feat(screens): work out account and event colours for each appearance"`

## Task DM4: The theme, its launch option, and the live switch

**Files:**
- Create:
  - `Settings/AppTheme.swift`, in `FermataScreens`;
  - `App/Fermata/Shell/ThemeApplier.swift`.
- Modify:
  - `MailLayout.swift` (`AppPreferences.theme`) and `LaunchOptions.swift` (`-theme`);
  - `FermataApp.swift`, which drops `.preferredColorScheme(.light)` from all four scenes;
  - `AppearanceSettings.swift`;
  - `MessageCellView.swift`, `MessageRowView.swift`, `MessageList.swift`;
  - `ComposeEditor.swift`;
  - the views that draw account colours or event blocks, which pass the appearance.
- Tests:
  - `AppThemeTests`, in FermataScreens;
  - `ThemeTests`, `MessageCellViewTests`, `HTMLWriterTests` and `AppearanceSettings` cases in `ShellLayoutTests`, in the app.

**Interfaces:**

```swift
public nonisolated enum AppTheme: String, CaseIterable, Hashable, Sendable {
    case system, light, dark
    public var title: String      // "System", "Light", "Dark"
    public var summary: String    // "Follows your Mac, and changes with it.", "Always light.", "Always dark."
}
// AppPreferences
public var theme: AppTheme        // key "appearance.theme"; saved on change
public init(store: PreferenceStore, forcedMailLayout: MailLayout? = nil, forcedTheme: AppTheme? = nil)
// LaunchOptions
public let theme: AppTheme?       // -theme system|light|dark, shown for this run and not saved
```

- [ ] **Step 1: Write the failing tests.**

  `AppThemeTests`:
  - `defaultsToSystem`;
  - `savesTheChoice`;
  - `forcedThemeIsNotSaved`;
  - `unknownSavedValueIsSystem`;
  - `launchOptionReadsTheme`.

  `ThemeTests`, in the app:
  - `systemClearsTheAppAppearance`;
  - `lightAndDarkSetIt`;
  - `changeAppliesWithoutRelaunch`: the applier observes the preference.

  `MessageCellViewTests`:
  - **RF-DM-2** `layerColoursFollowAnAppearanceChange`: a cell, a chip and the unread dot made under `.aqua`, then set to `.darkAqua`, have `field`, `accentText` and `text` at their dark values;
  - `selectedRowStaysOnAccentInBoth`.

  `HTMLWriterTests`, **RF-DM-3**:
  - `sameDraftGivesSameHTMLInLightAndDark`: the same typed text, a list, a quote and a link, written under each appearance, gives identical HTML;
  - `uncolouredTextIsSentWithoutColour`: no `color` and no background anywhere in the HTML.

  Appearance settings:
  - `themeCardsAboveMailLayout`: three cards with the mock's titles and lines, then the note "In dark, emails that set no colours of their own are darkened, and designed emails keep theirs. Any email can be switched to its original colours from the message."
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement, in this order:**
  1. The preference and the launch option.
  2. `ThemeApplier`, and removing the four `.preferredColorScheme(.light)` calls.
  3. The AppKit views.
  4. The editor's typing and existing text in the dynamic `text`.
  5. The Appearance pane. Its cards draw a light half and a dark half from the palette's two values, whatever the current appearance, as the mock does.
  6. The appearance passed to the account and event colour rules.
- [ ] **Step 4: Snapshots.**
  1. Take the light set with `-theme light` and compare it with DM3's. Expected: 0 pixels differ outside the Appearance pane, which gained its Theme section.
  2. Take the dark set with `-theme dark`, and set each dark snapshot beside its `Dark*.dc.html` board. Fix differences in layout and colour. Message bodies still show light until DM5; that is expected here.
- [ ] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 6: Commit.**
  1. `git commit -m "feat(screens): add the theme preference and its launch option"`
  2. `git commit -m "feat(app): follow the theme in every window"`
  3. `git commit -m "feat(app): choose the theme in Appearance settings"`

## Task DM5: Message bodies in dark

Starts after gate 2.

**Files:**
- Create: `Mail/BodyDarkening.swift`, in `FermataScreens`; `App/Fermata/Mail/OwnColoursPage.swift`.
- Modify: `BodyPolicy.swift` (`document(for:appearance:…)`), `MessageBodyView.swift`, `ReadingPane.swift`.
- Tests:
  - `BodyDarkeningTests` and `BodyPolicyTests`, in FermataScreens;
  - `BodyAppearanceTests`, in the app: WebKit, reading computed styles from the app's own script world, as the height check does today.

- [ ] **Step 1: Write the failing tests.**

  `BodyPolicyTests.lightDocumentIsUnchanged`: for every fixture, the light document equals today's, byte for byte (**RF-DM-1**).

  `BodyDarkeningTests`, one per point in section 13:
  - `sitsOnContentWithTextColour`;
  - `defaultBlackAndGreysBecomeText`: `#000`, `black`, `windowtext`, `#222222`, `#333333`, `#444444`;
  - `otherColoursKeepHueAndReachFourAndAHalf`;
  - `linksAreAccentTextUnlessColoured`;
  - `highlightKeepsItsBackgroundAndDarkText`;
  - `imagesAreUntouched`: every `<img>` and every background image is byte for byte unchanged;
  - `whiteBlockBackgroundsAreDropped`.

  Also:
  - **RF-DM-4** `noTextUnderFourAndAHalfInADarkenedDocument`: over every darkened fixture, plus two hostile ones (dark text in a dark box on an inline element, and near-white text on a near-white block);
  - `securityPolicyIsUnchanged`: the CSP meta is still the first element, and nothing in the stylesheet loads anything.

  `BodyAppearanceTests`, in the app:
  - `darkenedBodyComputesContentBackground`;
  - `ownColoursBodyDrawsInAqua`: the web view's `effectiveAppearance` is aqua, and the line is shown;
  - `ownDarkBodyFollowsDark`: its own media rule applies;
  - **RF-DM-6** `bodyOnScreenFollowsTheSwitch`: a window showing a darkened body is switched to light, then back to dark, and the computed background follows each time.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The body stylesheet is generated from the palette: `content`, `text`, `accentText`, and the image box.
  - `MessageBodyView` reads the colour scheme from the environment and reloads when it changes.
  - The pane keeps its scroll position across the reload.
- [ ] **Step 4: Snapshots.** In dark, with the fixtures' plain email and newsletter (DM7 adds them to the fixture set), set each body beside `DarkMain.dc.html` and `DarkOriginal.dc.html`. In light, compare with DM4's light set: 0 pixels differ.
- [ ] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 6: Commit.**
  1. `git commit -m "feat(screens): darken message bodies that set no colours of their own"`
  2. `git commit -m "feat(app): show each body darkened, in its own colours or in its own dark"`

## Task DM6: Show original and Always for

**Files:**
- Create: `Store/OriginalColoursStore.swift`, in `FermataCore`; `App/Fermata/Mail/OriginalColoursBar.swift`.
- Modify:
  - `Migrations.swift`, adding `dark-original-colours`;
  - `AppDatabase.fermataOnlyTables`;
  - `MailStore`'s snapshot, which gains the set of senders;
  - `ReadingPaneModel.swift` and `ReadingPane.swift`;
  - spec section 5, adding the per-sender choice to the Fermata-only state.
- Tests:
  - `OriginalColoursStoreTests` and the existing schema test, which covers the new table through `fermataOnlyTables`;
  - `ReadingPaneOriginalTests`.

**Interfaces:**

```swift
extension MailStore {
    public func setOriginalColours(_ original: Bool, for address: String) throws   // upsert, stamps modified_at
    public func showsOriginalColours(for address: String) throws -> Bool
}
// ReadingPaneModel
public enum BodyChoice: Equatable { case asTheRuleSays, originalForThisEmail, originalForSender }
public var bodyChoice: BodyChoice
public var showOriginalLabel: String?          // "Show original" / "Back to dark"; nil in light or when not darkened
public var originalLine: String?               // "Showing this email in its original colours." /
                                               // "Mail from <name> now always opens in its original colours."
public var alwaysLabel: String?                // "Always for <name>" / "Undo"
```

- [ ] **Step 1: Write the failing tests.**

  `OriginalColoursStoreTests`:
  - `setAndReadByLowerCasedAddress`;
  - `undoKeepsTheRowWithANewModifiedAt`;
  - `survivesReopeningTheStore`, which stands in for a relaunch.

  The schema test passes for the new table: a UUID key and `modified_at`.

  `ReadingPaneOriginalTests`:
  - `showOriginalOnlyForDarkenedMailInDark`;
  - `showOriginalThenBackToDark`;
  - `alwaysForSenderThenUndo`;
  - `senderChoiceOpensTheNextEmailInOriginal`;
  - `oneEmailChoiceIsNotStored` (Q5).
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** The button sits in the message header. The bar sits above the body, with the mock's words.
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 5: Commit.**
  1. `git commit -m "feat(core): remember senders whose mail shows in its own colours"`
  2. `git commit -m "feat(mail): show original, and always for a sender"`

## Task DM7: The snapshot set, and the final check

**Files:**
- Modify: `FermataFixtures` (`mail.json`), which gains an invented plain email and an invented designed newsletter, so `-screen` can show both; `scripts/snapshots.sh`, which names the set below.

- [ ] **Step 1: Add the fixtures.** Check that `FermataFixturesTests`' counts still hold, or update them with the two new messages.
- [ ] **Step 2: Take section 13's set** with `scripts/snapshots.sh build/snapshots/final light` and again with `dark`:
  - Mail, Split;
  - Mail, List only;
  - a darkened email;
  - an email kept in its own colours;
  - the invite card;
  - Calendar, week;
  - Compose;
  - the Appearance pane.
- [ ] **Step 3: Compare.** Set each dark one beside its `Dark*.dc.html` board and each light one beside DM2's "before". Fix what differs, then send you all sixteen.
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 5: Commit** any fixes and fixture changes, by what they fix, for example `git commit -m "test(fixtures): add a plain email and a newsletter for dark mode"`.

## Done-when check

- [ ] `scripts/check.sh` passes, with the colour check and the contrast test in it.
- [ ] The snapshot set from section 13, in both appearances: Mail in both layouts, a darkened email, an email kept in its own colours, the invite card, Calendar, Compose and the Appearance pane.
- [ ] **Owner, live:** with Theme set to System, switch the Mac's appearance in System Settings while Fermata is open. Every open window changes at once: Mail, a Compose window, Settings, and a message already on screen.
- [ ] **Owner, live:** with Theme set to Dark on a light Mac, Fermata stays dark, including its menus and sheets. Set it to Light on a dark Mac, and it stays light.
- [ ] **Owner, live:** in dark, a plain email from a person is darkened, and a newsletter keeps its colours on a light page with its one line.
- [ ] **Owner, live:** "Show original" and "Back to dark" work on one email. "Always for" a sender opens their next email in its original colours, and "Undo" reverses it. Quit and relaunch: the sender's choice holds.
- [ ] **Owner, live:** write a message in dark, with a list, a quote and a link, and send it to yourself. Open it in light, in Fermata and in another mail program: dark text on white, with no grey text and no dark background.
- [ ] Record the outcome under "Done-when result", and say plainly what was not verified.

**What I already know I can't verify myself:**
- **Switching the Mac's own appearance.** That is your Mac's setting, and I won't change it. I test with `NSApp.appearance` and with window appearances, which go through the same path.
- **How your real mail sorts.** I see only the report's counts and sender names.
- **How mail sent from dark looks in other programs.**
- **The Dock icon's dark and tinted variants.** macOS draws them from `AppIcon.icon`, and section 13 leaves them to the Mac.

## Execution notes

### DM2, 2026-12-03: every colour from the palette, with the app still light

The "before" set was taken from the DM1 commit with the step 1 tooling (`bc9d643`), built in a separate worktree; "after" is this task's tree. Both at 1440 × 940 points, on the 2× display. `scripts/compare-snapshots.swift build/snapshots/before build/snapshots/after`:

```
accounts-0.png: 0 pixels differ
accounts-1.png: 0 pixels differ
agents-0.png: 0 pixels differ
agents-1.png: 0 pixels differ
appearance-0.png: 0 pixels differ
appearance-1.png: 0 pixels differ
approvals-0.png: 0 pixels differ
calendar-day-0.png: 0 pixels differ
calendar-month-0.png: 0 pixels differ
calendar-week-0.png: 0 pixels differ
compose-0.png: 0 pixels differ
compose-1.png: 0 pixels differ
mail-list-0.png: 0 pixels differ
mail-split-0.png: 0 pixels differ
subscriptions-0.png: 0 pixels differ
15 of 15 images identical
```

- No Q2 value was changed, so no pixel was expected to move. The two colours whose alpha the table rounds, `weekend` (`#ECECEE73` for 0.45) and `segmentShadow` (`#0000001F` for 0.12), moved no pixel either: the weekend columns are in `calendar-week`, the selected segment in every main window.
- Two "before" sets taken in a row from the same build were identical, 15 of 15. One earlier run differed in `calendar-week` only: the notes field in the inspector drew 3 pt taller (4,091 pixels, by at most 47/255). The eight runs of that build since, and the "after" set, all drew it the shorter way. Pinned after review: the field was 51 pt tall instead of 48, because `lineLimit(3, reservesSpace: true)` now and then reserved 17 pt a line instead of 16 (2 runs in 45). The notes field and the quick reply in a message now take a fixed height of their lines (`Theme.lines`), and `DebugSnapshot` clears focus and lays the windows out before each take and writes them only once two takes 0.3 s apart match. Then 30 runs of `calendar-week` in a row were all identical, and the whole set again matched "before", 15 of 15.
- Not in the set, for want of a `-screen` route: Mail with an HTML email open (the fixture set had none then; DM5 added one), Settings › Shortcuts, About, Acknowledgements, and the Add iCloud account sheet with an error. Their views name only palette colours, the same names the routed screens prove.
- `-calendarMode day|month` (Debug only) was added so the set includes Calendar's day and month views.

### Done-when result, 2026-12-03

**`scripts/check.sh`: exit 0.**
- The colour check passes: its self-test finds 22 hits, one in each fixture, and none in the allowed ones; then no colour is written outside the palette.
- The contrast test (`ContrastTests`) and the palette's match with the table in section 13 (`PaletteTests`) pass in FermataScreens: 245 tests in 44 suites.
- The other packages pass too: FermataCore 77 and 6 tests, FermataSync 214, FermataAgent 4. The four shared packages build for iOS, and the app's 139 tests pass.

**The snapshot set.**
- Taken with `scripts/snapshots.sh build/snapshots/final-light light` and `… final-dark dark`, at 1440 × 940 points on the 2× display. Each set has 19 images of 15 screens.
- Two screens are new in DM7: `mail-original` (the plain email in its original colours, `-showOriginal YES`) and `mail-original-plain` (Ana's plain text shown that way).
- Section 13's set is copied to `build/snapshots/final-send/` as `<light|dark>-<screen>.png`:
  - Mail Split, List only, a darkened email, an email kept in its own colours, the invite card, Calendar week, Compose and the Appearance pane, in each appearance;
  - `dark-mail-original` too, for 17 images.
- The invite card is in Mail Split, on Ana's email, which is selected by default. So `*-invite-card.png` is the same image as `*-mail-split.png`.

**Light against the earlier light sets** (`scripts/compare-snapshots.swift`):

| Against | Identical | What differs |
| --- | --- | --- |
| `dm6-light` | 15 of 19 | `mail-darkened` 3,323 px, ≤16/255; `mail-own-colours` 30,402 px, ≤29/255 (see below). Two screens are only in `final-light`. |
| `dm4-light` | 15 of 19 | Nothing: the other 4 screens are only in `final-light`. |
| `dm3` | 14 of 19 | `appearance-1` (DM4's Theme section). 4 screens are only in `final-light`. |
| DM2's `before` | 0 of 19 | Each image by the same count as DM3's table, for the same causes: Q2's light values for `secondary` and `accentText` (≤4/255), and the event blocks that Q3 and Q4 work out by rule (≤11/255). `appearance-1`: 620,598 px (DM4's Theme section). 4 screens are only in `final-light`. |

- In light, `mail-original` matches `mail-darkened` and `mail-original-plain` matches `mail-split`: 0 pixels differ in each.
- The two message bodies that differ from `dm6-light` do so because of how the snapshot takes a body (below), not because the app changed.
  - A set taken from DM6's views with the new way of taking them matches `final-light` and `final-dark`, 19 of 19 each.
  - The differences are the web view's colours rounded in another colour space, and the antialiased corners of the page and the "Read the issue" button.

**Dark against DM6 and the boards.**
- `final-dark` against `dm6-dark`: 15 of 19 identical. The differences:
  - `mail-darkened`: 14,038 px, ≤2/255;
  - `mail-own-colours`: 30,542 px, ≤52/255. Only about 170 px differ by more than 8/255, all at the antialiased corners;
  - `mail-original` and `mail-original-plain` are new.

  The causes are the same as in light.
- **Shown in its original colours, the email doesn't reflow.** `mail-original` against `mail-darkened`: every line of the HTML email keeps its left and right ends, and sits 56 pt lower, under the bar (38 pt) and its gap (18 pt).
- **Ana's plain text** sits on a light page of up to 660 pt: its 620 column, with 20 pt either side.
  - At 1440 the reading column is 567 pt, so the page is 567 pt wide and the text 527 pt. The lines re-break, as the board's two states do at the same width.
  - Where the pane has room, the column stays 620 pt in both drawings (`OriginalColoursLayoutTests`).
- **The boards.** Each dark image was compared with its `Dark*.dc.html` board, rendered at 1440 × 940, by sampling every surface, text colour and edge.
  - `DarkMain`, `DarkMainCompact`, `DarkCalendar`, `DarkCompose`, `DarkAppearance`, `DarkOriginal` and the bar in `DarkMain`'s original state all match, except:
    - where the spec wins over the board, as DM3 and DM4 found: `selectedRow` `#3C3C40` (Q2); event blocks and account colours worked out by rule (Q3, Q4); the Appearance cards, their outline and `sketchFaint`; the "on" toggle in Compose;
    - the three palette gaps below;
    - things that are older than dark mode and not on the boards: Sweep, the smart mailboxes, the remote-content bar and the quick reply.
  - `DarkPalette` differs from section 13's table only in the three values Q2 adjusted. The spec wins, and the app follows the table (`PaletteTests`).

**Blank message bodies, found and fixed.**
- At first every HTML body in every set came out blank, in light and dark alike.
- The cause: on this Mac a snapshot window never shows, because other apps' full-screen windows cover both displays. A few seconds after load, WebKit stops painting a page whose window doesn't show, so `cacheDisplay` took only the page's background.
- `DebugSnapshot` now covers each web view with WebKit's own picture of its page for the take (`WKWebView.takeSnapshot`), which WebKit draws whether the window shows or not. `DebugSnapshotTests` waits until WebKit has stopped painting, then checks that the body is in the image.
- Since then, no body has come out blank in eight sets (three light, five dark).
- Of three dark sets taken again in a row, two matched `final-dark` exactly. The third differed in `agents-0` only: the search field's prompt in the main window behind Settings was antialiased differently (1,946 px), with no message body involved.

**Owner checks** (section 13, above):
- With Theme set to System, switching the Mac's appearance changes every open window at once: Owner, not yet run.
- Theme set to Dark on a light Mac, and Light on a dark Mac, holds, menus and sheets included: Owner, not yet run.
- In dark, a plain email from a person is darkened, and a newsletter keeps its colours with its one line: Owner, not yet run.
- "Show original", "Back to dark", "Always for" and "Undo", and the sender's choice after a relaunch: Owner, not yet run.
- A message written in dark and sent to yourself reads dark on white in light, in Fermata and in another mail program: Owner, not yet run.

**What I could not verify:**
- **Switching the Mac's own appearance.** It is your Mac's setting, and I didn't change it. The tests use `NSApp.appearance` and window appearances, which go through the same path.
- **How your real mail sorts.** I see only the DM1 report's counts and sender names.
- **How mail sent from dark looks in other programs.**
- **The Dock icon's dark and tinted variants.** macOS draws them from `AppIcon.icon`.
- **The three palette gaps**, which are yours to decide: the mini-month's band, Compose's dividers, and the edge of an "on" toggle.
- **Typing with an input method** (for example, Japanese composition) in Compose and in the quick reply, in both themes.
- **The first manual run on your store** applies DM6's migration (Q6). After that, branches without the migration refuse the store until they carry it.

### After the final review, 2026-12-04

**The stray end tag (RF-DM-4), fixed at the owner's word before merging.**
- The final review found that the walk closed elements by name alone, where HTML's tree builder closes them by rules of its own. In `<p><div><span style="background-color:…">see</p><div>Friday</div></span></div>`, the `div` has already closed the paragraph, so `</p>` closes nothing and "Friday" opens inside the highlight. The walk took it for the page, and WebKit drew it `#1D1D1F` on the dark page.
- `HTMLTreeShape` now reads which elements are open as HTML does, in quirks mode with the head open, as Fermata's page has them:
  - the start tags that close a paragraph, a list item, a term or a heading;
  - cells, rows and sections closing the ones before them, and the table body and row HTML opens where none is written;
  - end tags that close nothing past a cell, a table or a block, and `</body>` and `</html>`, which close nothing.
- Where HTML would move an element or open one again, darkening can't tell what the element sits on, and the email is shown in its own colours. That covers:
  - a formatting element closed by another element's tag, which HTML opens again;
  - the adoption agency;
  - an element written in a table outside its cells;
  - a table part outside a table;
  - `html` or `body` with attributes once the body has started;
  - nesting near 500 open elements. WebKit stops nesting at 512, which the standard doesn't, and puts each new element beside the open one (found in the fix's review).
- `HTMLTreeShapeTests` gives the trees HTML's rules give for 33 markups, and the 14 the walk doesn't follow. `TreeShapeWebKitTests` holds 53 markups to WebKit's own parser, in the app's web view, through the walk's own reading.
- Some more emails may now be shown in their own colours. Re-running `scripts/body-report.sh` shows how many, in the group of bodies darkening can't read.
