# Fermata — product spec

Status: draft, 2026-11-30. Named Fermata on 2026-11-30 (working name was Cadence).

- Design mock (7 screens): https://claude.ai/artifact/Rk2YXbLNoH1Vn3dYNvkJQp
- Earlier build spec (superseded by this file): https://claude.ai/artifact/RDK7DB7KhMXBS7k65tQHkd

## 1. What this is

A native macOS mail and calendar client where the two share one window and one local store. Built for one user first (two Google Workspace accounts and iCloud), structured so other people can use it later without a rewrite.

Three things separate it from other clients:

1. **Mail and calendar are one surface.** An invite is answered against your real day. Dates found in mail become suggested events. A reply can offer free slots checked across every calendar.
2. **It follows through.** Unsubscribing is checked afterwards and escalated if the sender keeps mailing.
3. **Agents can use it safely.** A local MCP server lets AI assistants read what you allow and queue changes. Nothing is sent without a click in the app.

## 2. Scope

### MVP (v1.0)

Done when the owner uses it as his only mail and calendar client on the Mac for two weeks without opening another one.

- **Accounts:** two Google Workspace, one iCloud, generic IMAP/SMTP/CalDAV. Add, remove, choose what each syncs.
- **Mail:** unified inbox, threads, read/unread, archive, delete, flag, snooze, search, attachments, HTML rendering with remote content blocked by default.
- **Compose:** reply, reply all, forward, new, drafts, account picker, send with a delay that can be undone, 10 seconds unless changed (section 14).
- **Calendar:** week, day, month across all accounts, plus a built-in local calendar that needs no account.
- **Invites:** accept, maybe, decline, propose a new time, from the email itself.
- **Bridge:** clash detection on invites, dates detected in mail offered as events, free-times block in Compose, Today rail.
- **Subscriptions:** header-based unsubscribe run with a watch period and escalation (section 7).
- **Sweep:** mail that needs no reply, cleared one message at a time (section 11).
- **Find:** search that reads a sentence, says what it searched, and puts files first (section 12).
- **Agents:** local MCP server, approval queue, per-account agent access, activity log (section 8).

### v1.x (after MVP, in this order unless usage says otherwise)

1. **Meeting brief.** Before each event, the Today rail shows the last thread with the attendees, files they sent, and open items.
2. **Renewals.** Recurring charges detected from receipt mails, put on the calendar ahead of renewal, with a yearly total.
3. **Waiting on reply that chases.** Sent mail that asked for something and got no answer resurfaces with a drafted nudge.
4. **Wrong-hat guard.** Warn before send when the From account does not match the thread or the recipients' domain.
5. **Commitments ledger.** Promises found in mail, tracked against the calendar. Needs a language model; delivered through the MCP server, not built into the client.

### v2: iPhone app

Planned, after the Mac MVP ships. Not designed yet.

- **Carries over:** the store, sync engine, both backends, OAuth, outbox, subscriptions logic, clash and free-slot code. Mail state lives at the provider, so the two devices agree through it.
- **Built new:** every screen, for touch. A smaller cache: a recent window of mail, older mail fetched on demand.
- **Fermata-only state syncs through CloudKit** in the user's own iCloud account: snoozes, sender rules, subscription status and watch dates, local calendars, the approval queue, private event notes, the senders whose mail always opens in its original colours. No Fermata server. "On this Mac" becomes "On my devices".
- **No MCP server on the phone.** The phone shows and approves what agents queued on the Mac.
- **Open decision, blocks v2 design: notifications.** iOS does not let an app stay connected to a mail server in the background. Without a server, new mail appears on open plus whatever background refresh iOS grants. Instant push needs a server that watches the mailbox, which ends "no Fermata server" and, for Google, likely brings the third-party security assessment the Mac app avoids. The owner has not decided.

Two things are done during the MVP so v2 is not a rewrite (they are constraints in the plan):

1. `FermataCore` and `FermataSync` build for iOS from phase 0. Nothing Mac-only goes into them.
2. Fermata-only state is keyed by UUID, never by local row ID, so it can sync later.

### Parked (no version assigned)

- Unsubscribe through footer links and web forms.
- Microsoft 365, Exchange, Yahoo, Proton and Fastmail presets.
- Google OAuth verification, onboarding, localisation. (Notarised release builds and updates are no longer parked: see "Release builds" and "Updates" in section 9.)
- Server-side send later, rules beyond sender rules, contacts sync. (Dark mode is no longer parked: see section 13.)

## 3. Architecture

Four layers. Nothing skips a layer.

| Layer | What it is | Rule |
| --- | --- | --- |
| App | SwiftUI shell; AppKit for the message list and compose editor; web view for message bodies | Reads the store, writes actions to the outbox. Never calls the network. |
| Local store | One SQLite database in Application Support, with full-text search | The single source of truth for everything on screen. Works offline. |
| Sync engine | Its own Swift package, no UI imports | The only thing that talks to providers. Pulls changes into the store, replays the outbox. One task per account. |
| Backends | Google (Gmail API, Calendar API) and Standards (IMAP, SMTP, CalDAV) | One interface, two implementations. Views never know which one an account uses. |

Secrets (refresh tokens, app-specific passwords) live in the macOS Keychain, one item per account. Never in the database or logs.

### Local-first limits (accepted for MVP)

Mail and events go only between the provider and this Mac. There is no Fermata server. Consequences:

- Snooze, sender rules and the unsubscribe watch run only while the app is open. A blocked sender's mail can still show on the phone until the Mac processes it.
- The send delay (section 14) is local. A message still waiting when Fermata quits is sent on the next launch.
- No push when the Mac is asleep.

## 4. Providers and sign-in

| Account | Mail | Calendar | Sign-in | Approval needed from |
| --- | --- | --- | --- | --- |
| iCloud | IMAP `imap.mail.me.com:993`, SMTP `smtp.mail.me.com:465` | CalDAV (endpoint by discovery) | App-specific password | Nobody |
| GateHub | Gmail API | Google Calendar API | OAuth 2.0 with PKCE | GateHub Workspace admin |
| Interledger | Gmail API | Google Calendar API | OAuth 2.0 with PKCE | Interledger Workspace admin |

- **Gmail API, not IMAP, for Google.** IMAP needs the full-mailbox scope, which is restricted, so it saves no approval. The API gives native threads, labels and incremental sync. Scopes: `gmail.modify` (restricted), `gmail.send` (sensitive), `calendar.events`.
- **OAuth client.** One Google Cloud project, user type External (Internal admits only one organisation). In Testing, sign-ins and refresh tokens expire after seven days; publishing unverified stops that, shows an unverified-app warning at sign-in, and caps the project at 100 new users for its lifetime. This project is for personal use; a public release gets its own project and verification. The client is an iOS-type OAuth client: a public client using PKCE with no client secret, as Google's Sign-In page for iOS and macOS asks of Mac apps. Its client ID is not a secret; it lives in `App/project.yml` as `GOOGLE_CLIENT_ID` and reaches Info.plist as `FermataGoogleClientID`.
- **iCloud without an app-specific password.** Apple runs "Auth 2.0 for iCloud Mail, Calendar, and Contacts", which lets users authorise a third-party app with their Apple Account. As of 2026-12-01 it is a closed pilot: developers can register interest through a form (developer.apple.com/contact/request/icloud-oauth2), there are no public developer documents, and Outlook is the only known participant. iCloud's IMAP server already advertises `AUTH=XOAUTH2`. Fermata uses app-specific passwords until the programme opens. Sources: [Apple support 102654](https://support.apple.com/en-us/102654), [Apple support 121539](https://support.apple.com/en-euro/121539), [Apple developer forums 850313](https://developer.apple.com/forums/thread/850313).
- **iCloud SMTP on port 465.** iCloud takes implicit TLS on 465 as well as STARTTLS on 587, with the same capabilities. Fermata uses 465: Network.framework, which also carries the IMAP connection, can't upgrade a connection to TLS once it is open. Checked 2026-12-01; decided by the owner the same day.
- **Workspace admins can block it.** If an organisation has restricted Gmail, an admin must mark the app Trusted (Admin console > Security > Access and data control > API controls). Ask both admins during phase 1. Record the GateHub approval like any app with full mailbox access. Answered on 2026-12-03: the owner confirmed that both Workspaces allow Fermata's OAuth client.

Sources: [Manage App Audience](https://support.google.com/cloud/answer/15549945), [Gmail API scopes](https://developers.google.com/workspace/gmail/api/auth/scopes), [Control which apps access Workspace data](https://knowledge.workspace.google.com/admin/apps/control-which-third-party-and-internal-apps-access-google-workspace-data), [iCloud Mail server settings](https://support.apple.com/en-uz/102525). Checked 2026-11-30.

## 5. Data model

| Table | Holds | Notes |
| --- | --- | --- |
| `account` | Provider type, display name, the name on sent mail, colour, what syncs, `agent_read`, `agent_queue` | Agent flags default to off |
| `mailbox` | Folders and Gmail labels | A message can sit in several |
| `thread` | Conversation grouping | Gmail thread ID, or built from headers for IMAP |
| `message` | Headers, flags, snippet, provider IDs, list headers, authentication result | Indexed by date and thread |
| `message_body` | Plain text and sanitised HTML | Text parts downloaded in the background, newest first, after headers; an opened message goes first. Kept for offline. |
| `attachment` | Metadata and a path on disk | Downloaded on first open |
| `calendar` | One row per calendar, including local ones | Local calendars have no account |
| `event` | Start, end, recurrence rule, location, source message | Links back to its thread |
| `attendee` | Person and response status per event | |
| `suggestion` | A date found in a message, not yet an event | Feeds "Found in your mail" |
| `outbox` | Queued actions with `origin`, `needs_approval`, `approved_at` | Replayed in order, safe to retry |
| `sync_state` | Cursor per account and mailbox | History ID for Gmail; UIDVALIDITY and MODSEQ for IMAP |
| `subscription` | One row per list sender: method, URI, counts, status, watch dates | Section 7 |
| `sender_rule` | Skip-inbox and block rules | Applied by the sync engine on arrival |
| `agent_client` | Approved MCP clients | Section 8 |
| `agent_activity` | Every tool call an agent made | Shown as the trail in approvals |

Rules that hold everywhere:

- The UI never waits on the network. Every action writes to the database and the outbox first.
- Every outbox action is idempotent. Sending carries a Message-ID that is checked against Sent before any retry.
- Search is SQLite full-text over subject, sender and body. It works offline.
- Fermata-only state is anything no provider holds: snooze times, `sender_rule`, `subscription` status and watch dates, local calendars and their events, `outbox` rows awaiting approval, private event notes, the senders whose mail always opens in its original colours (`original_colours_sender`, section 13). These rows use UUID primary keys and carry a modified-at timestamp, so v2 can sync them through CloudKit.

## 6. Screens

The mock is the layout reference. This table is the behaviour reference.

| Screen | Must do |
| --- | --- |
| Mail | Sidebar (favourites, agents, accounts, smart mailboxes). Under each account, its folders other than Inbox, Drafts and Sent: Archive, then the person's own folders A to Z, then Junk and Trash (decided by the owner, 2026-12-01). A search covers every folder. Message list with filters. Reading pane. Today rail with agenda and "Found in your mail". Two layouts, chosen in Appearance: Split and List only (below). Message list stays smooth at 100,000 rows in both. Body renders with scripts off and remote content blocked. Full keyboard control, starting from Apple Mail's shortcuts (decided by the owner, 2026-12-01). |
| Calendar | Week, day, month. Calendars grouped by account, "On this Mac" first. Drag to create, move, resize. Overlaps share the column. Inspector with RSVP, people, link to the source thread, private notes. |
| Compose | Own window. From picker, recipients with autocomplete from past mail, subject, rich text, attachments, free-times block, send with undo. Offered slots are held as tentative and released when one is picked. |
| Appearance | Settings scene, above Accounts. The Theme, System, Light or Dark, shown as three cards above the Mail layout. System by default. A change applies to every open window at once, with no restart (section 13). The Mail layout, Split or List only, shown as two cards (`Appearance.dc.html`). Split by default. The choice applies to every mailbox and takes effect at once, with no restart (decided by the owner, 2026-12-03). |
| Summaries settings | Settings scene, a pane of its own before Accounts. The language summaries are written in: "Same as the thread" (the default), then each language the model handles (section 15). Decided by the owner, 2026-12-04. |
| Accounts | Settings scene. Connected accounts with sync toggles, status, and the name each account's mail is sent under (decided by the owner, 2026-12-02). Provider grid shows only what is supported. |
| Subscriptions | Section 7. |
| Sweep | Section 11. |
| Find | Section 12. |
| Needs approval | Section 8. |
| Agents settings | Section 8. |

The invite card in the reading pane is the centre of the product: the invite, the hours around it from every calendar, any clash, the next free slot, and the RSVP buttons. It is its own component with its own tests. Another person's free time is shown only inside the same Workspace; elsewhere, only your own.

**Mail layouts** (decided by the owner, 2026-12-03). Split is the list, the reading pane and the Today rail (`Main.dc.html`). List only (`MainCompact.dc.html`) has no reading pane: the list fills the space between the sidebar and the Today rail, one line per message (unread dot, sender, subject, the start of the body in the secondary colour, date chip and attachment chip, account, date), with column headings above the rows and the same day groups. Both layouts are one list, not two. In List only the header's actions act on the selected rows, and it shows only actions the app has. Several rows can be selected (⌘-click, ⇧-click, ⇧↑ and ⇧↓, ⌘A): Archive, Delete, Snooze, Flag and ⌫ act on all of them, while Reply and Forward need exactly one. Split selects one message at a time; switching to Split keeps the first selected (decided by the owner, 2026-12-03). Double-click or Return opens a message: the reading pane takes the list's place, at the wider width, and that message becomes the selection. A back button or Esc returns to the list with its selection and scroll position kept.

## 7. Subscriptions

One list of every list sender across all accounts, with volume and how often their mail is opened. The user ticks senders and starts an unsubscribe run.

**Detection.** At sync time, store `List-Unsubscribe`, `List-Unsubscribe-Post`, `List-Id` and the provider's authentication result for every message. Group by `List-Id` when present, otherwise by From address.

**Method per sender**

| Method | Condition | What the run does |
| --- | --- | --- |
| One click | HTTPS URI in `List-Unsubscribe` and `List-Unsubscribe-Post: List-Unsubscribe=One-Click` | One HTTPS POST with body `List-Unsubscribe=One-Click` |
| By email | `mailto:` URI in `List-Unsubscribe` | Sends that email from the account that received the list |
| Not automated | HTTPS URI without the Post header, or bulk mail with no usable header | Listed and locked. User opens the page, or sets a skip-inbox rule. |
| Block only | Sender fails authentication | Never contacted. Can only be blocked. |

**Safety rules for the POST.** HTTPS only. No cookies, no credentials, an ephemeral session. Redirects to another host are refused. Ten second timeout. A failure marks the sender "failed", never retried silently.

**Follow-through.** After a request the sender is watched for 10 days (one constant; a guess, tune with use). Mail arriving inside the window is ignored. Mail arriving after it sets the sender to "still mailing": a skip-inbox rule is applied and a block is offered. No mail after the window sets "quiet".

**Options.** "Also archive what they already sent" archives existing mail from the selected senders.

**Selection.** High-volume senders that are never opened are pre-ticked. Senders whose mail is read are not. Open question: whether to pre-tick at all.

## 8. Agents (MCP)

A local MCP server lets AI assistants on this Mac work with mail and calendar.

**Shape.** A small stdio executable, `fermata-mcp`, ships inside the app bundle. An agent launches it; it relays to the running app over a Unix domain socket in the app's container. The app enforces every rule; the shim has no logic and no data access of its own. If the app is not running, the server reports that and offers no tools.

**Three tiers of tools**

| Tier | Tools | Rule |
| --- | --- | --- |
| Read | `search_mail`, `read_thread`, `read_attachment` (text only), `list_events`, `find_free_slots`, `list_suggestions`, `list_subscriptions` | Runs without asking, only in accounts with `agent_read` on |
| Queue | `create_draft`, `propose_event`, `respond_to_invite`, `archive_messages`, `propose_unsubscribe_run` | Writes an outbox row with `needs_approval`. Only in accounts with `agent_queue` on. |
| Not offered | send, permanent delete, settings, accounts | No tool exists |

**Rules**

- There is no send tool. An agent can only create a draft. Approval happens in the app, by a click or keystroke from the user.
- Agent access is per account and off by default for every new account.
- A new client must be approved in the app on first connection. The client name is self-declared, so this is consent, not authentication: any process running as the user can start the shim. The controls that matter are the per-account switches and queue-only writes.
- Mail content returned to an agent is marked as untrusted content. Nothing inside an email can approve an action.
- Every tool call is written to `agent_activity`. The approval screen shows the trail that led to each queued action: the calls made and what was read.
- Bulk actions (archive many, an unsubscribe run) open the full list before anything moves.

**Before building.** Check the current MCP specification and whether an official Swift SDK exists. This area moves quickly.

## 9. Decisions

Calls made by Claude, open to change before phase 0.

| Decision | Call | Why |
| --- | --- | --- |
| UI framework | SwiftUI shell, AppKit for message list and editor, web view for bodies | SwiftUI is fastest for layout; long lists and rich text behave better in AppKit |
| Local store | SQLite through GRDB, FTS5 | Control of schema, indexes, concurrency; testable headless |
| Calendar data | Own sync, not EventKit | The app must answer invites itself. As far as known, EventKit cannot set a reply. Verify before phase 4. |
| IMAP library | `swift-nio-imap` 0.5.0 for parsing and its client handler; Fermata's own session on top, over Network.framework | Spiked against iCloud on 2026-12-01: builds in Swift 6 mode, tests without a network connection, read every Message-ID; SwiftMail lost some. Approved by the owner. Record: phase 1 plan, task 1.3 |
| Build order | iCloud first, Google in phase 3 | Progress never waits on an admin (confirmed by owner) |
| macOS target | Current macOS only | One user |
| Unsubscribe | Header-based only for MVP | Confirmed by owner |
| Name | Fermata | Chosen by owner. Product name is "Fermata", not "Fermata Mail". Preferred domain: fermata-mail.com, with a no-hyphen or get- variant if free. No trademark search done yet. |
| Message bodies | Text parts download in the background, newest first; attachments only when opened | Offline search covers body text. Decided by the owner, 2026-12-01 |
| Snooze | Local only: the message stays in the server's inbox, Fermata hides it until the time, then shows it at the top of its inbox until it is opened | No server writes, and nothing is lost if the Mac is off at the snooze time; v2 syncs snoozes through CloudKit. Until then the phone still shows snoozed mail. Decided by the owner, 2026-12-01 |
| Name on sent mail | Set per account in Accounts settings. While it is empty, mail goes out from the bare address | An account's display name labels the account ("iCloud"), not the person. Decided by the owner, 2026-12-02 |
| Release builds | A `v*` tag builds the app for Apple silicon, signs it with Developer ID, notarises it and publishes it as a GitHub release, the way the owner's Keber app does (`docs/releasing.md`). People download the disk image, which opens to the usual drag-to-Applications window; the zip beside it is what Check for Updates installs | Taken out of "Parked" by the owner, 2026-12-02. Disk image asked for by the owner, 2026-12-03. Wider distribution stays parked; for updates see "Updates" |
| Updates | Check for Updates, in the app menu and in About Fermata, uses Sparkle. It reads the feed published with the latest GitHub release, checks the update's EdDSA signature and installs it in place. Fermata looks only when the person asks: no automatic or background checks, and no system profile sent | Decided by the owner, 2026-12-02. A check is one request to GitHub, which sees the Mac's IP address and Fermata's version. Each release is signed with the owner's update key (`docs/releasing.md`) |
| Send delay | Settings › Compose: Off, 10 s, 30 s, 1 min or 2 min, 10 s by default, one value for every account, kept in UserDefaults. A send waits in the Outbox on this Mac; Undo, Edit and Send now win or lose against the send as it starts. Quitting with a message waiting asks; a message overdue after a quit or a sleep is sent on return, with a notice | Decided by the owner, 2026-12-03, from GitHub issue 5 (section 14). Two minutes at most: the Mac can't send while asleep or while Fermata is closed |
| About Fermata | Its own window: icon, name, version and build, a few lines on what Fermata is, Check for Updates, Acknowledgements, and a link to the project on GitHub. Acknowledgements shows the licence, and any NOTICE, of every package the app links | Decided by the owner, 2026-12-02. Apache 2.0 asks for both to travel with the binaries; `scripts/acknowledgements.sh` keeps the list current and `scripts/check.sh` fails when it falls behind |
| Google mail | Gmail labels are mailboxes, and All Mail (every message not in Spam or Trash) is a Google account's Archive, so archiving removes the Inbox label. Sign-in uses an iOS-type OAuth client with PKCE and no client secret, in a web session that shares Safari's | Decided by the owner, 2026-12-03 (phase 3 plan). If Google refuses the iOS client's redirect on a Mac, the fallback is a Desktop client with a loopback redirect |
| Sweep and Find | In the MVP, built as phase 6b after Subscriptions. Both are free | Asked for by the owner, 2026-12-02, after a design exploration of what people dislike in mail apps. "Never again" reuses the unsubscribe machinery |
| Mail layout | Two layouts, Split and List only (section 6), chosen in Settings › Appearance. Split by default. One choice for every mailbox, applied at once. It is a preference, not Fermata-only state: kept in UserDefaults, never in the store, and it does not sync | Decided by the owner, 2026-12-03. Accent colour, themes, row density and per-mailbox layouts are not part of it |
| Dark mode | A light and a dark appearance (section 13). Theme in Settings › Appearance: System (the default), Light or Dark, applied at once to every window. Every colour is a palette name with a light and a dark value, and `scripts/check.sh` rejects a colour written anywhere else. In dark, each email is darkened, kept in its own colours or shown in its own dark version, decided by reading its HTML; "Show original" switches one email and "Always for" its sender | Decided by the owner, 2026-12-03, from GitHub issue 2; taken out of "Parked". The theme is a preference, like the mail layout: UserDefaults, never the store, not synced. The per-sender choice is Fermata-only state. A choice of accent colour, a high-contrast variant and switching on a schedule are not part of it |
| Summaries | On demand only: "Summarise" on a thread over 200 unquoted words (section 15). Written by Apple's on-device model through Foundation Models: nothing else, no tools, no network. Shown as plain text and never passed on. Kept in the store as derived data, not Fermata-only state and not synced, and dropped when the thread changes. Written in the thread's language, or in the one chosen in Settings › Summaries, a preference kept in UserDefaults and not synced. Free | Decided by the owner, 2026-12-03 (GitHub issue 8); the questions in `docs/plans/summaries.md` answered on 2026-12-04, and the language setting added the same day. Mail never leaves the device. The model is small, so long threads go in parts, and a thread in a language it can't read is declined whatever language is chosen |
| The word "sweep" | Means the Sweep screen (section 11) only. What Subscriptions does to ticked senders is an "unsubscribe run", and the agent tool is `propose_unsubscribe_run` | Two meanings of one word would confuse both the interface and this spec. Call by Claude, 2026-12-02 |

Still open: what belongs in the Sweep pile (section 11 is Claude's proposal, not yet confirmed by the owner); open source or closed; whether to pre-tick subscriptions; server-side Gmail filters for blocks (needs another scope) or local rules only; for v2, whether the iPhone app needs instant new-mail notifications (section 2).

## 10. Risks

| Risk | What to do |
| --- | --- |
| A Workspace blocks the app | Ask both admins in phase 1. If one declines, decide whether two of three accounts is enough. Both allow it (owner, 2026-12-03). |
| Sync is subtly wrong (duplicates, lost flags) | Idempotent outbox, headless tests on recorded responses, a "resync this mailbox" command from day one |
| HTML mail breaks or tracks | Scripts off, remote content blocked, per-sender allow list |
| Agent misuse through hostile mail | No send tool, queue-only writes, approval in app only, activity trail |
| MVP is large | Phases end in something used daily; stop-and-check after phase 5 |
| Nobody else wants it | Check after MVP whether the bridge, unsubscribe, Sweep, Find and agent features are used daily before any distribution work |

## 11. Sweep

One screen that shows inbox mail needing no reply, one message at a time, until none is left. It replaces scrolling and deleting. Added by the owner on 2026-12-02. Layout: `design/mock/Sweep.dc.html`.

**What is in the pile.** A message in any inbox is in the pile when one of these holds. All of it is read from headers the store already keeps. No model is involved.

| Kind | Rule |
| --- | --- |
| List mail | Has `List-Id` or `List-Unsubscribe` |
| Automated | `Auto-Submitted` other than `no`; or `Precedence: bulk` or `list`; or a From address whose local part is `noreply`, `no-reply` or `donotreply` |
| Calendar reply | A `text/calendar` part with `METHOD:REPLY` |

**What never is.** Mail from an address the owner has sent mail to. Mail in a thread the owner has written in. An invitation awaiting an answer. Flagged or snoozed mail. A message the owner chose Keep for.

**Order.** Senders with the most messages in the pile come first, so the bulk offer appears early. Newest first within a sender.

**The card.** Kind, account, time, sender, subject, the first lines, and one reason when a fact is on hand: how many of this sender's last messages were opened, how many more like it are in the pile, or that the event already shows a calendar reply. No reason is invented. The mock's richer reasons ("you merged this one yourself") are illustration, not scope.

**Actions**

| Action | What happens |
| --- | --- |
| Done | Archived through the outbox |
| Snooze | Hidden until tomorrow 08:00, as snooze works elsewhere |
| Keep | Stays in the inbox, flagged, and never returns to the pile |
| Never again | List mail: an unsubscribe run for that sender (section 7), and the sender's mail in the pile is archived. Other mail: a skip-inbox rule. Held for ten seconds before anything is sent |

Each action has a bulk form: every pile message from the same sender, or all calendar replies at once. Undo reverses the last action. After the ten seconds an unsubscribe request cannot be recalled, and the screen says so. Nothing is deleted.

**Elsewhere.** The sidebar shows the size of the pile. Agents get no Sweep tool in the MVP.

## 12. Find

Search as its own screen. It opens from the search field and the Search shortcut. It answers three complaints people have about mail search: results that silently stop, no way to tell what was searched, and files buried inside messages. Added by the owner on 2026-12-02. Layout: `design/mock/Find.dc.html`.

**Reading the query.** Typed text is split into filters and words by fixed rules. No model is involved.

| Typed | Becomes |
| --- | --- |
| `from` or `to` and a name or address | A person filter, matched against people in past mail |
| `has` and `pdf`, `image`, `attachment`, `invite` or `link`; or one of those words alone | A kind filter |
| `today`, `yesterday`, `this week`, `last week`, `last month`, a month name, a year | A date filter |
| `in` and a mailbox name | A mailbox filter |
| Anything else | Words for the full-text index. All must match, the last as a prefix |

The filters show as chips that can be removed, and one line repeats what was typed and how it was read.

**Scope.** Everywhere by default: every mailbox of every account, Archive, Junk and Trash included. A switch narrows it to all inboxes, and then says how many matches lie outside.

**Results.** In this order: the best match; attachments of matching messages, newest first; conversations with the matching words marked. Attachments match by file name. Text inside attachments is not searched in the MVP; the mock's "page 2" line is illustration.

**What it says about itself.** How many messages were searched. How many have no body on this Mac yet. Whether the result was cut off, with a way to see the rest. That it worked offline.

**Ask the server too.** One button repeats the search on the provider and merges anything the Mac does not hold.

**Narrowing.** A rail with date presets, kinds, accounts and the people in the results.

## 13. Dark mode

Fermata has a light and a dark appearance. Added by the owner on 2026-12-03, from GitHub issue 2; dark mode was parked until then, and every window was fixed to light. Layout: the `Dark*.dc.html` files and `Appearance.dc.html` in `design/mock/`.

**The setting.** Settings › Appearance has a Theme choice above the Mail layout: System, Light and Dark, shown as three cards. System is the default. It follows the Mac and changes with it, live. Light and Dark hold, whatever the Mac is set to. A change applies to every open window at once, with no restart. Like the mail layout, it is a preference: kept in UserDefaults, never in the store, and it does not sync.

**What follows the Mac and not the setting.** The app icon. macOS picks its light, dark or tinted variant from the Mac's own appearance. Everything inside Fermata's windows, menus and panels follows the setting.

**The palette.** Every colour has one name and two values. The table below is the source, and the app's palette is written from it. Views, AppKit cells and the stylesheet for message bodies use a name, never a value, and `scripts/check.sh` fails on a colour written anywhere else. A colour that is data (an account's or a calendar's) is not a palette entry; the rule further down covers it.

| Name | Light | Dark | Used for |
| --- | --- | --- | --- |
| `content` | `#FFFFFF` | `#1C1C1E` | Window content: list, reading pane, compose body |
| `sidebar` | `#ECECEE` | `#262628` | Sidebars |
| `sidebarBorder` | `#D9D9DE` | `#38383B` | Edge of a sidebar |
| `rail` | `#F7F7F9` | `#232325` | Today rail, inspector, bars |
| `panel` | `#FAFAFB` | `#222224` | Inset panel, such as the day strip in the invite card |
| `elevated` | `#FFFFFF` | `#2C2C2F` | Cards and buttons that sit on another surface |
| `field` | `#F0F0F3` | `#343437` | Search field, chips, quiet buttons |
| `hairline` | `#E3E3E7` | `#323235` | Dividers and card edges |
| `hourLine` | `#E9E9ED` | `#2C2C2F` | Hour lines in the calendar |
| `weekend` | `#ECECEE73` | `#FFFFFF09` | Weekend columns in the week view |
| `control` | `#D0D0D6` | `#48484C` | Edge of a button or input |
| `dashed` | `#B9B9C0` | `#5A5A60` | Dashed edge of a suggestion in the reading pane |
| `ring` | `#8E8E96` | `#7A7A82` | Unticked radio ring; dashed edge of a free slot in Compose and of a mail suggestion in Calendar; a trail marker |
| `selectedRow` | `#D3D3D9` | `#3C3C40` | Selected row in a sidebar |
| `avatar` | `#E4E4EA` | `#3A3A3E` | Initials circle in the reading pane and the inspector |
| `pressed` | `#E4E4EA` | `#3A3A3E` | A quiet toggle that is on |
| `segmentTrack` | `#DCDCE1` | `#141416` | Track of a segmented control |
| `segmentPill` | `#FFFFFF` | `#48484C` | Selected segment |
| `segmentShadow` | `#0000001F` | `#00000080` | Shadow under the selected segment |
| `text` | `#1D1D1F` | `#F2F2F4` | Primary text |
| `secondary` | `#5B5B60` | `#A6A6AD` | Secondary text and quiet icons |
| `toolbarIcon` | `#3A3A3F` | `#C9C9CF` | Toolbar icons |
| `accent` | `#0A7C86` | `#0A7C86` | Filled accent: primary buttons, the selected message. White text on it |
| `accentText` | `#0A7983` | `#30B4C0` | Accent used as text, an icon, an outline or the unread dot. The dark value is the app icon's teal |
| `accentTint` | `#E4F2F3` | `#12393D` | Tinted accent background |
| `chipOnSelection` | `#FFFFFF` | `#075A62` | A chip on the selected message |
| `onAccent` | `#FFFFFF` | `#FFFFFF` | Text and marks on `accent` |
| `warningBackground` | `#FFF4E0` | `#3A2E14` | Clash notice |
| `warningText` | `#5C3A00` | `#F5C97A` | Text on the clash notice |
| `goodBackground` | `#E6F4EA` | `#173A25` | Approved banner, a quiet sender |
| `goodText` | `#0B3D1E` | `#9DDCB4` | Text on it |
| `badBackground` | `#FDE7E5` | `#44201C` | A sign-in error, a sender still mailing |
| `badText` | `#7A1410` | `#FFB4AB` | Text on it |
| `errorText` | `#B3261E` | `#FF8A80` | One-line errors, and a refused call in the trail |
| `allowedText` | `#1F7A4D` | `#5DC98F` | An allowed call in the trail |
| `nowLine` | `#D93025` | `#FF6B5E` | The current-time line |
| `accountBlue` | `#3B6FE0` | `#6C96F2` | Account and calendar colour (sample: Work) |
| `accountOrange` | `#F09A1A` | `#F09A1A` | Account and calendar colour (sample: Personal) |
| `accountPurple` | `#5B2A86` | `#A77BD6` | Account and calendar colour (sample: third account) |
| `eventBlue` | `#DCE6FB` | `#1F2F52` | Event block, blue calendar |
| `eventBlueText` | `#1B3A80` | `#BFD2FF` | Text on it |
| `eventOrange` | `#FDE9C8` | `#44321A` | Event block, orange calendar |
| `eventOrangeText` | `#5C3A00` | `#F5C97A` | Text on it |
| `eventPurple` | `#E9DDF5` | `#36264A` | Event block, purple calendar |
| `eventPurpleText` | `#46206B` | `#DCC4F5` | Text on it |
| `sketchMid` | `#B9B9C0` | `#6A6A70` | The small windows drawn on the Appearance cards |
| `sketchFaint` | `#C9C9D0` | `#4A4A4F` | The same |
| `sketchSoft` | `#DCDCE1` | `#4A4A4F` | The same |
| `imageBox` | `#F2F2F4` | `#2C2C2F` | Box standing in for a blocked image in a message body |
| `imageBoxEdge` | `#E2E2E6` | `#3A3A3E` | Its edge |
| `imageBoxText` | `#6E6E72` | `#A6A6AD` | Its alt text |

- A value with eight hex digits carries an alpha: `weekend` and `segmentShadow` are drawn over what lies beneath them. The rows from `weekend` on that the first draft lacked were added by the owner on 2026-12-03 (`docs/plans/dark-mode.md`, Q1): the app already drew them.
- There are two accents. `accent` is a fill, the same in both appearances, with white text on it. `accentText` is the accent as text, an icon, an outline or the unread dot; its dark value is the teal of the dark app icon.
- Surfaces get lighter as they rise: `content` is the darkest, then `rail` and `sidebar`, then `elevated` and `field`.
- The palette records which text colours go on which surfaces. A headless test checks every such pair in both appearances: 4.5:1 for text, 3:1 for icons and other marks. Four values were adjusted so every pair the app draws meets its target: `secondary` and `accentText` in light, `imageBoxText` in light and `selectedRow` in dark (owner, 2026-12-03; `docs/plans/dark-mode.md`, Q2).

**Account and calendar colours.** They keep their hue. In dark, a colour whose OKLCH lightness is under 0.67 is raised to 0.67, with its chroma lowered only as far as staying in sRGB needs, so each reaches at least 3:1 against `content`. An event block is a tint of the calendar's colour with text of the same hue: a dark tint with light text in dark, a light tint with dark text in light. Both are worked out by rule in both appearances, not looked up, because calendars arrive with any colour. The blue, orange and purple rows in the palette show the result to aim for. The lightness floor and the rule for light were decided by the owner on 2026-12-03 (`docs/plans/dark-mode.md`, Q3 and Q4).

**Message bodies.** In light, nothing changes. In dark, each email is shown one of three ways, decided by reading its sanitised HTML when it is shown. No script runs and nothing is fetched to decide.

| The email | Shown |
| --- | --- |
| Plain text, or HTML that sets no background of its own | Darkened |
| Sets a background of its own: a background colour that is not white or near-white, or a background image, on the body, a table, a cell or any block | In its own colours, on a light page inside the dark pane (`DarkOriginal.dc.html`), with one line saying why |
| Declares a dark version of its own (a `color-scheme` or `supported-color-schemes` that includes dark, or a `prefers-color-scheme: dark` rule) | Its own dark version |

A darkened email:

- sits on `content`, and text with no colour of its own is `text`;
- has the black and dark-grey text that mail programs write by default turned into `text`;
- keeps the hue of any other text colour, lightened until it reaches 4.5:1;
- shows links in `accentText`, unless the sender coloured them;
- keeps a highlight (a background on a run of text), with the text on it left dark;
- never has an image changed. Nothing is inverted.

**Show original.** A darkened email has a "Show original" button in its header. It shows that email in its own colours on a light page, and a bar offers "Always for" the sender. "Back to dark" undoes it for the email, and the same bar undoes it for the sender. The choice for one email lasts while Fermata runs and is not stored (owner, 2026-12-03). The per-sender choice is Fermata-only state, kept by address like the remote-content allow list, with a UUID key and a modified-at time so that v2 can sync it.

**Compose.** The editor follows the theme. The message that is sent never does: text the person did not colour is sent with no colour at all, and the theme's background is never written into the message. The same draft written in light and in dark produces the same HTML, and a test holds that. A quoted message is sent as it was received.

**Snapshots.** A launch option forces the theme, as one forces the mail layout. The snapshot set covers, in both appearances: Mail in both layouts, a darkened email, an email kept in its own colours, the invite card, Calendar, Compose and the Appearance pane.

**Scope.** Every screen the Mac app has today, including the ones still running on fixtures. Screens built later use the palette from their first commit. The iOS app uses the same palette and the same rules for message bodies; until it has a settings screen of its own it follows the system.

**Not included.** A choice of accent colour, a high-contrast variant, and switching on a schedule (System does that through the Mac).

**First thing to prove.** On real mail from the owner's accounts, the background rule sorts correctly: mail written by people in Gmail, Apple Mail and Outlook is darkened, and newsletters and receipts keep their own colours. If it does not, the rule changes before anything else is built.

## 14. Send delay

Send waits before it sends, and the wait can be set. Added by the owner on 2026-12-03, from GitHub issue 5. It replaces the fixed ten-second undo. Layout: `MainSending.dc.html`, `Outbox.dc.html`, `ComposeSettings.dc.html` and `SendQuit.dc.html` in `design/mock/`.

**The setting.** Settings › Compose, a new pane after Appearance: Off, 10 seconds, 30 seconds, 1 minute, 2 minutes. The default is 10 seconds. It is one value for every account. It is a preference: kept in UserDefaults, never in the store, and it does not sync. A change applies from the next Send; a message already waiting keeps the time it was given.

**Why two minutes is the most.** The Mac cannot send while it is asleep or while Fermata is closed. With a longer delay, a message could sit for hours after the lid closes, and the person would believe it had gone. Sending at a chosen time is "send later", which stays parked (section 2).

**After Send.** The compose window closes. Nothing goes to the provider until the delay ends, so everything here is local and needs no server call.

- A banner at the foot of the main window says "Sending in 0:28", with the subject and the first recipient, and three actions.
- **Undo** cancels the send. The message is a draft again, in Drafts, and no window opens.
- **Edit** cancels the send and opens the draft in a compose window as it was: recipients, attachments, From account and thread.
- **Send now** ends the delay.
- With several messages waiting, the banner shows the one that goes first and says how many more are waiting; that count opens the Outbox.
- With the delay Off there is no banner and no undo. The message goes at once.
- When the time is up but the message can't go yet (there is no connection, for example), the banner goes. The Outbox keeps the message as "Waiting to send", and Undo and Edit still work there, because nothing has gone. This holds with the delay Off too.
- The "Undo Send" shortcut does Undo.

**The Outbox.** A mailbox in the sidebar's favourites, under Drafts, shown only while it holds something. It lists the sends that are waiting, each with the time left, and the sends that failed or keep failing. Selecting a waiting message shows it with the same three actions. While the Outbox is open the banner is hidden, because the same controls are on screen. A send that has been tried and keeps failing offers Edit only, not Undo: an earlier try may have reached the server. The notice at the foot of the message list for a failed send stays as it is, except that its Open Draft, for a send still being tried, is that same Edit. An agent's draft that the person approved (section 8) waits out the same delay and appears here like any other send.

**Checks before sending.** Anything that checks a message at Send, such as the wrong-hat guard in the backlog, runs when Send is clicked, before the delay starts. It runs again when an edited message is sent.

**Quitting, sleep and restart.**

- Quitting while a message waits: Fermata asks (`SendQuit.dc.html`). "Send Now and Quit" sends, then quits; a message that hasn't gone within 10 seconds (no connection, a slow server) stays waiting, and Fermata quits anyway. "Don't Quit" stays. "Quit" leaves the message waiting.
- Fermata also asks about a message whose time is up but that hasn't gone. A send that keeps failing doesn't make it ask: the notice already reports it.
- A logout, restart or shutdown never asks: it counts as "Quit".
- A message whose time passed while Fermata was closed or the Mac was asleep is sent as soon as Fermata runs again, and a notice says so: "1 message was sent when Fermata reopened." After a sleep it says "1 message was sent when your Mac woke." Either notice stays until it is clicked away. The lines after Undo or Send now go after 4 seconds.

**Exactly once.** Undo, Edit and Send now each either win or lose against the send as it starts. None can produce a second copy, and none can cancel a message that has begun to go. When Undo or Edit loses, Fermata says the message was already sent. The race is tested with an injected clock.

**iPhone.** iOS stops an app that is left, so there the delay ends when the app goes to the background: a waiting message is sent at that moment. The setting and the banner are otherwise the same.

**Exact values.** The choices are 0, 10, 30, 60 and 120 seconds, and the default is 10. "Send Now and Quit" waits at most 10 seconds. The ten-second hold on "Never again" in Sweep (section 11) is its own value and does not follow this setting.

**Not included.** A delay per account, a delay over two minutes, and sending at a chosen time.

## 15. Summaries

A summary of the open thread, or of one long email, written on the device by the model that comes with macOS and iOS. Added by the owner on 2026-12-03 (GitHub issue 8). It is the first feature in Fermata that uses a language model. Layout: `MainSummary.dc.html` in `design/mock/`, and `PhoneSummary.dc.html`, `PadSummary.dc.html` and `DuoSummary.dc.html` in `design/mock/touch/`.

**Where the model runs.** Apple's on-device model, through the Foundation Models framework. Nothing else: not Apple's Private Cloud Compute, not another provider, not a Fermata server. No mail leaves the device for a summary, and making one needs no network.

**The control.** "Summarise", in the reading pane's toolbar on the Mac and beside the thread's title on touch. It shows when the thread holds more than 200 words that are not quoted text, and is absent otherwise.

**Opening a thread.** With "Summarise when a thread opens" on, in Settings › Summaries, opening such a thread summarises it once it has been open for half a second, as "Summarise" would; a thread left before then is not summarised (owner, 2026-12-05). The setting is on unless turned off. It is a preference like the language: kept in UserDefaults, never in the store, and it does not sync. Opening never makes a summary where one is kept, shown or hidden. A summary the opening can't make is not announced: nothing shows, and "Summarise" stays and says why when pressed. If the model failed or does not handle the thread's language, opening the thread again does not try again until the thread changes; if the model was missing, turned off or not ready, the next opening asks it again. Opening adds nothing over a line "Summarise" gave. Otherwise summaries are made only when asked for. Fermata never runs the model for a thread that is not on screen, nor in the background. Until the iOS app has a settings screen of its own, it summarises only when asked.

**What a summary is.** A card above the thread, as wide as the thread's header (owner, 2026-12-05), with up to three parts, each one or two plain sentences, and each left out when the thread gives nothing for it:

| Part | Says |
| --- | --- |
| Where it stands | The state of the matter after the last message |
| Decided | What the people in the thread agreed |
| Asked of you | What someone wants from the person reading, and by when if the thread says |

Under the parts, one fixed line: the summary was written by the model on this device, nothing left the device, and a summary can be wrong, so the messages are the record. The card can be hidden, and "Summarise" becomes "Hide summary" while it shows. The mail itself is never changed.

**What the model is given.** The stored text of each message, the same text search uses, oldest first, each marked with its sender and date. Quoted replies and signatures are removed, so the same words are not counted several times. Attachments are not read, and remote content is never fetched for a summary.

**Long threads.** How much the model takes in one request depends on the device, and is read from the system when needed, never written into the code. A thread that fits is summarised in one request. A longer one is summarised in parts, oldest first, and the parts are combined into one summary. The person does nothing differently and sees one card.

**Language.** Fermata works out the thread's main language on the device. If the model does not handle it, Fermata declines and says so, whatever language summaries are set to; it does not guess. Otherwise the summary is written in the language chosen in Settings › Summaries, a pane of its own before Accounts. "Same as the thread", the default, writes it in the thread's language; any other entry writes it in that language. The list holds "Same as the thread", then one entry per language the model on the device handles, read from the system, never written into the code. A language is one entry however many regions the model lists for it. If the chosen language is no longer one the model handles, the summary is written in the thread's language. The choice is a preference, like the mail layout: kept in UserDefaults, never in the store, and it does not sync. Until the iOS app has a settings screen of its own, its summaries are in the thread's language. (The setting was added by the owner on 2026-12-04, after a German email was summarised in German.)

**When a summary can't be made.** After "Summarise", one line in place of the card, and nothing else (an opening shows nothing, as above):

| Reason | Line |
| --- | --- |
| The device has no model | "This Mac has no model for summaries." |
| Apple Intelligence is turned off | "Apple Intelligence is turned off on this Mac. Turn it on in System Settings to summarise." |
| The model is not ready yet | "The model on this Mac is still getting ready. Try again later." |
| The language is not handled | "This thread is in Slovenian, which the model on this Mac cannot summarise yet." |
| The model failed or refused | "The model could not summarise this thread." |

On an iPhone or iPad the line names that device. A reason the system gives that Fermata does not know shows the first line. Each line is text only, with no button. Fermata does not retry by itself.

**Mail is untrusted.** An email can carry text written to steer a model. So the model is given no tools and can do nothing but return text. Its answer is shown as plain text only: nothing in it becomes a link or a button, no formatting in it is interpreted, and its length is capped. A summary is never passed on: not to an agent, not to the search index, not into a draft, not into the outbox.

**Agents.** Summaries are not offered over MCP. An assistant has its own model and reads the thread itself (section 8).

**Keeping a summary.** A summary is kept on the device with the thread and the messages it covered, and shown again without running the model. When the thread gains a message, the old summary is dropped. A kept summary written in another language than the one now chosen is not shown: "Summarise" makes a new one, which replaces it. It is derived data: it is not Fermata-only state, it does not sync, and deleting it loses nothing.

**Shared by both apps.** The logic (what to send, splitting, combining, the reasons for declining, the cache) is shared. Tests run headless against a stand-in model; none needs Apple Intelligence. The same model wrapper is what the missing-attachment check (GitHub issue 4) may later ask for a second opinion. That check does not depend on it.

**Exact values.** The control appears above 200 unquoted words. Opening summarises a thread once it has been open for half a second. A summary has at most three parts of at most two sentences each. Each part is also kept within 300 characters (owner, 2026-12-04) by whole sentences: a second sentence that would pass 300 is left out, and only a first sentence longer than 300 is cut, at a word, with "…" (owner, 2026-12-05).

**Not included.** A summary anywhere but above the open thread: not in the message list, not in a notification. Summaries of attachments. Any model that is not on the device. Translation. Turning a summary into actions.

**First thing to prove.** The model is good enough. Before any screen is built, a debug command summarises a chosen thread from the local store and prints the result, and the owner judges it on ten real threads in English. If the summaries are not worth reading, the feature stops there.
