# Phase 2: Mail actions and Compose — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A full day of iCloud mail handled in Fermata only: read, archive, delete, flag, snooze, reply and send, with the network on or off.

**Architecture:**
- **`FermataCore`** gains the `outbox` and `draft` tables and the remote-content allow list. The snapshot lays pending actions over the synced state, so the screen changes at once.
- **`FermataSync`** gains the write half of `MailBackend` (`apply`, `send`), an `OutboxRunner` per account, an SMTP session, and a MIME builder for outgoing mail.
- **The app** writes every action to the outbox and never waits on the network. Compose becomes real: rich text, drafts, reply and forward, attachments, recipient suggestions.

**Tech Stack:** as phase 1: Swift 6.4, GRDB 7, swift-nio-imap 0.5.0, swift-nio-transport-services 1.28.0, WKWebView, Swift Testing. SMTP is written on the same swift-nio and Network.framework stack, with no new library.

**Spec:** [`docs/SPEC.md`](../SPEC.md), sections 2 (Mail, Compose), 3, 5 and 6; [`PLAN.md`](../../PLAN.md), phase 2.

**Status:** approved by the owner on 2026-12-01, with the answers below (each recommendation accepted). Phase 1 passed its Done-when the same day.

## How this plan is staged

1. **Gate 1, passed 2026-12-01.** The owner reviewed this plan and answered its four questions (below); the tasks they touch (2.3, 2.4, 2.6, 2.8) are written to the answers.
2. **The opening tasks run first,** in order: 2.0a to 2.0e. They were moved up from the backlog at the owner's request. 2.0f is already done.
3. **Then the `PLAN.md` tasks:** 2.1, 2.2, 2.3, 2.4, 2.5a to 2.5c, 2.6, then 2.7 with 2.7a and 2.7b, then 2.8. 2.0d (the sanitiser) lands before 2.7 loosens anything.
4. **Live checks are the owner's.** They are listed in the tasks and in the Done-when check.

## Answers from the owner (2026-12-01)

The owner accepted all four recommendations.

1. **SMTP uses implicit TLS on port 465, not STARTTLS on 587.** Network.framework, which carries the IMAP connection, can't upgrade a connection that is already open. A probe on 2026-12-01 (no sign-in) found that iCloud takes implicit TLS on 465 with the same capabilities as 587: `AUTH PLAIN`, `SIZE 28319744`, `8BITMIME`, `SMTPUTF8`. Spec section 4 is updated. This avoids adding swift-nio-ssl (BoringSSL) or a second, URLSession-based transport for SMTP.
2. **Snooze is local only.** The message stays in the server's inbox, Fermata hides it until the time, and v2 syncs the snooze through CloudKit (spec section 2). Nothing is lost if the Mac is off at the snooze time, and there are no extra server writes. Cost: until v2, the phone's Mail app still shows snoozed mail in its inbox. Recorded in spec section 9.
3. **Opening a received attachment joins this phase as task 2.8.** It is in the MVP (spec section 2, "attachments"; section 5, "Downloaded on first open"), and a day of mail handled only in Fermata needs it. `PLAN.md` gains the task.
4. **The keyboard map starts from Apple Mail's shortcuts** (⌃⌘A archive, ⇧⌘L flag, ⇧⌘U read or unread, ⌘R reply), which a Mac user already knows. Gmail-style single keys would clash with type-to-select in the message list. Recorded in spec section 6.

## Calls made in this plan

Open to change at review.

1. **The snapshot lays pending actions over the synced state.** An archive waiting in the outbox hides the message from its inbox in `MailStore.snapshot()`. A sync pass that still sees it in the server's inbox therefore can't bring it back (RF2-1). When the runner finishes an action, it writes the confirmed result to the store in the same transaction that marks the action done. Synced rows are never edited to fake a result.
2. **Order.** Actions run in order per account. An action that awaits approval, isn't due yet, or has failed is skipped, not waited on, so an agent's queued draft can't hold up the person's archive.
3. **Delete moves to Trash.** Nothing is permanently deleted in phase 2. Archive needs the account's Archive mailbox and delete its Trash. Without one, the action fails with a reason.
4. **Moves without MOVE.** iCloud doesn't advertise MOVE (task 1.3). A move first searches the destination for the Message-ID, then copies only if it isn't there, then marks the source copy `\Deleted` and expunges just that UID (`UID EXPUNGE`, from UIDPLUS). A replay after a crash then can't leave two copies (RF2-2). Where MOVE is advertised, it is used.
5. **Read state.** A message is marked read when the reading pane shows it, as Apple Mail does. "Mark as Unread" is a toolbar and menu action.
6. **The copy in Sent.** After the SMTP server accepts a message, the backend waits up to 5 s for the server's own copy in Sent; if none appears, it appends one. Before any send, Sent is searched for the Message-ID, and a match ends the action without sending (RF-1). Costs, on a server that keeps no copy itself: a crash between acceptance and the append sends twice on replay. Whether iCloud keeps a copy is checked live in 2.3.
7. **Drafts.** A `draft` table (UUID key, modified-at) holds what the compose window edits. It is saved locally 2 s after typing stops and on close. It reaches the server's Drafts mailbox through the outbox on close and at most every 30 s while editing, replacing the previous copy by Message-ID.
8. **Outgoing HTML** comes from Fermata's own converter for the editor's attributes (bold, italic, underline, links, lists, quotes, the free-times block), with a plain-text twin. NSAttributedString's HTML export writes a full page of CSS for every message.
9. **Remote content.** A listed sender's mail loads `https:` images only. Scripts, frames, fonts and media stay blocked. "Always for this sender" is offered only on mail whose sender passed authentication, so a forged From can't use someone else's place on the list. Cost: `http:` images stay blocked even for listed senders.
10. **Inline images** (2.7a) are fetched when a message is opened and kept in memory while it is open; they are not stored. Offline, they show as placeholders. SVG is never inlined. Limits: 2 MiB per image, 10 MiB per message.
11. **A database that won't open** gets an alert and Quit (2.0b). No repair or reset is offered in phase 2.
12. **Sync errors on the account row** (2.0a). Three failed passes in a row show on the row. An untrusted certificate or a refused mailbox list shows at once. Either way Fermata keeps retrying with backoff, and the next clean pass clears the error.
13. **The date clock** (2.0c) moves `AppModel.now` when the calendar day changes and when the Mac wakes, not every minute: the list would otherwise redraw 100,000 rows each minute for a relative time.
14. **Snooze (answer 2).** A snoozed message leaves every inbox view and is listed under Snoozed. When it is due, it returns to its inbox sorted by its return time, so it sits at the top until it is opened. Its snooze row stays until then, with its time in the past.

## Global Constraints

- macOS 27.0; iOS 27.0 for `FermataCore` and `FermataSync`, which must build for both using only API on both. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency, in every package.
- `FermataCore` and `FermataSync` import no UI framework (no SwiftUI, AppKit, UIKit, WebKit).
- Fermata-only state uses UUID primary keys and a modified-at timestamp: in this phase `outbox`, `draft` and `remote_content_sender`.
- All provider traffic goes through `FermataSync`. The App target imports no networking API for mail or calendar.
- Secrets live only in the Keychain: never in SQLite, UserDefaults, logs, error messages or fixtures. SMTP signs in with the account's existing app-specific password item.
- Every outbox action is idempotent and safe to replay.
- Message bodies render with JavaScript disabled and remote content blocked unless the sender is on the allow list.
- Exact values: undo-send window 10 s. iCloud's SMTP size limit is `SIZE 28319744` bytes (read from EHLO, not hard-coded).
- No analytics, no telemetry, no Fermata server.
- Tests run headless. No test touches a live account. Live checks are manual and listed per task.
- UI copy in British English.
- Commits: commitizen style, grouped by functionality, no attribution lines. Run `scripts/check.sh` before every commit that touches code.

**Commands used below:**
- **Package tests:** `TZ=America/Los_Angeles swift test --package-path Packages/<Package> --filter <Suite>`
- **App tests:** `scripts/generate-project.sh && xcodebuild test -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:FermataTests/<Suite>`
- After adding a file to a package, delete `build/DerivedData` before the app test run (backlog: Xcode misses new package files).

## Review Focus

Failure modes this phase implies but no `PLAN.md` proof covers. Each is pinned to a test in its task.

1. **RF2-1 A sync pass while an action is pending.** The server still shows the old state. The screen keeps the new one: an archived message doesn't flicker back into the inbox, and a flag doesn't flip back. Pinned in 2.2.
2. **RF2-2 A replay after a crash half-way through a move.** The copy was made but the source wasn't expunged. Replaying leaves exactly one copy in the destination. Pinned in 2.3.
3. **RF2-3 Quitting inside the undo window.** The message is sent on the next launch, once; an undo at 9.9 s means it is never sent. Pinned in 2.4.
4. **RF2-4 An action on a message that changed elsewhere.** Archived or deleted on the phone first, so the source UID is gone. The action ends as done, not failed and not retried for ever. Pinned in 2.3.
5. **RF2-5 Non-ASCII in outgoing mail.** "Tadej Golobič" in From, "Poročilo za šolo ✅" as the subject, "Poročilo.pdf" attached, and Slovenian text in the body. All are encoded by the standards (RFC 2047 and 2231, quoted-printable or base64), lines stay within 998 octets, and our own parser reads them back unchanged. Pinned in 2.3.

`PLAN.md`'s RF-1 (double send) is pinned in 2.3.

## File Structure

```
Packages/FermataCore/
  Sources/FermataCore/Models/   OutboxAction (+ kinds, notBefore, attempts, isAwaitingApproval); Draft.swift (new);
                                Attachment (+ partRef);
                                RemoteContentSender.swift (new)
  Sources/FermataCore/Store/    Migrations (v2-outbox, v2-draft, v2-remote-content, v2-attachment-part); OutboxStore.swift,
                                DraftStore.swift (new, MailStore extensions); OutboxOverlay.swift (new);
                                MailStore (snapshot applies the overlay; copies(of:); snooze calls)
  Tests/FermataCoreTests/       OutboxStoreTests, OutboxOverlayTests, DraftStoreTests, SnoozeStoreTests (new);
                                SearchIndexTests (RF1-4 made literal)
Packages/FermataSync/
  Sources/FermataSync/Backends/ Backend.swift (+ MailAction, OutgoingMessage, InlinePart, apply, send)
    Standards/IMAP/             IMAPSession (+ search, store, copy, expunge, append); IMAPBackend (write path,
                                send, inline parts, attachment parts); IMAPConnector (TLS trust errors)
    Standards/SMTP/             SMTPSession.swift, SMTPConnector.swift (new)
  Sources/FermataSync/Engine/   OutboxRunner.swift (new); SyncEngine, AccountWorker (errors on the row)
  Sources/FermataSync/MIME/     MIMEBuilder.swift (new); HTMLSanitizer (raw-text elements)
  Tests/FermataSyncTests/       OutboxRunnerTests, SMTPSessionTests, MIMEBuilderTests, IMAPWriteTests,
                                AttachmentDownloadTests (new);
                                SMTP/SMTPReplayServer.swift (new); FakeMailBackend (+ apply, send)
App/Fermata/
  AppModel.swift                now moves with the day; actions
  Mail/                         MailActions.swift, OutboxNotice.swift, RemoteContentBar.swift, AttachmentOpener.swift (new);
                                BodyPolicy (allow list, inline images, placeholders); ReadingPane (toolbar wired)
  Compose/                      ComposeModel (real); ComposeEditor (rich text); HTMLWriter.swift,
                                RecipientSuggestions.swift, ReplyBuilder.swift (new)
  Shell/                        KeyboardMap.swift, DayClock.swift (new)
  Settings/                     AccountsSettings (error reason); ShortcutsSettings.swift (new)
  Store/                        SyncController (outbox, drafts, inline parts); StoreLauncher.swift (new)
App/FermataTests/               one suite per new model, named below
```

---

## Task 2.0a: Sync errors on the account row

From the backlog: "Unknown and TLS-trust errors never reach the account row." Today they count as transient and back off for ever, so the row keeps showing "Syncing…" or an old "Synced" time. A permanent error from listing mailboxes does the same. A refused mailbox also shows the raw error text (`"\(mailbox.name): \(underlying)"`).

**Files:**
- Modify:
  - `Engine/AccountWorker.swift`: count consecutive failed passes, and set `.failing(reason:)` per call 12;
  - `Backends/Standards/IMAP/IMAPConnector.swift`: `IMAPErrors` maps a TLS trust failure (`NWError.tls`) to `.permanent`;
  - `App/Fermata/Settings/AccountsSettingsModel.swift` and `AccountsSettings.swift`: the reason under "Sync failed".
- Test: `SyncEngineTests`, `IMAPBackendTests` (a TLS failure step in `ReplayStep`), `SettingsModelTests`.

**Interfaces:**

```swift
// FermataSync, AccountWorker
static let failedPassesBeforeShowing = 3
// FermataSync, public: the copy the row shows; never carries a secret or a raw error description
public enum SyncFailure { public static func reason(for error: any Error, mailbox: String?) -> String }
// App
static func detail(for account: Account) -> String?   // the reason, when the status is .failing
```

**Copy** (the row still reads "Sync failed"; the reason is its second line):
- "Couldn't connect to the server. Fermata keeps trying."
- "The server's certificate isn't trusted."
- "The server refused to list mailboxes."
- "“<mailbox>”: the server refused a request."

- [x] **Step 1: Write the failing tests.**
  - `repeatedConnectionFailuresShowOnTheAccount`: `listMailboxes` throws `.transient` three times. After the second failed pass the status is still `.ok`; after the third it is `.failing(reason: "Couldn't connect to the server. Fermata keeps trying.")`. A fourth, clean pass sets `.ok`.
  - `refusedMailboxListShowsAtOnce`: `listMailboxes` throws `.permanent`, so the first pass sets "The server refused to list mailboxes.", and the worker still schedules another pass.
  - `refusedMailboxShowsItsName`: a mailbox named "Archive" throws `.permanent`, so the reason is "“Archive”: the server refused a request."
  - `untrustedCertificateIsPermanent` (IMAP): the transport fails with `NWError.tls(errSSLXCertChainInvalid)`, so `listMailboxes` throws `.permanent`, and `SyncFailure.reason` gives "The server's certificate isn't trusted."
  - `failingAccountShowsItsReason` (app): `detail(for:)` returns the reason; it returns `nil` for `.ok` and `.needsSignIn`.
- [x] **Step 2: Run them.** Package test command (`SyncEngineTests`, `IMAPBackendTests`), then the app command (`SettingsModelTests`). Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** A clean pass resets the count; `needsSignIn` keeps its own path.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit, and delete the backlog entry in it.** `git commit -m "fix(sync): show failing syncs and their reason on the account row"`

## Task 2.0b: A database that won't open gets an alert, not a crash

From the backlog: any open error other than a newer schema (disk full, a corrupt file) hits `fatalError` in `FermataApp`, and the app crash-loops.

**Files:**
- Create `App/Fermata/Store/StoreLauncher.swift`: opening the store, moved out of `FermataApp`, plus the alert's text.
- Modify `FermataApp.swift`: on failure, show the alert, then quit.
- Test: `App/FermataTests/StoreLauncherTests.swift`.

**Interfaces:**

```swift
enum StoreLauncher {
    struct Alert: Equatable { let message: String; let information: String }
    static func open(at url: URL, keychain: Keychain) throws -> SyncController
    static func alert(for error: any Error) -> Alert   // newer schema keeps its phase 1 text
}
```

**Copy:**
- "Fermata couldn't open your mail database."
- "The file may be damaged, or the disk may be full. Your mail is still on the server. Fermata will quit now."
- One button, "Quit".

- [x] **Step 1: Write the failing tests.**
  - `corruptFileThrowsInsteadOfCrashing`: 4 KiB of random bytes in a temporary `fermata.sqlite`. `open(at:)` throws, and the file is byte-for-byte unchanged afterwards.
  - `alertNamesTheProblemNotTheError`: `alert(for:)` on that error gives the copy above, and neither string contains the error's own description.
  - `newerSchemaKeepsItsAlert`: `AppDatabase.OpenError.newerSchema` gives "This copy of Fermata is older than your mail database."
- [x] **Step 2: Run them.** App test command, `StoreLauncherTests`. Expected: compile error, then FAIL.
- [x] **Step 3: Implement.** `FermataApp.openStore` calls `StoreLauncher`, and the `fatalError` goes.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit, and delete the backlog entry in it.** `git commit -m "fix(app): explain a mail database that won't open instead of crashing"`

## Task 2.0c: Dates roll over at midnight

From the backlog: in store mode `AppModel.now` is the launch time, so after midnight Today and the date labels show the day before until a relaunch.

**Files:**
- Create `App/Fermata/Shell/DayClock.swift`.
- Modify `AppModel.swift`: `now` becomes a `var`; in store mode a `DayClock` moves it (call 13). Fixture mode keeps its fixed instant.
- Test: `App/FermataTests/DayClockTests.swift`.

**Interfaces:**

```swift
@MainActor final class DayClock {
    /// Calls `tick` with `currentDate()` on `.NSCalendarDayChanged` and `NSWorkspace.didWakeNotification`.
    init(center: NotificationCenter, workspaceCenter: NotificationCenter,
         currentDate: @escaping () -> Date, tick: @escaping (Date) -> Void)
}
```

- [x] **Step 1: Write the failing tests.**
  - `dayChangeMovesNow`: post `.NSCalendarDayChanged` on a private centre, so `tick` gets the injected date.
  - `wakeMovesNow`: the same, for `NSWorkspace.didWakeNotification` on the workspace centre.
  - `todayFollowsTheClock`: a store-mode `AppModel` at 1 Dec 2026, 23:59 (America/Los_Angeles), and a message from 1 Dec, 09:00. The list's section is "Today". After a tick to 2 Dec, 00:01, it is "Yesterday", and the Today rail's date label reads "Wed 2 Dec".
- [x] **Step 2: Run them.** App test command, `DayClockTests`. Expected: compile error, then FAIL.
- [x] **Step 3: Implement.** Anything cached by `now` (the list cache's day sections) is rebuilt on a tick.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit, and delete the backlog entry in it.** `git commit -m "fix(app): move Today and the date labels on at midnight"`

## Task 2.0d: The sanitiser models raw-text elements

From the backlog: `<style><a title="</style><img onerror=…>">` comes out as a real `<img onerror>`. A browser ends `<style>` at the first `</style>`, whatever comes before it, so the `img` that follows is a live element. The sanitiser saw an attribute value instead and kept the handler. It's harmless only while scripts are off and loads blocked, so it must be fixed before 2.7 loosens either.

**Files:** modify `MIME/HTMLSanitizer.swift`. Test: `HTMLSanitizerTests`, `HostileHTMLTests`.

The rule, from the HTML parsing standard: the content of `script`, `style`, `xmp`, `iframe`, `noembed`, `noframes`, `noscript` and `plaintext` (raw text), and of `textarea` and `title` (escapable raw text), runs to the first matching end tag, case-insensitive, with no markup inside. `plaintext` runs to the end of the document.

- [x] **Step 1: Write the failing tests.**
  - `rawTextEndsAtItsEndTag` (one case per element above): `<E><a title="</E><img src=x onerror=alert(1)>">` → the output contains no `onerror` and no `alert(`.
  - `keptStyleTextHasNoMarkup`: the text inside any `style` element left in the output contains no `<`.
  - `endTagMatchIsCaseInsensitive`: `<STYLE>x</sTyLe><img onerror=y>` → no `onerror`.
  - `plaintextRunsToTheEnd`: `<plaintext><img onerror=x>` → no `<img` element in the output.
- [x] **Step 2: Run them.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataSync --filter "HTMLSanitizerTests|HostileHTMLTests"` Expected: FAIL on the raw-text cases.
- [x] **Step 3: Implement** in the sanitiser's tokenizer. The existing hostile-HTML time limits still hold.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit, and delete the backlog entry in it.** `git commit -m "fix(sync): end raw-text elements where a browser does when sanitising"`

## Task 2.0e: The two Review Focus tests assert what their names say

From the backlog: RF1-4's test (`queryOperatorsAreTakenLiterally`) only checks that search doesn't throw. The RF1-3 tests (`messageMovedElsewhereKeepsItsRow`, `copyInTwoMailboxesIsOneMessage`) don't check that the snooze is kept.

**Files:** `Packages/FermataCore/Tests/FermataCoreTests/SearchIndexTests.swift`, `Packages/FermataSync/Tests/FermataSyncTests/SyncEngineTests.swift`. No production code is expected to change.

- [x] **Step 1: Strengthen the tests.**
  - `queryOperatorsAreTakenLiterally` saves one message per case, with these subjects: "Meeting AND lunch", "Tea OR x coffee", "Do NOT x-ray it", "Plan a-b", "Draft (x version", "subject:x review", "Say \"unclosed quote". Each search text (`AND`, `OR x`, `NOT x`, `a-b`, `(x`, `subject:x`, `"unclosed`) finds the message whose subject contains it. `"` and `*` alone find nothing and don't throw (words with no letter or digit are dropped, a phase 1 ruling).
  - Both RF1-3 tests save a `Snooze` for the message's Message-ID before the pass. After it, `snapshot().snoozes` still holds that snooze, and its `messageIDHeader` equals the surviving row's.
- [x] **Step 2: Run them.** Package test commands (`SearchIndexTests`; `SyncEngineTests`). Expected: PASS. These describe existing behaviour, so prove each can fail by mutation:
  - quote nothing in the query builder, so `NOT x` excludes x;
  - delete the account's snoozes in `removeOrphanedMessages`.

  Each mutation must make its test fail. Restore the code afterwards.
- [x] **Step 3: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 4: Commit, and delete the backlog entry in it.** `git commit -m "test(store): make the search and moved-message tests check what they claim"`

## Task 2.0f: Folders under each account

**Done in phase 1** (commit `857da63`, after the owner's decision of 2026-12-01). Spec section 6's Mail row records the rule, and `SidebarFoldersTests` pins it. Nothing is left to build. The owner's phase 1 live run was the first look on screen.

---

## Task 2.1: Outbox

`PLAN.md` proof: enqueue, persist, reload order tests. This task also takes the backlog item "The awaiting approval test is written twice".

**Files:**
- Create:
  - `FermataCore/Store/OutboxStore.swift`: the `MailStore` extension below;
  - tests `OutboxStoreTests`.
- Modify:
  - `Models/OutboxAction.swift`: new kinds, `notBefore`, `attempts`, `isAwaitingApproval`;
  - `Store/Migrations.swift`: migration `v2-outbox`;
  - the schema test's list of Fermata-only tables gains `outbox`;
  - `App/Fermata/Shell/SidebarCounts.swift` and `Approvals/ApprovalsModel.swift`: both use `isAwaitingApproval`.

**Interfaces:**

```swift
extension OutboxAction.Kind {
    // added; the phase 0 kinds stay as they are
    case markRead(messageIDs: [UUID], isRead: Bool)
    case move(messageIDs: [UUID], toMailboxID: UUID)
    case saveDraft(draftID: UUID)
}
extension OutboxAction {
    public var notBefore: Date?          // undo send (2.4)
    public var attempts: Int
    public var isAwaitingApproval: Bool  // needsApproval && approvedAt == nil
}
extension MailStore {
    public func enqueue(_ action: OutboxAction) throws
    public func outbox(account: Account.ID) throws -> [OutboxAction]          // queue order
    public func nextRunnable(account: Account.ID, now: Date) throws -> OutboxAction?
    public func markRunning(_ id: OutboxAction.ID) throws
    public func markDone(_ id: OutboxAction.ID) throws   // also writes the action's result to the synced rows (call 1)
    public func markFailed(_ id: OutboxAction.ID, reason: String) throws
    public func recordAttempt(_ id: OutboxAction.ID) throws
    public func cancel(_ id: OutboxAction.ID) throws -> Bool                  // only while queued
    public func requeueInterrupted(account: Account.ID) throws                // .running -> .queued at start
}
```

`outbox` columns: `id` (UUID), `account_id`, `position` (integer, the order), `kind` and `origin` and `state` (JSON), `needs_approval`, `approved_at`, `not_before`, `attempts`, `created_at`, `modified_at`. `markDone` works out the result from the action's kind (an archive drops the inbox copy, a flag sets the flag column) and writes it in the same transaction (call 1).

- [x] **Step 1: Write the failing tests** (`OutboxStoreTests`, on a database file so a reload is real):
  - `enqueuedActionsReloadInOrder`: an archive, a flag and a send, each with an agent origin or `needsApproval` set. A new `MailStore` on the same file returns the same three, equal field for field, in the same order.
  - `nextRunnableSkipsWhatCannotRunYet`, in queue order:
    - A awaits approval;
    - B has `notBefore` in the future;
    - C has failed;
    - D is queued.

    `nextRunnable` returns D. Once A is approved it returns A, and once B is due, B.
  - `cancelWorksOnlyWhileQueued`: `cancel` returns `true` for a queued action and removes it; it returns `false` for a running or done one and changes nothing.
  - `interruptedActionsAreQueuedAgain`: a `.running` action becomes `.queued` after `requeueInterrupted`.
  - `outboxIsFermataOnlyState`: the schema test lists `outbox` (UUID key, `modified_at`).
  - `awaitingApprovalIsOneRule` (app): `SidebarCounts` and `ApprovalsModel` agree with `isAwaitingApproval` on the fixture outbox.
- [x] **Step 2: Run them.** Package test command (`OutboxStoreTests`, `StoreMigrationTests`), then the app command (`SidebarCountsTests`, `ApprovalsModelTests`). Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** `kind` gets a new label or key only where the coding test (task 1.0a) still passes.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit, and delete the backlog entry in it.** `git commit -m "feat(store): add the outbox table with ordered, approvable actions"`

## Task 2.2: Outbox runner and actions on screen

`PLAN.md` proof: replaying a `.done` action is a no-op; an action interrupted mid-run completes exactly once. This task also wires the reading pane's toolbar and the Message menu to the outbox, and lays pending actions over the snapshot (call 1).

**Files:**
- Create:
  - `FermataCore/Store/OutboxOverlay.swift`: pending actions applied to `messages` in `snapshot()`;
  - `FermataSync/Engine/OutboxRunner.swift`: one per account, started and stopped with its `AccountWorker`;
  - `App/Fermata/Mail/MailActions.swift`: archive, delete, flag, read or unread, and snooze, for the selection;
  - `App/Fermata/Mail/OutboxNotice.swift`: the failure notice;
  - tests `OutboxOverlayTests`, `OutboxRunnerTests`, `MailActionsTests`.
- Modify:
  - `Backend.swift`: `MailBackend` gains `apply` and `send` (signatures in 2.3), and `FakeMailBackend` records each call;
  - `SyncEngine`: `outboxChanged(account:)` wakes the runner;
  - `SyncController`: `perform(_ kind:)`;
  - `ReadingPane.swift`: toolbar actions;
  - the Message menu.

**Interfaces:**

```swift
actor OutboxRunner {
    init(accountID: Account.ID, store: MailStore, backend: any MailBackend, clock: any Clock<Duration>,
         backoff: Backoff, onDone: @Sendable (OutboxAction) -> Void)   // onDone asks the worker for a pass
    func start()      // requeueInterrupted, then run until stopped
    func stop() async
    func wake()
}
extension MailStore {
    public func copies(of message: Message.ID) throws -> [(mailbox: Mailbox, remoteUID: String)]
}
// App
@MainActor struct MailActions {
    func archive(_ ids: [Message.ID]); func delete(_ ids: [Message.ID])
    func setFlagged(_ flagged: Bool, _ ids: [Message.ID]); func setRead(_ read: Bool, _ ids: [Message.ID])
}
```

**Runner rules:**
- For each runnable action, mark it running, resolve message UUIDs to their remote copies (`MailStore.copies(of:)`), and call the backend.
- `.transient`: count the attempt, back off, and keep the action queued.
- `.rateLimited`: wait `retryAfter`.
- `.needsSignIn`: stop the runner and keep the actions queued; the account shows "Needs sign-in" as in phase 1.
- `.permanent`: mark the action failed with a reason (copy below), and the overlay drops it, so the screen shows the synced state again.

**Copy:**
- The notice at the foot of the message list: "Couldn't archive “<subject>”: <reason>", with the verb set per action (archive, delete, flag, mark, move). One button: "Dismiss".
- Reasons:
  - "This account has no Archive mailbox."
  - "This account has no Trash mailbox."
  - "The server refused the change."

- [x] **Step 1: Write the failing tests.**

  `OutboxOverlayTests` (FermataCore):
  - `pendingArchiveHidesTheMessageFromItsInbox`
  - `pendingFlagAndReadShowAtOnce`
  - `failedActionNoLongerShows`
  - `confirmedResultOutlivesTheAction`: after `markDone` with its confirming write, the snapshot is the same as just before.

  `OutboxRunnerTests` (FermataSync, `FakeMailBackend`, `ManualClock`):
  - `replayingADoneActionIsANoOp`
  - `actionInterruptedMidRunCompletesOnce`: the fake holds `apply`, and the runner is stopped while it waits. A new runner on the same store runs the action again, and the fake counts the effect once (its `apply` is idempotent, as the real one is).
  - **RF2-1** `syncPassDuringAPendingArchiveKeepsItArchived`: the archive is held at the backend. A pass serves the message in INBOX again, and the snapshot still hides it. Once released, the pass that serves it in Archive leaves it in Archive.
  - `actionsQueuedOfflineApplyInOrderAfterReconnect`: the backend throws `.transient` while "offline". An archive, a flag and a mark-read are queued, the runner is restarted, and the backend comes back. The fake records the three in queue order.
  - `permanentFailureIsRecordedOnce`: `.failed(reason:)`, no retry.
  - `needsSignInStopsTheRunner`: the actions stay queued.

  `MailActionsTests` (app):
  - `archiveEnqueuesOneActionAndUpdatesTheList`
  - `toolbarActionsActOnTheSelection`
  - `failureShowsTheNotice`
- [x] **Step 2: Run them.** Package test commands, then the app command for `MailActionsTests`. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** The overlay runs inside `snapshot()`'s read transaction.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0, and the boundary check still finds no networking API in `App/Fermata`.
- [x] **Step 5: Commit in two parts.** `git commit -m "feat(sync): replay the outbox per account with retries"` for `FermataCore` and `FermataSync`, then `git commit -m "feat(mail): archive, delete, flag and mark mail through the outbox"`.

## Task 2.3: IMAP write path and SMTP send

`PLAN.md` proof: transcript tests, including **RF-1** (a crash after the server accepted the message: on restart the runner finds the Message-ID in Sent and doesn't send again). This task also pins **RF2-2**, **RF2-4** and **RF2-5**.

**Files:**
- Create:
  - `MIME/MIMEBuilder.swift`;
  - `Backends/Standards/SMTP/SMTPSession.swift` and `SMTPConnector.swift`;
  - tests `MIMEBuilderTests`, `SMTPSessionTests`, `IMAPWriteTests`, and `SMTP/SMTPReplayServer.swift` (the IMAP replay server's twin).
- Modify:
  - `IMAPSession`: `uidSearch(header:value:)`, `uidStore(_:add:flags:)`, `uidCopy(_:to:)`, `uidMove(_:to:)`, `uidExpunge(_:)`, `append(_:to:flags:)`;
  - `IMAPBackend`: `apply` and `send`.

**Interfaces:**

```swift
public enum MailAction: Sendable, Hashable {
    case setSeen(Bool, [RemoteMessage.ID])
    case setFlagged(Bool, [RemoteMessage.ID])
    case move([RemoteMessage.ID], to: RemoteMailbox.ID)
    case saveDraft(Data, messageIDHeader: String)        // APPEND to Drafts, then remove older copies
    case deleteDraft(messageIDHeader: String)
}
public struct OutgoingMessage: Sendable {
    public var messageIDHeader: String
    public var from: EmailAddress
    public var recipients: [EmailAddress]                // to + cc + bcc, for RCPT TO
    public var bytes: Data                               // from MIMEBuilder; Bcc never written
}
public protocol MailBackend: Sendable {                  // PLAN.md's full interface
    // ... read half as in phase 1
    func apply(_ action: MailAction) async throws
    func send(_ message: OutgoingMessage) async throws -> RemoteMessage.ID   // the copy in Sent
}
public enum MIMEBuilder {
    public static func build(_ draft: Draft, from: EmailAddress, date: Date) -> Data
    public static func newMessageID(domain: String) -> String               // "<UUID@domain>"
}
```

**SMTP** (call 6 and answer 1): implicit TLS on 465, TLS 1.2 minimum, the system trust store.
- The exchange: EHLO, then AUTH PLAIN with the full address and the account's app-specific password, then MAIL FROM (with `SIZE=`), one RCPT TO per recipient, then DATA (dot-stuffed, CRLF), then QUIT.
- iCloud's SMTP host is `smtp.mail.me.com`.

Replies map to `BackendError` as follows:

| Reply | Error |
| --- | --- |
| 535 | `.needsSignIn` |
| 421, 450, 451, 452 | `.transient` |
| 552, or over the EHLO `SIZE` | `.permanent`, "This message is larger than iCloud accepts (27 MB)." |
| Other 5xx | `.permanent` |

- [x] **Step 1: Write the failing tests.**

  `MIMEBuilderTests` (**RF2-5**):
  - `nonASCIIHeadersAreEncoded`: From "Tadej Golobič", subject "Poročilo za šolo ✅" → RFC 2047 encoded-words, no header line over 78 characters.
  - `attachmentFilenameUsesRFC2231`: "Poročilo.pdf".
  - `bodyRoundTripsThroughOurParser`: `MIMEParser.parse` of the built message gives back the same plain text, the same HTML (after sanitising), and the attachment names.
  - `replyCarriesThreadHeaders`: `In-Reply-To` and `References`.
  - `bccIsNeverWritten`
  - `linesAreCRLFAndWithinLimits`: a 2,000-character paragraph is encoded, and no line exceeds 998 octets.

  `SMTPSessionTests` (replayed transcripts):
  - `sendsOneMessage`: the AUTH PLAIN line is the base64 of `\0address\0password`, and there is one RCPT TO per recipient.
  - `dotStuffing`: a body line "." goes out as "..".
  - `refusedSignInIsNeedsSignIn`
  - `tooLargeIsPermanent`
  - `busyServerIsTransient`

  `IMAPWriteTests`:
  - `flagsAreSetSilently`: `UID STORE … +FLAGS.SILENT (\Seen)`.
  - `moveWithoutMOVECopiesThenExpunges`: `UID COPY`, then `UID STORE \Deleted`, then `UID EXPUNGE` of that UID only.
  - **RF2-2** `moveSkipsTheCopyWhenTheDestinationHasIt`: the destination search finds the Message-ID, so no `UID COPY` is sent.
  - **RF2-4** `moveOfAGoneMessageIsDone`: the source UID no longer exists, and `apply` returns without error.
  - `moveUsesMOVEWhenAdvertised`
  - `draftReplacesOlderCopies`: APPEND, then the older UIDs with the same Message-ID are expunged.
  - **RF-1** `sentCopyFoundMeansNotSentAgain`: Sent already holds the Message-ID, so `send` returns its ID and no SMTP connection is opened.
  - `sendAppendsWhenTheServerKeepsNoCopy`: there is no copy after the 5 s wait (`ManualClock`), so the backend APPENDs one to Sent.
- [x] **Step 2: Run them.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataSync --filter "MIMEBuilderTests|SMTPSessionTests|IMAPWriteTests"` Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
  - SMTP is reached through a `SMTPConnector` with the same `.network` and `.channel(open:ready:)` cases as `IMAPConnector`.
  - Header searches quote the Message-ID as an IMAP string.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0, including the iOS build of `FermataSync`.
- [x] **Step 5: Commit in three parts.**
  1. `git commit -m "feat(sync): build outgoing MIME messages"`
  2. `git commit -m "feat(sync): send mail over SMTP"`
  3. `git commit -m "feat(sync): apply flags, moves and drafts over IMAP"`
- [ ] **Step 6: Live check (owner).** Send a message to yourself from Fermata. It arrives once, Sent holds exactly one copy, and the phone shows it once. Archive and flag a message, and the phone shows both changes. Record whether iCloud kept its own Sent copy (call 6).

## Task 2.4: Snooze and undo send

`PLAN.md` proof: time-travel tests with an injected clock; the undo window is 10 s. Snooze is local only (answer 2, call 14).

**Files:**
- Create tests `SnoozeStoreTests` (FermataCore) and `UndoSendTests` (FermataSync).
- Modify:
  - `MailStore`: `snooze(_:until:)`, `unsnooze(_:)`, `clearReturnedSnooze(of:)`;
  - `MessageListModel`: hide what is snoozed, and sort a returned message by its return time;
  - `ReadingPaneModel`: opening a returned message clears its snooze;
  - the Snooze toolbar menu;
  - `OutboxRunner`: respects `notBefore`;
  - an "Undo" banner in the main window.

**Interfaces:**

```swift
public static let undoSendWindow: Duration = .seconds(10)     // FermataCore, Policy.swift
extension MailStore {
    public func snooze(_ messages: [Message.ID], until: Date) throws
    public func unsnooze(_ messages: [Message.ID]) throws
    public func clearReturnedSnooze(of message: Message.ID, now: Date) throws
}
```

**Copy:**
- The Snooze menu: "Later Today" (+3 h), "Tomorrow" (08:00), "This Weekend" (Saturday 08:00), "Next Week" (Monday 08:00), "Choose…".
- The banner: "Sending…" with "Undo" (⌘Z), for 10 s.

- [x] **Step 1: Write the failing tests.**

  Snooze:
  - `snoozedMessageLeavesTheInboxUntilDue`: it shows under Snoozed and not in All Inboxes.
  - `dueSnoozeReturnsToTheTop`: a message dated a week ago, snoozed until 09:00, is first in its inbox at 09:01.
  - `openingAReturnedMessageClearsItsSnooze`
  - `snoozeSurvivesAFullResync`: RF-2, keyed by Message-ID.

  Undo send (`ManualClock`):
  - `sendWaitsTenSeconds`: at 9.9 s the backend has seen no `send`; at 10 s it has seen one.
  - `undoInsideTheWindowNeverSends`: `cancel` at 9.9 s returns `true`, and the draft is back in Drafts.
  - `undoAfterTheWindowIsRefused`: `cancel` returns `false` once the action has started.
  - **RF2-3** `quitInsideTheWindowSendsOnNextLaunchOnce`: the runner stops at 5 s, a new runner starts at 60 s, and the backend counts one `send`.
- [x] **Step 2: Run them.** Package test commands (`SnoozeStoreTests`, `UndoSendTests`), then the app command (`MessageListModelTests`, `ReadingPaneModelTests`). Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** The list re-sorts when the earliest snooze falls due (one timer, rescheduled as snoozes change).
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit in two parts.** `git commit -m "feat(mail): snooze messages until a chosen time"`, then `git commit -m "feat(mail): hold each send for ten seconds so it can be undone"`.

## Task 2.5: Compose, real

`PLAN.md`: a rich text editor (AppKit), drafts saved to the store and synced, attachments, recipient autocomplete from past mail, and an account picker. Split in three so each part can be reviewed alone.

### Task 2.5a: The editor and outgoing HTML

Phase 0 left a note: the editor runs on TextKit 1, because a TextKit 2 attachment view provider never loaded in this `NSTextView`. Revisit that before rich text.

**Files:**
- Create `Compose/HTMLWriter.swift` (call 8) and test `HTMLWriterTests`.
- Modify `ComposeEditor.swift`: bold, italic, underline, links, bulleted and numbered lists, through the Format menu and ⌘B, ⌘I, ⌘U, ⌘K.

**Interfaces:**

```swift
enum HTMLWriter {
    /// Clean HTML and its plain-text twin for the editor's attribute set; anything else is dropped.
    static func write(_ text: NSAttributedString) -> (html: String, plainText: String)
}
```

- [x] **Step 1: Decide TextKit 1 or 2.** Build a throwaway TextKit 2 editor with the free-times attachment. Check `NSTextView.textLayoutManager` after the attachment is inserted, to see whether something silently drops the view to TextKit 1. Record the outcome and the choice as a ruling. Expected: one of the two works with the attachment shown.
- [x] **Step 2: Write the failing tests** (`HTMLWriterTests`):
  - `boldItalicUnderlineAndLinks`
  - `listsBecomeListElements`
  - `pastedFontsAndColoursAreDropped`
  - `plainTextTwinKeepsParagraphsAndLinks`: "text (https://…)".
  - `freeTimesBlockBecomesAList`
  - `outputSurvivesOurSanitiser`: the sanitiser changes nothing in what the writer produces.
- [x] **Step 3: Run them.** App test command, `HTMLWriterTests`. Expected: compile error, then FAIL.
- [x] **Step 4: Implement.**
- [x] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 6: Commit.** `git commit -m "feat(compose): edit rich text and write it as clean HTML"`

### Task 2.5b: Drafts, reply, reply all, forward, and send

**Files:**
- Create:
  - `FermataCore/Models/Draft.swift`, `Store/DraftStore.swift`, migration `v2-draft`;
  - `App/Fermata/Compose/ReplyBuilder.swift`;
  - tests `DraftStoreTests` and `ReplyBuilderTests`.
- Modify:
  - `ComposeModel`: real fields, an autosave debounce of 2 s, and `.saveDraft` on close and at most every 30 s (call 7);
  - `ComposeWindow`: the From picker lists the accounts;
  - the reading pane's Reply, Reply All and Forward;
  - Send enqueues `.send` with `notBefore` (2.4).

**Interfaces:**

```swift
public struct Draft: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var accountID: Account.ID
    public var messageIDHeader: String                    // stable across saves (draft replacement, RF-1)
    public var to: [EmailAddress]; public var cc: [EmailAddress]; public var bcc: [EmailAddress]
    public var subject: String
    public var html: String; public var plainText: String
    public var attachments: [DraftAttachment]             // 2.5c
    public var inReplyTo: String?; public var references: [String]
    public var modifiedAt: Date
}
enum ReplyBuilder {
    static func reply(to message: Message, body: MessageBody?, all: Bool, ownAddresses: Set<String>, now: Date) -> Draft
    static func forward(_ message: Message, body: MessageBody?, attachments: [Attachment], now: Date) -> Draft
}
```

**Rules and copy:**
- The subject gets "Re: " or "Fwd: " once; an existing "Re:" or "RE:" isn't doubled.
- Reply all leaves out your own addresses and anyone already in To.
- From defaults to the account the message arrived in.
- The quote header: "On Thu 3 Dec 2026, at 09:42, Ana Novak wrote:".
- A failed send leaves the draft in Drafts, marked "Not sent: <reason>", with "Try Again".

- [x] **Step 1: Write the failing tests.**
  - `DraftStoreTests`:
    - `draftRoundTrips`
    - `draftIsFermataOnlyState`: the schema list gains `draft`.
  - `ReplyBuilderTests`:
    - `replyAddressesTheSender`
    - `replyAllLeavesOutYourOwnAddresses`
    - `subjectPrefixIsNotDoubled`
    - `replyCarriesInReplyToAndReferences`
    - `forwardKeepsAttachments`
    - `quoteHeaderUsesTheMessageDate`
  - `ComposeModelTests`:
    - `typingSavesTheDraftAfterTwoSeconds`
    - `closingQueuesOneSaveDraft`
    - `sendQueuesASendTenSecondsOut`
    - `failedSendShowsNotSent`
- [x] **Step 2: Run them.** Package test command, then the app command. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit in two parts.** `git commit -m "feat(store): keep drafts as their own records"`, then `git commit -m "feat(compose): reply, reply all, forward and send from drafts"`.

### Task 2.5c: Attachments and recipient suggestions

**Files:**
- Create:
  - `App/Fermata/Compose/RecipientSuggestions.swift`;
  - tests `RecipientSuggestionsTests` and `ComposeAttachmentTests`.
- Modify:
  - `ComposeModel` and `ComposeFields`: add files with a button or by dragging;
  - `FermataCore`: a store query for the addresses you have written to and heard from.

The files are copied into `Application Support/Fermata/Drafts/<draft ID>/` and removed once the message is sent or the draft deleted.

**Interfaces:**

```swift
struct RecipientSuggestions {
    /// Up to 6 matches on a name word or the address, people you wrote to first, then by recency.
    func suggestions(for text: String, account: Account.ID) -> [EmailAddress]
}
```

**Copy:** "This message is larger than iCloud accepts (27 MB)." shows under the attachments when the total reaches the server's `SIZE`.

- [x] **Step 1: Write the failing tests.**
  - `matchesNameWordsAndAddressStart`: "nov" finds "Ana Novak", and "ana@" finds her address.
  - `peopleYouWroteToComeFirst`
  - `diacriticsAreIgnored`: "golobic" finds "Golobič".
  - `attachmentIsCopiedAndRemovedAfterSend`
  - `oversizeMessageWarns`
- [x] **Step 2: Run them.** App test command. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(compose): attach files and suggest recipients from past mail"`

## Task 2.6: Keyboard map

`PLAN.md`: every list and reading-pane action has a shortcut, documented in Settings. Apple Mail's shortcuts are the base (answer 4).

**Files:**
- Create:
  - `App/Fermata/Shell/KeyboardMap.swift`: the one table, which the menus read;
  - `Settings/ShortcutsSettings.swift`: a Shortcuts pane listing the table;
  - test `KeyboardMapTests`.

| Action | Keys | Action | Keys |
| --- | --- | --- | --- |
| New Message | ⌘N | Archive | ⌃⌘A |
| Reply | ⌘R | Delete | ⌫ |
| Reply All | ⇧⌘R | Flag | ⇧⌘L |
| Forward | ⇧⌘F | Mark as Read / Unread | ⇧⌘U |
| Send | ⇧⌘D | Snooze… | ⌃⌘S |
| Search | ⌘K | Load Remote Content | ⇧⌘I |
| Next / Previous Message | ↓ / ↑ | Undo Send | ⌘Z (while the banner shows) |

- [x] **Step 1: Write the failing tests.**
  - `noTwoActionsShareAShortcut`
  - `everyToolbarActionHasAShortcut`: the reading pane's toolbar actions and the list's actions are all in the map.
  - `shortcutsPaneListsTheWholeMap`
- [x] **Step 2: Run them.** App test command, `KeyboardMapTests`. Expected: compile error, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(app): add the keyboard map and list it in Settings"`

## Task 2.7: Remote-content allow list

`PLAN.md` proof: policy tests. An unlisted sender loads nothing; a listed sender loads images but no scripts or frames. This task also takes the backlog's two 2.7 items: the CSP meta can land in the body, and DNS prefetching is unverified.

**Files:**
- Create:
  - `FermataCore/Models/RemoteContentSender.swift` and migration `v2-remote-content` (UUID key, lowercased address, `modified_at`);
  - `App/Fermata/Mail/RemoteContentBar.swift`;
  - tests `RemoteContentTests` (app) and `RemoteContentStoreTests` (FermataCore).
- Modify:
  - `BodyPolicy`: a second CSP and rule list for allowed images (call 9), and the document head;
  - `MessageBodyView`: picks the policy per message;
  - `ReadingPane`: shows the bar.

**Interfaces:**

```swift
enum RemoteContent: Equatable { case blocked, allowed }
extension BodyPolicy {
    static func document(for html: String, remote: RemoteContent, inline: [InlinePart]) -> String
    static func contentSecurityPolicy(_ remote: RemoteContent, imageSchemes: [String]) -> String  // ["https"] in the app
}
extension MailStore {
    public func allowRemoteContent(from address: String) throws
    public func allowsRemoteContent(from address: String) throws -> Bool
}
```

The document starts with the CSP `<meta>`, then `<meta http-equiv="x-dns-prefetch-control" content="off">`, before anything taken from the message.

**Copy:** the bar reads "Remote content is blocked to protect your privacy.", with the buttons "Load remote content" and "Always for this sender". The second button shows only when the message passed authentication.

- [x] **Step 1: Write the failing tests.**
  - `unlistedSenderLoadsNothing`: phase 1's RF1-2 pages, rendered as `.blocked`, still record no load.
  - `listedSenderLoadsImagesOnly`: with a test scheme in `imageSchemes`, an `img` loads. A `script`, an `iframe`, a CSS `@font-face`, a `video` and a `<link>` from the same scheme do not.
  - `scriptsNeverRunForAListedSender`
  - `cspMetaComesFirst`: HTML with text before `<head>` still yields a document whose first element is the CSP meta.
  - `dnsPrefetchIsOff`: the document carries the control meta.
  - `alwaysIsOfferedOnlyForAuthenticatedSenders`
  - `allowListIsFermataOnlyState`: the schema test lists `remote_content_sender`.
  - `allowListSurvivesARelaunch`
- [x] **Step 2: Run them.** Package test command (`RemoteContentStoreTests`, `StoreMigrationTests`), then the app command (`RemoteContentTests`, `MessageBodyViewTests`). Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit, and delete the two backlog entries in it.** `git commit -m "feat(mail): load remote images for senders you allow"`

Whether WebKit prefetches DNS for links at all stays untested: no headless test can see a DNS lookup. The control meta turns it off either way.

### Task 2.7a: Inline images from the message's own parts

Found in the phase 1 live check: a signature image showed as broken. A `cid:` image is a part of the message itself, so showing it loads nothing from any other host.

**Files:**
- Modify:
  - `Backend.swift`: a `PartFetching` protocol (like `MailPushing`), so `PLAN.md`'s `MailBackend` stays as fixed; 2.8 adds attachments to it;
  - `IMAPBackend`: finds image parts with a Content-ID in BODYSTRUCTURE, fetches them with `BODY.PEEK[section]` and decodes them;
  - `SyncEngine`: `inlineParts(of:)`;
  - `ReadingPaneModel`: asks for them when the body contains `cid:`;
  - `BodyPolicy.document`: swaps each `cid:` source for a `data:` URL.
- Test: `IMAPBackendTests`, `RemoteContentTests`, `HTMLSanitizerTests`.

**Interfaces:**

```swift
public struct InlinePart: Sendable, Hashable { public var contentID: String; public var mimeType: String; public var data: Data }
public protocol PartFetching: Sendable {
    func inlineParts(of message: RemoteMessage.ID) async throws -> [InlinePart]   // images only, no SVG, within call 10's limits
}
```

- [x] **Step 1: Write the failing tests.**
  - `inlinePartsAreFetchedByContentID` (IMAP transcript): a `multipart/related` message with two images. Two parts come back with their Content-IDs, and an SVG part is skipped.
  - `oversizeInlinePartIsSkipped`: an image over 2 MiB.
  - `sanitiserKeepsCidSources`: `<img src="cid:logo@x">` survives sanitising.
  - `cidImagesBecomeDataURLs`: in the document, the `src` is `data:image/png;base64,…`.
  - `unknownCidIsTreatedAsBlocked`: it gets 2.7b's placeholder rule.
  - `inlineImagesLoadNothingRemote`: a WebKit test with a recording scheme handler. The page shows the image and records no load.
- [x] **Step 2: Run them.** Package, then app commands. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(mail): show inline images from the message's own parts"`

### Task 2.7b: A blocked remote image never shows a broken-image icon

Found in the phase 1 live check, with 2.7a.

**Files:** modify `BodyPolicy.document`, and test `RemoteContentTests`.

**The rule:**
- When remote content is blocked, every `img` whose source isn't a `data:` URL loses its `src`, which is kept in `data-fermata-src`.
- An image that states a width and a height of at least 2 px each becomes a neutral placeholder of that size: a light grey box with a hairline border, holding its `alt` text if it has one.
- Any other image, including tracking pixels, collapses (`display: none`).
- "Load remote content" puts the sources back.

- [x] **Step 1: Write the failing tests.**
  - `blockedImagesHaveNoSource`
  - `sizedImageBecomesAPlaceholder`: `width=120 height=40` becomes a 120 × 40 box with the alt text.
  - `unsizedImageCollapses`
  - `trackingPixelCollapses`: 1 × 1.
  - `loadingRemoteContentRestoresSources`
  - `noBrokenImageIsDrawn`: a WebKit test. After load, `evaluateJavaScript` finds no `img` that is complete with `naturalWidth == 0` and visible.
- [x] **Step 2: Run them.** App test command, `RemoteContentTests`. Expected: FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "fix(mail): collapse blocked images instead of drawing them broken"`

## Task 2.8: Open a received attachment

Added at the owner's request (answer 3). Spec section 5: an attachment is "downloaded on first open" and kept on disk. This task also takes the backlog item "A message whose only part is an attachment is fetched whole and reads as unreadable".

**Files:**
- Create:
  - `App/Fermata/Mail/AttachmentOpener.swift`: open with the default app, or save a copy;
  - migration `v2-attachment-part`: `attachment.part_ref` (text, nullable);
  - tests `AttachmentDownloadTests` (FermataSync), `AttachmentOpenerTests` (app).
- Modify:
  - `ParsedAttachment` and `Attachment`: gain `partRef`;
  - `MIMEParser`: numbers parts as IMAP sections do ("1", "2", "2.1"). It reads an `X-Fermata-Section` header when present, which `IMAPBackend.textParts` adds to each rebuilt text leaf, so a large message's `text/calendar` part keeps its server section. A message with attachments and no text part has an empty body, not the fallback text;
  - `IMAPBackend.fetchBody`: for a single-part message that isn't text, fetches only `BODY.PEEK[HEADER]` and lists the part from BODYSTRUCTURE;
  - `PartFetching` (2.7a): gains `attachment(partRef:of:)`;
  - `SyncEngine`: `download(_:into:)`;
  - `SyncController.remove`: deletes the account's attachment folder;
  - the reading pane's attachment chips;
  - `App/project.yml`: the entitlement `com.apple.security.files.user-selected.read-write`, for "Save Attachment…".

**Interfaces:**

```swift
// FermataSync
public protocol PartFetching: Sendable {
    func inlineParts(of message: RemoteMessage.ID) async throws -> [InlinePart]
    func attachment(partRef: String, of message: RemoteMessage.ID) async throws -> Data   // decoded bytes
}
extension SyncEngine {
    /// Fetches once, writes <folder>/<account ID>/<message ID>/<safe file name>, and stores the path.
    public func download(_ attachment: Attachment.ID, into folder: URL) async throws -> URL
}
// App
@MainActor struct AttachmentOpener {
    func open(_ attachment: Attachment) async          // the stored file if there is one, else download first
    func save(_ attachment: Attachment) async          // NSSavePanel
}
```

**Rules:**
- `part_ref` is opaque to the store: the IMAP section path for now, Gmail's attachment ID in phase 3.
- File names lose any path: "/", ":" and leading dots are removed. An empty name becomes "Attachment", and a second file of the same name in one message becomes "name 2.pdf".
- Files live in `Application Support/Fermata/Attachments/` inside the container, and go when their account is removed.

**Copy:**
- The chip's menu: "Open" and "Save Attachment…".
- Errors:
  - "Connect to the internet to open “<name>” for the first time."
  - "“<name>” is no longer on the server."

- [x] **Step 1: Write the failing tests.**

  FermataSync:
  - `attachmentsCarryTheirSection`: in `multipart/mixed` with text and two attachments, the attachments are parts "2" and "3"; nested parts are "2.1".
  - `rebuiltTextLeafKeepsItsServerSection`: a large message's `text/calendar` leaf is listed under its original section.
  - `attachmentOnlyMessageHasAnEmptyBody`: no "Fermata couldn't read this message.", and one attachment is listed.
  - `singlePartAttachmentIsNotDownloaded` (IMAP transcript): a 50 MB `application/pdf` message, and only `BODY.PEEK[HEADER]` is fetched.
  - `attachmentIsFetchedByPart`: `BODY.PEEK[2]` in base64 comes back decoded.
  - `downloadHappensOnce`: a second `download` reads the stored file, and the backend sees one fetch.
  - `hostileFileNameStaysInItsFolder`: "../../evil.sh" is saved as "evil.sh" inside the message's folder, and "" as "Attachment".

  App:
  - `firstOpenDownloadsThenOpens`
  - `offlineFirstOpenSaysSo`: a transient error gives the copy above.
  - `removingAnAccountDeletesItsFiles`
- [x] **Step 2: Run them.** Package test commands (`AttachmentDownloadTests`, `MIMEParserTests`, `IMAPBackendTests`), then the app command (`AttachmentOpenerTests`, `SyncControllerTests`). Expected: compile errors, then FAIL.
- [x] **Step 3: Implement,** including the entitlement in `project.yml`, then regenerate.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit in two parts.** `git commit -m "feat(sync): fetch an attachment's part on first open"`, then `git commit -m "feat(mail): open and save received attachments"`. Delete the backlog entry in the first.
- [ ] **Step 6: Live check (owner).** Open a PDF attachment: Preview shows it. Open it again with Wi-Fi off: it still opens. Save a copy to the Desktop. If Preview can't read the file from Fermata's container (macOS protects app containers), the open path changes to an in-app Quick Look preview; record that as a ruling.

---

## Done-when check

`PLAN.md`: one full day of iCloud mail is handled in Fermata only, and actions taken with the network off apply after reconnecting.

- [x] Run `scripts/check.sh`. Expected: exit 0.
- [ ] **Owner, live:** a working day of iCloud mail in Fermata only: read, mark unread, archive, delete, flag, snooze, reply, reply all, forward, and a new message with an attachment, sent once with "Undo" used. Each change shows on the phone.
- [ ] **Owner, live:** with Wi-Fi off:
  - archive two messages;
  - flag one;
  - send one;
  - quit.

  Turn Wi-Fi on and relaunch. Each action applies, in order; the message arrives once, and Sent holds one copy.
- [ ] **Owner, live:**
  - a message with an inline signature image shows it;
  - a newsletter shows placeholders and no broken-image icons;
  - "Load remote content" shows its images;
  - "Always for this sender" holds after a relaunch.
- [ ] **Owner, live:** open a received PDF, then open it again with Wi-Fi off.
- [ ] **Owner, live:** leave Fermata open past midnight. Today and the date labels move on without a relaunch.
- [ ] Record the outcome under "Done-when result" and get the owner's sign-off before phase 3 starts.

## Execution notes

Implemented 2026-12-01 to 2026-12-02 on branch `phase-2-actions-compose`, in the order "How this plan is staged" gives. Every task passed `scripts/check.sh`. A fresh-context review of the whole branch found 1 critical, 10 important and 15 minor issues, and set 9 aside. At the owner's choice the critical and all ten important ones were fixed in one pass, each with a failing test first, or a mutation check where the failing run was only a compile error. After the fix pass `scripts/check.sh` passes: FermataCore 65, FermataSync 148, FermataAgent 4, app 179, and the iOS builds.

**Decisions taken during execution** (deviations from this plan, with what each costs if wrong):

*Errors, start-up and the sanitiser (2.0a–2.0f)*
- **A TLS failure other than an untrusted certificate** (an old protocol, a failed handshake) reads "Couldn't set up a secure connection to the server." The plan had only the certificate's copy. Both are permanent.
- **Only a failing header pass marks the account row.** A body that fails on its own doesn't; `runPass` is split into `syncHeaders` and `downloadBodies`.
- **The newer-schema alert also says "Quit",** since the app quits after either alert.
- **Kept raw-text elements** (style, textarea, title, xmp) copy their content to the first real end tag with every `<` written `&lt;`: inside SVG or MathML a style element holds markup. Cost: CSS that uses `<` (range media queries) stops working in a message's style block. `noscript` is not treated as raw text: its tags go and its content is sanitised as markup. `plaintext` escapes the rest of the document.
- **The midnight test builds its dates in the fixture time zone,** the one the app's labels use, not Los Angeles as the plan wrote.

*Outbox and actions (2.1–2.4)*
- **`outbox.state` is plain text** ("queued", "running", "done", "failed") with `failure_reason` beside it, not JSON, so `nextRunnable` filters in SQL.
- **The overlay.** Archive moves the Inbox copies to Archive; delete moves every copy to Trash; move leaves one copy, in the destination. `markDone` writes the result into the synced rows in the same transaction. An action awaiting approval has no effect on screen. Cost: between done and the next pass an archived message shows in no mailbox.
- **Every IMAP write selects its mailbox again** and leaves alone a copy whose UIDVALIDITY changed. Cost: one SELECT per action.
- **Without MOVE,** the backend searches the destination for each Message-ID, copies only what is missing, then stores `\Deleted` and UID EXPUNGEs just those UIDs. Cost: replaying a message with no Message-ID can leave two copies.
- **Drafts and Sent are found by LIST on each save or send,** not cached, and a draft's new server copy by SEARCH after the APPEND, not by APPENDUID. Cost: one round trip per send.
- **SMTP.** Implicit TLS on 465 (answer 1). EHLO names the client `[127.0.0.1]`, so the Mac's host name stays out of every message's trace headers. 535 and 534 mean "Needs sign-in"; SIZE and 552 give "This message is larger than iCloud accepts (27 MB)."; any other 5xx is permanent and 4xx transient. IMAP's `ResponseQueue` became the generic `ReplyQueue<Element>`, used by both protocols.
- **The IMAP connection takes turns** (review, critical). The sync worker, the outbox runner and part fetches share one `IMAPBackend`, whose `perform` now serves callers first come first served; `ReplyQueue` refuses a second reader instead of dropping the first.
- **A send that SMTP accepted is not sent again** while the app runs (review): a retry only finishes the copy in Sent. Cost: a crash in that window can still resend on a server that keeps no copy of its own.
- **Only a failing send steps aside** (review). It gets its own retry time, 30 s doubling to 30 min, so other actions go on, and new work cuts a backoff short. Sends never fail for good, so an offline send goes out later; after 3 tries the notice reads "Couldn't send “X” yet. Fermata keeps trying." Cost: a send that can never get through keeps trying.
- **The name on sent mail is set per account** (the owner's answer, 2026-12-02, after the review). Each row in Accounts settings has a "Name on sent mail" field, stored as `account.sender_name` (migration `v2-sender-name`) and used in From for sends and saved drafts. While it is empty, mail goes out from the bare address: the account's display name is the service ("iCloud"), not the person.
- **The draft table came with 2.4, not 2.5b,** because undo send sends a stored draft. Snooze is a direct store write (answer 2), not an outbox action; a returned snooze sorts by its return time. "Later Today" is always 3 hours on. Cost: late at night it lands after midnight.

*Compose (2.5)*
- **TextKit 1.** A probe found TextKit 2 stays on with the free-times block and with lists, but phase 0 found its view provider never loads the block, and TextKit 1 has every attribute 2.5a needs. Cost: the older stack may need replacing later.
- **Quotes carry a Fermata attribute** and are written as one blockquote; list markers are text, which the writer strips. A reopened draft imports its HTML and quote marks don't survive that, so after Undo a reply's quote becomes plain indented text.
- **Compose is a window per draft.** New Message, Reply, Reply All and Forward save a draft first and open it. A restored window whose draft is gone starts a new one, never the fixture draft.
- **The To, Cc and Bcc rows became editable** (phase 0 left them static). An address typed but not confirmed is committed on Send, and Send with no recipient shows "Add at least one recipient." (review).
- **Replies go to Reply-To** when a message names one (review). Migration `v2-reply-to` adds the column. Cost: mail synced before this has no Reply-To until its mailbox resyncs.
- **Forward attaches the original's files** (review), fetching any not opened yet. This overturns the 2.5b deferral.
- **"Open Draft" on the notice for a failed or stalled send; "Edit Draft" for a message in Drafts** (review). Edit Draft opens the local draft, or starts one from the server copy with its Message-ID.
- **Sent shows the sent text** (review). A row known only from Drafts takes the headers of a copy merged in from another mailbox, and its body is fetched again.
- **Recipient suggestions are built in memory** from the messages on screen, once per list change. Cost: a scan of every message per change (backlog).
- **The size warning uses iCloud's limit from the 2026-12-01 probe** (28,319,744 bytes); the send itself checks the server's live SIZE.
- **The user-selected files entitlement came with 2.5c, not 2.8,** since attaching a picked file needs it. Attached files are copied to `Application Support/Fermata/Drafts/<draft ID>/` and removed after the send or on Discard.

*Keyboard (2.6)*
- **Delete is ⌫ in the message list only.** The review found that ⌘⌫ as a menu key trashed the selected message while typing in Compose. The Message menu now works only while the main window has focus. Cost: that scoping is checked live, not by a unit test.
- **Search is ⌥⌘F, Apple Mail's, not the mock's ⌘K,** which Compose uses for Add Link (answer 4). ⌃⌘S snoozes until tomorrow 08:00. Bulleted and numbered lists are ⇧⌘7 and ⇧⌘8; Apple Mail has none. Settings gained a Shortcuts pane listing every key.

*Message bodies (2.7, 2.7a, 2.7b)*
- **The policy's two metas open the document** (the CSP, then DNS prefetching off), before anything from the message. Whether WebKit would prefetch at all is untested.
- **An allowed message gets its own CSP and rule list,** which let images over https through; scripts, frames, fonts, media and stylesheets stay blocked. "Load remote content" lasts for the message while the app runs. "Always for this sender" is offered only for mail that passed authentication, and a listed sender's images load only for such mail (review).
- **Inline images** are `image/*` parts with a Content-ID, never SVG, at most 2 MiB each and 10 MiB in all. They are fetched when a body with `cid:` is shown and kept while the app runs. Cost: offline, a message not opened online shows placeholders.
- **A blocked image is rewritten, not left as an empty `<img>`.** One sized at least 2 × 2 px becomes a light box holding its alt text; any other goes. Cost: an image sized only by CSS collapses while blocked.

*Attachments (2.8)*
- **Each attachment gets its own folder,** `Application Support/Fermata/Attachments/<account>/<message>/<attachment>/<name>` (review), so two files with one name don't overwrite each other and each keeps its name. They go with the account.
- **A single-part message that isn't text is listed without downloading only when it is over 1 MiB;** a smaller one downloads with its message.
- **The reading pane had no attachment row.** Chips now show under HTML and plain bodies: a click opens, and the context menu has Open and Save Attachment….

*Build and tests*
- **Migrations run in the order the tasks added them** (v2-outbox, v2-draft, v2-remote-content, v2-attachment-part, v2-reply-to, v2-sender-name). One had been registered out of order; no database had applied a v2 migration.
- **Where a test's RED was only a compile error, it was checked by mutation,** each restored from a backup copy.
- **One flaky test** (a hostile attachment name) raced the worker's own body download. It now waits for the stored body.

**Deferred from the final review:** the 15 minor findings and the items the reviewer set aside are in [`backlog.md`](backlog.md), under "From the phase 2 review (2026-12-02)". Three set-aside items stand as built: iCloud's search lag after an APPEND or COPY (the live send checks it), macOS's quarantine on opened attachments (the live PDF check confirms it), and no Bcc in the Drafts copy (a plan rule).

## Done-when result

Not run yet. Built and tested; the owner's live checks above are still to run.
