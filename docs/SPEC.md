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
- **Compose:** reply, reply all, forward, new, drafts, account picker, send with a 10 second undo.
- **Calendar:** week, day, month across all accounts, plus a built-in local calendar that needs no account.
- **Invites:** accept, maybe, decline, propose a new time, from the email itself.
- **Bridge:** clash detection on invites, dates detected in mail offered as events, free-times block in Compose, Today rail.
- **Subscriptions:** header-based unsubscribe sweep with a watch period and escalation (section 7).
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
- **Fermata-only state syncs through CloudKit** in the user's own iCloud account: snoozes, sender rules, subscription status and watch dates, local calendars, the approval queue, private event notes. No Fermata server. "On this Mac" becomes "On my devices".
- **No MCP server on the phone.** The phone shows and approves what agents queued on the Mac.
- **Open decision, blocks v2 design: notifications.** iOS does not let an app stay connected to a mail server in the background. Without a server, new mail appears on open plus whatever background refresh iOS grants. Instant push needs a server that watches the mailbox, which ends "no Fermata server" and, for Google, likely brings the third-party security assessment the Mac app avoids. The owner has not decided.

Two things are done during the MVP so v2 is not a rewrite (they are constraints in the plan):

1. `FermataCore` and `FermataSync` build for iOS from phase 0. Nothing Mac-only goes into them.
2. Fermata-only state is keyed by UUID, never by local row ID, so it can sync later.

### Parked (no version assigned)

- Unsubscribe through footer links and web forms.
- Microsoft 365, Exchange, Yahoo, Proton and Fastmail presets.
- Google OAuth verification, auto-update, onboarding, localisation. (Notarised release builds are no longer parked: see "Release builds" in section 9.)
- Server-side send later, rules beyond sender rules, contacts sync, dark mode.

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
- Undo send is a local delay. Quitting inside the window sends on next launch.
- No push when the Mac is asleep.

## 4. Providers and sign-in

| Account | Mail | Calendar | Sign-in | Approval needed from |
| --- | --- | --- | --- | --- |
| iCloud | IMAP `imap.mail.me.com:993`, SMTP `smtp.mail.me.com:465` | CalDAV (endpoint by discovery) | App-specific password | Nobody |
| GateHub | Gmail API | Google Calendar API | OAuth 2.0 with PKCE | GateHub Workspace admin |
| Interledger | Gmail API | Google Calendar API | OAuth 2.0 with PKCE | Interledger Workspace admin |

- **Gmail API, not IMAP, for Google.** IMAP needs the full-mailbox scope, which is restricted, so it saves no approval. The API gives native threads, labels and incremental sync. Scopes: `gmail.modify` (restricted), `gmail.send` (sensitive), `calendar.events`.
- **OAuth client.** One Google Cloud project, user type External (Internal admits only one organisation). In Testing, sign-ins and refresh tokens expire after seven days; publishing unverified stops that, shows an unverified-app warning at sign-in, and caps the project at 100 new users for its lifetime. This project is for personal use; a public release gets its own project and verification.
- **iCloud without an app-specific password.** Apple runs "Auth 2.0 for iCloud Mail, Calendar, and Contacts", which lets users authorise a third-party app with their Apple Account. As of 2026-12-01 it is a closed pilot: developers can register interest through a form (developer.apple.com/contact/request/icloud-oauth2), there are no public developer documents, and Outlook is the only known participant. iCloud's IMAP server already advertises `AUTH=XOAUTH2`. Fermata uses app-specific passwords until the programme opens. Sources: [Apple support 102654](https://support.apple.com/en-us/102654), [Apple support 121539](https://support.apple.com/en-euro/121539), [Apple developer forums 850313](https://developer.apple.com/forums/thread/850313).
- **iCloud SMTP on port 465.** iCloud takes implicit TLS on 465 as well as STARTTLS on 587, with the same capabilities. Fermata uses 465: Network.framework, which also carries the IMAP connection, can't upgrade a connection to TLS once it is open. Checked 2026-12-01; decided by the owner the same day.
- **Workspace admins can block it.** If an organisation has restricted Gmail, an admin must mark the app Trusted (Admin console > Security > Access and data control > API controls). Ask both admins during phase 1. Record the GateHub approval like any app with full mailbox access.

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
- Fermata-only state is anything no provider holds: snooze times, `sender_rule`, `subscription` status and watch dates, local calendars and their events, `outbox` rows awaiting approval, private event notes. These rows use UUID primary keys and carry a modified-at timestamp, so v2 can sync them through CloudKit.

## 6. Screens

The mock is the layout reference. This table is the behaviour reference.

| Screen | Must do |
| --- | --- |
| Mail | Sidebar (favourites, agents, accounts, smart mailboxes). Under each account, its folders other than Inbox, Drafts and Sent: Archive, then the person's own folders A to Z, then Junk and Trash (decided by the owner, 2026-12-01). A search covers every folder. Message list with filters. Reading pane. Today rail with agenda and "Found in your mail". Message list stays smooth at 100,000 rows. Body renders with scripts off and remote content blocked. Full keyboard control, starting from Apple Mail's shortcuts (decided by the owner, 2026-12-01). |
| Calendar | Week, day, month. Calendars grouped by account, "On this Mac" first. Drag to create, move, resize. Overlaps share the column. Inspector with RSVP, people, link to the source thread, private notes. |
| Compose | Own window. From picker, recipients with autocomplete from past mail, subject, rich text, attachments, free-times block, send with undo. Offered slots are held as tentative and released when one is picked. |
| Accounts | Settings scene. Connected accounts with sync toggles, status, and the name each account's mail is sent under (decided by the owner, 2026-12-02). Provider grid shows only what is supported. |
| Subscriptions | Section 7. |
| Needs approval | Section 8. |
| Agents settings | Section 8. |

The invite card in the reading pane is the centre of the product: the invite, the hours around it from every calendar, any clash, the next free slot, and the RSVP buttons. It is its own component with its own tests. Another person's free time is shown only inside the same Workspace; elsewhere, only your own.

## 7. Subscriptions

One list of every list sender across all accounts, with volume and how often their mail is opened. The user ticks senders and starts a sweep.

**Detection.** At sync time, store `List-Unsubscribe`, `List-Unsubscribe-Post`, `List-Id` and the provider's authentication result for every message. Group by `List-Id` when present, otherwise by From address.

**Method per sender**

| Method | Condition | What the sweep does |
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
| Queue | `create_draft`, `propose_event`, `respond_to_invite`, `archive_messages`, `propose_unsubscribe_sweep` | Writes an outbox row with `needs_approval`. Only in accounts with `agent_queue` on. |
| Not offered | send, permanent delete, settings, accounts | No tool exists |

**Rules**

- There is no send tool. An agent can only create a draft. Approval happens in the app, by a click or keystroke from the user.
- Agent access is per account and off by default for every new account.
- A new client must be approved in the app on first connection. The client name is self-declared, so this is consent, not authentication: any process running as the user can start the shim. The controls that matter are the per-account switches and queue-only writes.
- Mail content returned to an agent is marked as untrusted content. Nothing inside an email can approve an action.
- Every tool call is written to `agent_activity`. The approval screen shows the trail that led to each queued action: the calls made and what was read.
- Bulk actions (archive many, sweep) open the full list before anything moves.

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
| Release builds | A `v*` tag builds the app for Apple silicon, signs it with Developer ID, notarises it and publishes it as a GitHub release, the way the owner's Keber app does (`docs/releasing.md`) | Taken out of "Parked" by the owner, 2026-12-02. Auto-update and wider distribution stay parked |

Still open: open source or closed; whether to pre-tick subscriptions; server-side Gmail filters for blocks (needs another scope) or local rules only; for v2, whether the iPhone app needs instant new-mail notifications (section 2).

## 10. Risks

| Risk | What to do |
| --- | --- |
| A Workspace blocks the app | Ask both admins in phase 1. If one declines, decide whether two of three accounts is enough. |
| Sync is subtly wrong (duplicates, lost flags) | Idempotent outbox, headless tests on recorded responses, a "resync this mailbox" command from day one |
| HTML mail breaks or tracks | Scripts off, remote content blocked, per-sender allow list |
| Agent misuse through hostile mail | No send tool, queue-only writes, approval in app only, activity trail |
| MVP is large | Phases end in something used daily; stop-and-check after phase 5 |
| Nobody else wants it | Check after MVP whether the bridge, sweep and agent features are used daily before any distribution work |
