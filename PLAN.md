# Fermata Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Tasks use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a native macOS mail and calendar client with a shared local store, header-based unsubscribe runs, Sweep and Find, and a local MCP server with an approval queue.

**Architecture:** Four layers: App (SwiftUI/AppKit) reads only the local SQLite store and writes actions to an outbox; a UI-free sync engine is the only code that talks to providers, through one backend interface with two implementations (Google APIs; IMAP/SMTP/CalDAV). Agents reach the app through a stdio MCP shim that relays to the running app, which enforces every rule.

**Tech Stack:** Swift 6, SwiftUI + AppKit, WKWebView, GRDB (SQLite + FTS5), Swift Testing, URLSession, ASWebAuthenticationSession, Keychain Services, XcodeGen (the app project is generated from `App/project.yml`). IMAP: `swift-nio-imap` 0.5.0 (parser and client handler) with our own session over `swift-nio-transport-services`, chosen in task 1.3.

**Spec:** [`docs/SPEC.md`](docs/SPEC.md). Design mock: https://claude.ai/artifact/Rk2YXbLNoH1Vn3dYNvkJQp (sources in [`design/mock/`](design/mock/))

## How to use this plan

This is the master plan: phases, tasks, the interfaces between them, and the check that ends each phase. The spec covers several subsystems, so step-level plans are written one phase at a time, at the start of that phase, into `docs/plans/phase-N-<name>.md`. Later phases depend on findings from earlier ones (the IMAP library, EventKit, the MCP SDK), so writing their steps now would be guessing.

Do not start a phase until the one before passes its "Done when". The one exception so far: phase 3 started before phase 2's sign-off, at the owner's request (2026-12-03).

Work outside the phases is done only at the owner's request and noted here. So far: the List only mail layout, with several rows selectable, and the Appearance settings pane that chooses it (spec sections 6 and 9), a small feature asked for on 2026-12-03 during phase 3. It has no step plan; its check is `scripts/check.sh` and snapshots of both layouts and the pane against `design/mock/MainCompact.dc.html` and `design/mock/Appearance.dc.html`. Dark mode (spec section 13, GitHub issue 2), asked for on 2026-12-03 and built on the List only work, has its own step plan: [`docs/plans/dark-mode.md`](docs/plans/dark-mode.md). Then the send delay (spec section 14, GitHub issue 5), asked for on 2026-12-03: step plan [`docs/plans/send-delay.md`](docs/plans/send-delay.md). Summaries (spec section 15, GitHub issue 8), asked for on 2026-12-03, has its own step plan: [`docs/plans/summaries.md`](docs/plans/summaries.md).

## Global Constraints

- macOS only. Deployment target: macOS 27.0, the macOS major on the dev Mac when the project was created (checked 2026-12-01: macOS 27.0.1, Xcode 27.0, Swift 6.4). iOS 27.0 for `FermataCore`, `FermataSync` and `FermataScreens`. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency on, in every package.
- `FermataCore`, `FermataSync` and `FermataScreens` import no UI framework (no SwiftUI, AppKit, UIKit, WebKit).
- `FermataCore`, `FermataSync` and `FermataScreens` declare both macOS and iOS in `Package.swift` and must build for both. No macOS-only API in any of them. `FermataAgent` and the App target are macOS-only. This is preparation for the v2 iPhone app.
- The logic behind the app's screens (models, navigation, formatters, the sync controller) lives in `FermataScreens`. The App target keeps the views and the code that needs AppKit, SwiftUI or WebKit; every `.swift` file in `App/Fermata` imports SwiftUI or AppKit.
- Fermata-only state (spec section 5) uses UUID primary keys and a modified-at timestamp, never a local row ID, so it can sync through CloudKit in v2.
- The App target and `FermataScreens` never import a networking API for mail or calendar. All provider traffic goes through `FermataSync`.
- Secrets only in Keychain. Never in SQLite, UserDefaults, logs or fixtures.
- Every outbox action is idempotent and safe to replay.
- Message bodies render with JavaScript disabled and remote content blocked unless the sender is on the allow list.
- No colour literal outside the palette (spec section 13). Views, AppKit cells and the stylesheet for message bodies name a palette colour; `scripts/check.sh` fails on a colour written anywhere else in an app folder or in `FermataScreens`. Colours that are data, such as an account's or a calendar's, are the exception.
- Summaries use Apple's on-device model only (spec section 15): `FoundationModels` is imported in `OnDeviceSummaryModel.swift` alone, `PrivateCloudComputeLanguageModel` appears nowhere, no type conforms to `Tool`, every `LanguageModelSession` is made with `tools: []`, and the summary code uses no networking API. `scripts/check.sh` enforces each.
- No analytics, no telemetry, no Fermata server.
- Tests run headless with `swift test` in each package. No test hits a live account; live checks are manual and listed per phase.
- Commits: commitizen (conventional commit) style, grouped by functionality. No AI co-author or attribution lines.
- Exact values from the spec: send delay choices 0, 10, 30, 60 and 120 s, default 10 s; unsubscribe watch window 10 days; one-click POST body `List-Unsubscribe=One-Click`; POST timeout 10 s; agent account flags default off.

## Review Focus

Failure modes the spec implies but states no test for. Each is pinned to a task below (marked RF-n).

1. **RF-1 Double send.** The app crashes after SMTP/API accepted a message but before the outbox row was marked done. On relaunch the message must not be sent twice.
2. **RF-2 Cursor reset.** IMAP `UIDVALIDITY` changes, or Gmail answers that the history ID is too old. The mailbox resyncs fully with no duplicates and no loss of local-only state (snooze, outbox, suggestions).
3. **RF-3 Sign-in expires.** A refresh token is revoked or hits the seven-day Testing expiry. That account shows "needs sign-in", keeps its local data, and the other accounts keep syncing.
4. **RF-4 Hostile or broken MIME.** Unknown charset, missing boundary, 50 MB attachment, 30 levels of nesting. The message appears with a fallback body; sync never crashes or stalls.
5. **RF-5 Time zones and recurrence.** A weekly event created in another time zone, crossing the Europe/Ljubljana DST change, with one cancelled instance. Clash detection and free slots are right on both sides of the change.

## File Structure

```
fermata/
  README.md
  CLAUDE.md                        standing rules for agents working in this repo
  PLAN.md
  scripts/
    generate-project.sh            xcodegen generate for App/project.yml
    check.sh                       boundaries, package build and test, iOS builds, app build and test
  docs/
    SPEC.md
    plans/                         step-level plan per phase, written at phase start
      backlog.md                   small known issues no phase task covers yet
  design/
    mock/                          UI mock sources, one file per screen (layout reference)
  Packages/
    FermataCore/                   models, store, outbox, search. No UI, no network.
      Sources/FermataCore/
        Models/                    Account, Mailbox, Thread, Message, Event, Subscription ...
        Store/                     Database.swift, Migrations.swift, one *Queries.swift per table group
        Outbox/                    OutboxAction.swift, Outbox.swift
        Search/                    SearchIndex.swift
        Dates/                     DateDetector.swift, FreeSlots.swift, Clash.swift, OverlapLayout.swift
        Policy.swift               the spec's exact values
        ToolCatalog.swift          MCP tool names by tier (spec section 8), shared by the server and the screens
      Sources/FermataFixtures/     phase 0 sample data (JSON), screen-only values, synthetic mail
      Tests/FermataCoreTests/
      Tests/FermataFixturesTests/
    FermataSync/                   engine and backends. No UI.
      Sources/FermataSync/
        Engine/                    SyncEngine.swift, AccountWorker.swift, OutboxRunner.swift
        Backends/Backend.swift     the two protocols below
        Backends/Standards/        IMAPBackend, SMTPSender, CalDAVBackend, MIME parsing
        Backends/Google/           GmailBackend, GoogleCalendarBackend, OAuth
        Secrets/                   Keychain.swift
        Subscriptions/             ListHeaders.swift, Unsubscriber.swift, Watcher.swift
        Invites/                   ICalendar.swift, InviteReply.swift
      Tests/FermataSyncTests/
        Fixtures/                  recorded IMAP transcripts, Gmail JSON, .eml, .ics
    FermataScreens/                the logic behind the app's screens. No UI framework, no network.
      Sources/FermataScreens/      AppModel, the *Model types, Navigator, formatters, SyncController
      Tests/FermataScreensTests/
    FermataAgent/                  MCP server
      Sources/FermataAgent/        ToolRegistry.swift, Policy.swift, SocketServer.swift, Activity.swift;
                                   ToolCatalog.swift re-exports FermataCore's ToolCatalog
      Sources/fermata-mcp/         main.swift (stdio shim, no logic)
      Tests/FermataAgentTests/
  App/
    project.yml                    XcodeGen spec; Fermata.xcodeproj is generated and gitignored
    Fermata/
      FermataApp.swift
      Shell/                       Sidebar, window layout, navigation
      Mail/                        MessageList (AppKit), ReadingPane, InviteCard, TodayRail
      Calendar/                    WeekView, DayView, MonthView, EventInspector
      Compose/                     ComposeWindow, Editor (AppKit), FreeTimesBlock
      Subscriptions/               SubscriptionsView
      Approvals/                   ApprovalQueueView, TrailView
      Settings/                    AccountsSettings, AgentsSettings
    FermataTests/                  tests that need the app's AppKit, SwiftUI or WebKit code (xcodebuild test)
```

## Interfaces between packages

These names are fixed here so every phase uses the same ones.

```swift
// FermataSync/Backends/Backend.swift
public protocol MailBackend: Sendable {
    var accountID: Account.ID { get }
    func listMailboxes() async throws -> [RemoteMailbox]
    func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet
    func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage
    func apply(_ action: MailAction) async throws
    func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID
}

public protocol CalendarBackend: Sendable {
    var accountID: Account.ID { get }
    func listCalendars() async throws -> [RemoteCalendar]
    func fetchChanges(in calendar: RemoteCalendar.ID, since cursor: SyncCursor?) async throws -> EventChangeSet
    func upsert(_ event: EventDraft, in calendar: RemoteCalendar.ID) async throws -> RemoteEvent.ID
    func delete(_ event: RemoteEvent.ID) async throws
    func respond(to event: RemoteEvent.ID, with response: InviteResponse) async throws
}

// Thrown by any backend call; the engine reacts by type.
public enum BackendError: Error { case needsSignIn, cursorInvalid, rateLimited(retryAfter: Duration), transient(underlying: Error), permanent(underlying: Error) }
```

```swift
// FermataCore/Outbox/OutboxAction.swift
public struct OutboxAction: Codable, Sendable, Identifiable {
    public let id: UUID                      // idempotency key
    public let accountID: Account.ID
    public let kind: Kind                    // .send, .archive, .delete, .flag, .snooze, .rsvp, .upsertEvent, .unsubscribe, ...
    public let origin: Origin                // .user or .agent(clientID:)
    public var needsApproval: Bool
    public var approvedAt: Date?
    public var state: State                  // .queued, .running, .done, .failed(reason)
}
```

```swift
// FermataCore/ToolCatalog.swift: phase 7's ToolRegistry registers exactly these names. It lives in
// FermataCore, not FermataAgent, so Agents settings and the approval queue in FermataScreens build
// for iOS. FermataAgent keeps the name: `public typealias ToolCatalog = FermataCore.ToolCatalog`.
public enum ToolCatalog {
    public static let read: [String]         // runs without asking, in accounts with agent read access on
    public static let queue: [String]        // writes an outbox row that waits for approval
    public static let notOffered: [String]   // shown as what no tool can do
}
```

`MailChangeSet` carries, per message: provider IDs, headers, flags, mailbox membership, and the four list headers named in the spec (section 7). They are stored from phase 1 so phase 6 needs no resync.

---

## Phase 0: Shell

**Goal:** Every screen in the mock exists natively on fixture data, so layout problems surface before any sync code.

**Step plan:** [`docs/plans/phase-0-shell.md`](docs/plans/phase-0-shell.md)

- [x] **0.1 Project skeleton.** Xcode app target plus the three packages, empty but building, wired as local dependencies. Proof: `swift build` passes in each package; `FermataCore` and `FermataSync` also build for a generic iOS destination with `xcodebuild`, and one script runs both builds so every later phase can call it; the app launches to an empty window.
- [x] **0.2 Models and fixtures.** `FermataCore/Models` value types for everything section 5 of the spec lists; the `FermataFixtures` target (in the FermataCore package) reproduces the mock's sample data. Proof: a test decodes the fixture set and counts 3 accounts, 8 messages, the week's events.
- [x] **0.3 Window shell and sidebar.** Mail/Calendar switch, favourites, agents, accounts, smart mailboxes, navigation to each screen.
- [x] **0.4 Mail screen.** Message list (AppKit table behind a SwiftUI wrapper), reading pane with the invite card, Today rail.
- [x] **0.5 Calendar screen.** Week grid with overlap layout, now line, inspector. Day and month views can be stubs with real navigation.
- [x] **0.6 Compose window.** Fields, editor, free-times block with toggling slots.
- [x] **0.7 Settings.** Accounts and Agents panes.
- [x] **0.8 Subscriptions and Needs approval screens.** Selection and approve interactions work on fixture state.

**Done when:** side by side with the mock at 1440 by 940, each of the seven screens matches in layout, and every link in the mock's prototype has a working equivalent.

**Status:** passed and signed off by the owner on 2026-12-01 (see the step plan's "Done-when result").

## Phase 1: Store and iCloud mail, read-only

**Goal:** Real mail on screen from a real account, offline-capable.

**Step plan:** [`docs/plans/phase-1-store-icloud.md`](docs/plans/phase-1-store-icloud.md)

- [x] **1.0a Name the event payload in a queued action.** `OutboxAction.Kind.upsertEvent` encodes its associated values as `_0` and `calendarID`; give the event a label so stored JSON has named keys. Proof: an encoding test asserts the keys. Carried from the phase 0 review; must land before any outbox action is persisted.
- [x] **1.0b Snooze gets a modified-at.** `Message.snoozedUntil` is Fermata-only state (spec section 5) with no modified-at of its own; give it one, so v2 can sync it through CloudKit. Proof: a test asserts that setting or clearing a snooze stamps the time. Carried from the phase 0 review; must land before task 1.1 fixes the schema.
- [x] **1.1 Database and migrations.** GRDB setup, schema for `account`, `mailbox`, `thread`, `message`, `message_body`, `attachment`, `sync_state`. Proof: migration test creates the schema from empty and round-trips one row per table; a schema test asserts every Fermata-only table has a UUID primary key and a modified-at column.
- [x] **1.2 Keychain wrapper.** `Keychain.set/get/delete(account:kind:)`. The app signs with the owner's developer team and uses the data-protection keychain. Proof: unit test against a test keychain service name; an app test round-trips through the data-protection keychain.
- [x] **1.3 IMAP library decision.** Spike `swift-nio-imap` against the iCloud account: login, LIST, FETCH headers, IDLE. Write the outcome into `docs/plans/phase-1-*.md`. This is the one task whose output is a decision. **Decided 2026-12-01:** swift-nio-imap 0.5.0 with our own session; the record is in the phase 1 plan.
- [x] **1.4 MIME parsing.** Headers, multipart, charsets, attachments, the four list headers. Proof: fixture `.eml` tests, including **RF-4** (unknown charset, missing boundary, 50 MB attachment, deep nesting all yield a message with a fallback body and no crash).
- [x] **1.5 `IMAPBackend` read path.** `listMailboxes`, `fetchChanges`, `fetchBody` against recorded transcripts. Proof: transcript tests, including **RF-2** (a `UIDVALIDITY` change triggers a full mailbox resync with no duplicate rows and snooze state kept).
- [x] **1.6 Sync engine, read side.** `SyncEngine` with one `AccountWorker` per account, writes change sets to the store, threads IMAP mail by headers. Proof: engine test with a fake backend reaches a known store state; a failing account does not stop another (**RF-3**: `needsSignIn` marks the account and keeps its data).
- [x] **1.7 Search.** FTS5 index over subject, sender, body text. Proof: query tests.
- [x] **1.8 Wire the Mail screen to the store.** Replace fixtures with store observation. HTML rendering in a web view with scripts off and remote content blocked. Proof: a test page with a script and a remote image renders neither.
- [x] **1.9 Add iCloud account flow.** Accounts settings: email plus app-specific password, stored in Keychain, first sync with progress. A "resync this mailbox" command.
- [x] **1.10 Ask both Workspace admins** whether the OAuth client will be allowed. Not code; blocks phase 3. The owner confirmed on 2026-12-03 that both allow it.

**Done when:** the whole iCloud mailbox is synced, survives a restart, and search finds an old message with the network off.

**Status:** passed and signed off by the owner on 2026-12-01 (see the step plan's "Done-when result"). Task 1.10, carried over, was answered on 2026-12-03.

## Phase 2: Mail actions and Compose

**Goal:** A full day of iCloud mail handled here only.

**Step plan:** [`docs/plans/phase-2-actions-compose.md`](docs/plans/phase-2-actions-compose.md)

- [x] **2.1 Outbox.** `outbox` table and `OutboxAction` as defined above, with `origin` and `needsApproval` from the start. Proof: enqueue, persist, reload order tests.
- [x] **2.2 Outbox runner.** Applies actions in order through the backend, optimistic local state first, retry with backoff on `transient`. Proof: replaying a `.done` action is a no-op; an action interrupted mid-run completes exactly once.
- [x] **2.3 IMAP write path and SMTP send.** `apply` for archive, delete, flag, move; `send`. Proof: transcript tests, including **RF-1** (crash after the server accepted the message: on restart the runner finds the Message-ID in Sent and does not send again).
- [x] **2.4 Snooze and undo send.** Local timers persisted in the store. Proof: time-travel tests with an injected clock; the undo window is 10 s.
- [x] **2.5 Compose, real.** Rich text editor (AppKit), drafts saved to the store and synced, attachments, recipient autocomplete from past mail, account picker.
- [x] **2.6 Keyboard map.** Every list and reading-pane action has a shortcut; documented in Settings.
- [x] **2.7 Remote-content allow list.** A per-sender allow list (Fermata-only: UUID key, modified-at), with "Load remote content" and "Always for this sender" in the reading pane. A listed sender's images load; scripts never run. Proof: policy tests: an unlisted sender loads nothing; a listed sender loads images but no scripts or frames.
- [x] **2.8 Open received attachments.** Downloaded on first open and kept on disk (spec section 5); a message whose only part is an attachment lists it without downloading it. Proof: an attachment opened once online opens offline; a 50 MB single-part PDF lists with no body download. Added by the owner, 2026-12-01.

**Done when:** one full day of iCloud mail is handled in Fermata only, and actions taken with the network off apply after reconnecting.

**Status:** built, tested and merged to `main` on 2026-12-02. On 2026-12-03 the owner moved its live checks and sign-off to after phase 3: most of their mail is in Google Workspace, so a day of mail in Fermata needs the Google accounts (see the step plan's "Done-when check").

## Phase 3: Google backend

**Goal:** Both work accounts in the unified inbox.

**Step plan:** [`docs/plans/phase-3-google.md`](docs/plans/phase-3-google.md)

**Started** before phase 2's sign-off, at the owner's request (2026-12-03). Task 1.10 is answered: both Workspaces allow the OAuth client.

- [ ] **3.1 Google Cloud project.** External, Testing, both addresses as test users; record client ID handling in `docs/plans/phase-3-*.md`.
- [ ] **3.2 OAuth.** `ASWebAuthenticationSession` with PKCE, token refresh, tokens in Keychain. Proof: token-refresh tests with a stub server; **RF-3** for Google (a 400 `invalid_grant` on refresh sets `needsSignIn`).
- [ ] **3.3 `GmailBackend` read path.** Labels as mailboxes, native threads, incremental sync by history ID. Proof: recorded JSON tests, including **RF-2** (history ID too old triggers a full resync without duplicates).
- [ ] **3.4 `GmailBackend` write path and send.** Label changes for archive/flag, trash, send. Proof: recorded JSON tests; **RF-1** for the API send.
- [ ] **3.5 Add Google account flow** in Accounts settings, with the "needs sign-in" state and re-auth.
- [ ] **3.6 Publish the OAuth project unverified** once sign-in works, to stop the seven-day expiry.

**Done when:** both work accounts sync in the unified inbox and work mail has moved over.

## Phase 4: Calendar

**Goal:** One calendar across all accounts, plus a local one.

- [ ] **4.1 EventKit check.** Confirm whether EventKit can set an invite reply. If it can, revisit the "own sync" decision in the spec before continuing.
- [ ] **4.2 Schema.** `calendar`, `event`, `attendee`; recurrence stored as the rule plus exceptions. Proof: migration and round-trip tests.
- [ ] **4.3 Recurrence expansion and time zones.** Expand rules into instances for a date range. Proof: **RF-5** (weekly event from another zone across the DST change with one cancelled instance).
- [ ] **4.4 Local calendar.** Create, edit, delete with no account. Proof: store tests.
- [ ] **4.5 `CalDAVBackend`** for iCloud: discovery, list, sync, upsert, delete. Proof: recorded response tests.
- [ ] **4.6 `GoogleCalendarBackend`:** list, incremental sync, upsert, delete. Proof: recorded JSON tests.
- [ ] **4.7 Wire the Calendar screen.** Week, day, month from the store; drag to create, move, resize; inspector edits through the outbox.

**Done when:** an event made here shows on the phone after the next sync, and the reverse, for iCloud and both Google accounts.

## Phase 5: Invites and bridge features

**Goal:** The three flows in the mock work on real mail.

- [ ] **5.1 Invite parsing.** `ICalendar.swift` reads `text/calendar` parts into an invite model. Proof: `.ics` fixtures from Google, Apple and Outlook senders.
- [ ] **5.2 RSVP.** `respond(to:with:)`: Calendar API for Google; an iCalendar REPLY email for the standards backend. Proof: generated replies match fixtures.
- [ ] **5.3 Clash detection and free slots.** `Clash.swift`, `FreeSlots.swift` over all calendars. Proof: table-driven tests, reusing the **RF-5** case.
- [ ] **5.4 Invite card.** The real component in the reading pane: surrounding hours, clash, next free slot, RSVP, propose new time.
- [ ] **5.5 Date detection.** `DateDetector.swift` using the system data detector; results into `suggestion`. Proof: fixture sentences in English and Slovenian.
- [ ] **5.6 Today rail and "Found in your mail",** from the store.
- [ ] **5.7 Free-times block in Compose.** Offered slots written as tentative events and released when one is picked or the draft is discarded.

**Done when:** on real mail you can answer an invite from the card, add a detected date to the calendar, and send a reply offering free slots.

**Stop and check:** are the bridge features used daily? Write the answer into the spec before phase 6.

## Phase 6: Subscriptions

**Goal:** An unsubscribe run that works by header and checks that it worked.

- [ ] **6.1 Schema and aggregation.** `subscription`, `sender_rule`; group by `List-Id` then From; 30-day count and opened count. Proof: aggregation tests on fixture messages.
- [ ] **6.2 Method classification.** `ListHeaders.swift` returns one of: one click, by email, not automated, block only (authentication failed). Proof: table-driven header tests covering each row of the spec's method table.
- [ ] **6.3 `Unsubscriber`.** One-click POST with body `List-Unsubscribe=One-Click`; mailto send from the receiving account. Proof: stub-server tests for the safety rules: HTTP refused, cross-host redirect refused, no cookies sent, 10 s timeout marks "failed".
- [ ] **6.4 `Watcher`.** 10-day window; mail after it sets "still mailing" and adds a skip-inbox rule; none sets "quiet". Proof: injected-clock tests for inside, after, and no-mail cases.
- [ ] **6.5 Sender rules in the engine.** Skip-inbox and block applied on arrival. Proof: engine test.
- [ ] **6.6 Subscriptions screen, real.** List, filters, pre-selection, the run through the outbox, "also archive" option, last-run summary.

**Done when:** a run of at least ten real senders completes, and the screen shows each one's state ten days later without any manual step.

## Phase 6b: Sweep and Find

**Goal:** Mail that needs no reply is cleared one message at a time, and search says what it searched. Behaviour: spec sections 11 and 12. Layout: `design/mock/Sweep.dc.html` and `design/mock/Find.dc.html`.

Find (6b.1 to 6b.4) needs only phases 1 and 2 and can be pulled forward. Sweep's "Never again" needs phase 6.

- [ ] **6b.0 Give "sweep" one meaning.** The Subscriptions code uses the word for the unsubscribe run (`SweepModel`, `SweepFilter`, `sweepPreselected`, "Last sweep"). Rename those after the unsubscribe run, and match the screen's words to `design/mock/Subscriptions.dc.html`, before the new Sweep exists. Proof: `scripts/check.sh` passes; no "sweep" is left under `App/Fermata/Subscriptions`.
- [ ] **6b.1 Query parser.** `SearchQuery.swift` in FermataCore turns typed text into filters (person, kind, date, mailbox) and the remaining words. No model, no network. Proof: table-driven tests, one per row of the spec's table, plus text that matches no rule.
- [ ] **6b.2 Search with scope and counts.** The store answers a parsed query for a scope (everywhere, all inboxes). It returns ranked messages and their attachments, the number of messages searched, how many matches lie outside the scope, how many messages have no body yet, and whether the result was cut off. Proof: a store test for each number; a match in Archive is counted as outside "all inboxes".
- [ ] **6b.3 Ask the server too.** The backend protocol gains a search call (IMAP `SEARCH`; the Gmail query in phase 3). Results the store does not hold are fetched and merged. Proof: replay test against the fake backend; offline returns the local result and says the server was not asked.
- [ ] **6b.4 Find screen, real.** Filters as removable chips, the "read as" line, the scope switch, grouped results, the narrowing rail. Opens from the search field and the Search shortcut. Proof: view-model tests; side-by-side check against the mock, as in phase 0.
- [ ] **6b.5 Sweep pile.** `SweepPile.swift` in FermataCore selects inbox messages by the spec's rules, and never one from a person the owner has written to. Each entry carries its kind, its reason and its same-sender count. Proof: table-driven tests, one per inclusion rule and one per exclusion.
- [ ] **6b.6 Sweep actions.** Done, Snooze and Keep through the outbox and the snooze store. "Never again" through phase 6's `Unsubscriber` or a sender rule, held for ten seconds: its own value, which does not follow the send delay (spec section 14). Bulk forms act on every pile message from the sender. Undo reverses the last action. Proof: one test per action and its undo; Undo inside ten seconds sends no unsubscribe request.
- [ ] **6b.7 Sweep screen, real.** One card, four actions with their keys, progress, tallies, the end state, the count in the sidebar. Proof: view-model tests; side-by-side check against the mock.

**Done when:** on a real morning's mail the owner clears the pile with Sweep and the inbox holds only mail that needs him; and a file he remembers only by sender and month is found with Find while offline.

## Phase 7: Agents (MCP)

**Goal:** An assistant on this Mac can read allowed accounts and queue actions that wait for approval.

- [ ] **7.1 MCP check.** Read the current MCP specification and look for an official Swift SDK. Record the choice in `docs/plans/phase-7-*.md`.
- [ ] **7.2 Schema.** `agent_client`, `agent_activity`; account flags `agent_read`, `agent_queue` default off. Proof: migration test asserts both flags are false for a new account.
- [ ] **7.3 Policy.** `Policy.swift` decides allow, queue or refuse for (client, tool, account). Proof: table-driven tests: read refused when `agent_read` is off; queue refused when `agent_queue` is off; no input makes a send or permanent delete possible.
- [ ] **7.4 Tool registry.** Read tools and queue tools from the spec, each backed by store queries or outbox writes with `origin: .agent` and `needsApproval: true`. Mail content in results is marked untrusted. Proof: one test per tool; a queue tool leaves exactly one unapproved outbox row and changes nothing else; `read_thread` returns messages, never a kept summary (spec section 15).
- [ ] **7.5 Socket server and shim.** Unix domain socket in the app container; `fermata-mcp` relays stdio. App not running yields a clear error and no tools. Proof: integration test drives the shim end to end against a test store.
- [ ] **7.6 First-connection approval.** New client name prompts in the app; approved clients listed with revoke.
- [ ] **7.7 Outbox runner respects approval.** An action with `needsApproval` and no `approvedAt` never runs. Proof: runner test; this is the security property, so also test that an agent tool cannot set `approvedAt`.
- [ ] **7.8 Needs approval screen, real.** Queue, review pane, approve/edit/discard, the trail from `agent_activity`. Bulk actions expand to the full list first.
- [ ] **7.9 Agents settings, real.** Server switch, per-account access, clients, tool list, copyable command.

**Done when:** from a desktop assistant you can ask for a reply draft, see it arrive in Needs approval with its trail, approve it, and find it in Sent; and a prompt planted in a test email cannot cause any action without that click.

## Phase 8: Hardening

- [ ] **8.1 Two weeks of daily use** on all three accounts with no other client. Keep a fix list in `docs/plans/phase-8-fixes.md`.
- [ ] **8.2 Fix list to zero** for anything that lost data, sent wrongly, or blocked a day's work.
- [ ] **8.3 Performance pass.** Cold start to inbox, list scrolling at 100,000 messages, search latency. Record numbers; set targets from what feels right in use.
- [ ] **8.4 Generic IMAP path for others.** Manual server settings in Accounts; hand a build to five people.

**Done when:** the MVP test in the spec passes: two weeks, no other client.

---

## v1.x backlog

Not planned in detail. Each gets a short spec section and its own plan when picked up.

| # | Feature | Depends on | First thing to prove |
| --- | --- | --- | --- |
| 1 | Meeting brief | Phases 4, 5 | A store query joining an event's attendees to their recent threads returns useful results on real data |
| 2 | Renewals | Phase 1, 4 | Receipt mails can be recognised reliably enough without a model |
| 3 | Waiting on reply that chases | Phase 2 | "Asked a question, no reply" can be detected with few false positives |
| 4 | Wrong-hat guard | Phase 2, 3 | A rule from thread history and recipient domains catches real past mistakes |
| 5 | Commitments ledger | Phase 7 | An agent using the MCP read tools can extract promises well enough to trust |

Parked items are listed in the spec, section 2.

## v2: iPhone app

After the Mac MVP ships. Outline only; it gets its own spec and plan.

**Prepared during the MVP** (already constraints above): the shared packages build for iOS (`FermataCore` and `FermataSync` from task 0.1, `FermataScreens` from its move out of the app), and Fermata-only state is UUID-keyed from task 1.1.

**Decide first:** whether the phone needs instant new-mail notifications. Without them there is no server. With them there is one, and the privacy wording and Google approval path change. See spec section 2.

| Step | Builds | First thing to prove |
| --- | --- | --- |
| A | iOS app target on the shared packages; one account syncing a recent window of mail | The sync engine runs unchanged inside iOS background limits |
| B | Mail and Compose screens for touch | Daily triage on the phone is faster than the stock app |
| C | Calendar, invite card, Today view | The bridge features survive a small screen |
| D | CloudKit sync of Fermata-only state between Mac and phone | A snooze set on one device fires on the other; conflicts resolve by modified-at |
| E | Subscriptions and the approval queue on the phone | Approving an agent's draft from the phone sends it exactly once, whichever device runs the outbox |
| F | Notifications, per the decision above | |

Not on the phone: the MCP server.

## Self-review notes

- Spec coverage: sections 2 to 8 of the spec each map to a phase (accounts 1/3, mail 1/2, compose 2, calendar 4, invites and bridge 5, subscriptions 6, agents 7). Contacts toggle from the mock is hidden until contacts sync exists (parked).
- Open decisions in the spec (pre-ticking, server-side Gmail filters, licence) do not block phases 0 to 5.
- This plan is task-level. Step-level detail (failing test, run, implement, run, commit) belongs in each phase's own plan.
