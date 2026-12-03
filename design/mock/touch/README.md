# UI mock sources: iPhone, iPad and iPhone Duo

Snapshot of the touch pages of the design mock, taken on 2026-12-03. The live, clickable version is at https://claude.ai/artifact/Rk2YXbLNoH1Vn3dYNvkJQp (private to the owner), on the pages "iPhone", "iPad" and "iPhone Duo".

Like the Mac files one folder up, these `.dc.html` files do not render on their own. Read them: every size, colour and piece of sample data is inline in the markup, and the script block at the bottom of each file holds the fixture data and the interactions.

`docs/SPEC.md` is the behaviour reference. Where it and the mock disagree, the spec wins.

## One app, three layouts

It is one iOS app. What changes is the room it has:

| Room | Devices | Layout |
| --- | --- | --- |
| Narrow | iPhone; iPhone Duo closed | One screen at a time, tab bar at the bottom (`Phone*.dc.html`, `DuoClosed.dc.html`) |
| Two panes | iPhone Duo open | A slim rail on the left edge, then two panes that meet at the fold: list, card or draft on the left half; message, choices or calendar on the right (`Duo*.dc.html`) |
| Three columns | iPad | Sidebar, list, detail (`Pad*.dc.html`) |

On the open Duo nothing sits on the fold: the divider between the two panes is the fold line. That is why it has a rail and not a tab bar, whose middle tab would land on the fold.

## Files

| File | Screen | Frame |
| --- | --- | --- |
| `PhoneInbox.dc.html` | iPhone: unified inbox, with the Sweep banner and the search field | 390 x 844 |
| `PhoneMessage.dc.html` | iPhone: message with an invitation and its clash | 390 x 844 |
| `PhoneCompose.dc.html` | iPhone: reply with the free-times block | 390 x 844 |
| `PhoneSummary.dc.html` | iPhone: a thread with its summary (spec section 15) | 390 x 844 |
| `PhoneCalendar.dc.html` | iPhone: calendar, day | 390 x 844 |
| `PhoneSweep.dc.html` | iPhone: Sweep (spec section 11) | 390 x 844 |
| `PhoneFind.dc.html` | iPhone: Find (spec section 12) | 390 x 844 |
| `PhoneApprovals.dc.html` | iPhone: agents, needs approval | 390 x 844 |
| `PhoneTabs.dc.html` | iPhone: the shared tab bar | 390 x 83 |
| `PadMail.dc.html` | iPad: sidebar, list, message | 1180 x 820 |
| `PadCompose.dc.html` | iPad: reply beside the calendar | 1180 x 820 |
| `PadSummary.dc.html` | iPad: list, and a thread with its summary | 1180 x 820 |
| `PadCalendar.dc.html` | iPad: work week, with the invitation to answer | 1180 x 820 |
| `PadSweep.dc.html` | iPad: Sweep | 1180 x 820 |
| `PadFind.dc.html` | iPad: Find, results and preview | 1180 x 820 |
| `PadApprovals.dc.html` | iPad: agents, queue and detail | 1180 x 820 |
| `PadSidebar.dc.html` | iPad: the shared sidebar | 250 x 820 |
| `DuoClosed.dc.html` | iPhone Duo closed: inbox on the outer screen | 466 x 678 |
| `DuoMail.dc.html` | iPhone Duo open: list and message | 951 x 669 |
| `DuoCompose.dc.html` | iPhone Duo open: reply beside the calendar | 951 x 669 |
| `DuoSummary.dc.html` | iPhone Duo open: list, and a thread with its summary | 951 x 669 |
| `DuoCalendar.dc.html` | iPhone Duo open: day and the invitation to answer | 951 x 669 |
| `DuoSweep.dc.html` | iPhone Duo open: Sweep | 951 x 669 |
| `DuoFind.dc.html` | iPhone Duo open: Find | 951 x 669 |
| `DuoApprovals.dc.html` | iPhone Duo open: agents | 951 x 669 |
| `DuoRail.dc.html` | iPhone Duo open: the shared rail | 64 x 669 |

## Frame sizes are for drawing, not for code

- The iPhone and iPad frames are common sizes in points. The app lays out by the room it is given, never by a device name or a fixed size.
- The iPhone Duo frames are **not Apple's figures**. Apple publishes the two screens in pixels only (inner 1878 x 2670, outer 1398 x 2034). The point sizes used here (669 x 951 open, 466 x 678 closed) were worked out from those by third parties. Take the real values, and where the fold is, from the SDK.
- The empty strip at the top and bottom of each frame stands for the safe areas. The mock draws no status bar and no keyboard.

## Shared values

- Font: system (SF Pro). 17 px body, 15 px secondary, 13 px captions, 11 px for calendar labels. Large titles 34 px on the phone, 28 px in a pane.
- Touch targets are at least 44 x 44.
- Text: `#1D1D1F` primary, `#5E5E63` secondary.
- Surfaces: `#FFFFFF` content, `#F7F7F9` grouped background, `#F0F0F3` fields and chips, `#F4F4F6` iPad sidebar, `#FAFAFB` bars and the Duo rail, `#E3E3E7` hairlines.
- Accent: `#0A7C86`, tint `#E4F2F3`. Warning: `#FFF1DD` with `#6B3A00` text. Badge: `#B4441C`.
- Account colours: Work `#3B6FE0`, Personal `#F09A1A`, third account `#5B2A86`.
- Calendar blocks: work `#E3EBFB`, personal `#FDEBD0`, an unanswered invitation or an offered time `#E4F2F3` or `#F2F9F9` with a dashed accent edge.

## Not in the mock

There is no touch design yet for Settings, Accounts (adding an account), Subscriptions, iPad in portrait, iPad Split View, or the Duo half-folded on a table.
