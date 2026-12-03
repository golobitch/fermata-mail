# UI mock sources

Snapshot of the design mock taken on 2026-11-30; Sweep and Find added, and the Sweep button and search link added to the sidebars, on 2026-12-02. The list-only mail layout and the Appearance settings pane added, and "Appearance" added to the two settings sidebars, on 2026-12-03. The dark screens, the palette and the Theme choice in the Appearance pane added later the same day. The send delay screens added, and "Compose" added to the settings sidebars, the same day. The live, clickable version is at https://claude.ai/artifact/Rk2YXbLNoH1Vn3dYNvkJQp (private to the owner).

These `.dc.html` files do not render on their own: they need the design canvas they were made in. They are here as a reference to read, not to open. Every size, colour, spacing value and piece of sample data is inline in the markup, and the script block at the bottom of each file holds the fixture data and the interactions.

| File | Screen | Frame |
| --- | --- | --- |
| `Main.dc.html` | Mail: sidebar, message list, reading pane with invite card, Today rail | 1440 x 940 |
| `MainCompact.dc.html` | Mail, list-only layout: no reading pane, one line per message (sender, subject, start of the body, chips, account, date) | 1440 x 940 |
| `Calendar.dc.html` | Calendar: week view, calendars sidebar, event inspector | 1440 x 940 |
| `Compose.dc.html` | Compose window with the free-times block | 760 x 700 |
| `Accounts.dc.html` | Settings: accounts and providers | 1000 x 740 |
| `Appearance.dc.html` | Settings: appearance, the Theme choice (System, Light, Dark) and the choice between the Split and List only mail layouts | 1000 x 740 |
| `DarkMain.dc.html` | Dark: Mail with a plain email darkened, and "Show original" (spec section 13) | 1440 x 940 |
| `DarkOriginal.dc.html` | Dark: Mail with a designed email kept in its own colours on a light page | 1440 x 940 |
| `DarkMainCompact.dc.html` | Dark: Mail, list-only layout | 1440 x 940 |
| `DarkCalendar.dc.html` | Dark: Calendar, week | 1440 x 940 |
| `DarkCompose.dc.html` | Dark: Compose | 760 x 700 |
| `DarkAppearance.dc.html` | Dark: Settings, appearance | 1000 x 740 |
| `DarkPalette.dc.html` | Every colour by name, with its light and dark value. The table in spec section 13 is the source; this is the same list drawn | 1000 x 1008 |
| `MainSending.dc.html` | Mail just after Send: the banner with Undo, Edit and Send now, and Outbox in the sidebar (spec section 14) | 1440 x 940 |
| `Outbox.dc.html` | Mail: the Outbox, with a waiting send and one that could not be sent yet | 1440 x 940 |
| `ComposeSettings.dc.html` | Settings: compose, the send delay | 1000 x 740 |
| `SendQuit.dc.html` | What Fermata asks when you quit with a message waiting | 460 x 236 |
| `MainSummary.dc.html` | Mail: a thread with its summary, written on the Mac (spec section 15). The script's `view` prop holds the other states | 1440 x 940 |
| `Subscriptions.dc.html` | Subscriptions: unsubscribe that sticks | 1440 x 940 |
| `Sweep.dc.html` | Sweep: one message at a time, four actions (spec section 11) | 1440 x 940 |
| `Find.dc.html` | Find: search results (spec section 12) | 1440 x 940 |
| `Approvals.dc.html` | Agents: needs approval, with the trail | 1440 x 940 |
| `Agents.dc.html` | Settings: agents (MCP) | 1000 x 800 |
| `canvas.json` | Position and title of each frame on the canvas | |

Shared values used across all screens:

- Font: system (SF Pro), 13 px base, 11 px for labels and metadata.
- Text: `#1D1D1F` primary, `#5E5E63` secondary.
- Surfaces: `#FFFFFF` content, `#ECECEE` sidebar, `#F7F7F9` rails, `#E3E3E7` hairlines.
- Accent: `#0A7C86` (alternatives in each file's props: `#2F5BD0`, `#B4441C`, `#6B4FBB`).
- Account colours: Work `#3B6FE0`, Personal `#F09A1A`, third account `#5B2A86`.
- Sidebar 220 wide, toolbar rows 52 high, list rows 28 high, corner radius 6 to 12.

The mock is the layout reference. `docs/SPEC.md` is the behaviour reference. Where they disagree, the spec wins.
