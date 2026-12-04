# Send delay — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Send waits for a delay the person sets (Off, 10 s, 30 s, 1 min, 2 min). While a message waits, the banner and the Outbox both offer Undo, Edit and Send now. Each of the three either wins or loses against the send as it starts, and no path sends a message twice. Quitting with a message waiting asks first. A message whose time passed while Fermata was closed or the Mac was asleep is sent on return, and a notice says so.

**Architecture:**
- **`FermataCore`.** The outbox makes every decision in one write transaction:
  - the runner *claims* a send;
  - Undo and Edit *withdraw* it;
  - Send now *makes it due*.

  GRDB has one writer, so a claim and a withdrawal can't both win. `Policy` holds the five delay values. The store's snapshot carries every send still waiting, with its draft.
- **`FermataSync`.** `OutboxRunner` runs only what it claimed, and removes a sent draft's files after the send is marked done.
- **`FermataScreens`.**
  - The `SendDelay` preference, read through the existing `PreferenceStore`.
  - `SendDesk`: the one list of waiting sends that the banner, the Outbox and the quit question all read, and the one place Undo, Edit and Send now go through.
  - The decisions about quitting, launch and wake, and every line of text these screens show.
- **The app.** The views: the banner, the Outbox mailbox, Settings › Compose and the quit question. It also holds the AppKit hooks for quit, logout, sleep and wake.

**Tech Stack:** as phase 3. No new package. `NSApplicationDelegateAdaptor` for quit; `NSWorkspace` notifications for sleep and wake.

**Spec:** [`docs/SPEC.md`](../SPEC.md) section 14, with sections 3, 5 and 8. GitHub issue 5. Layout: `MainSending.dc.html`, `Outbox.dc.html`, `ComposeSettings.dc.html` and `SendQuit.dc.html` in [`design/mock/`](../../design/mock/).

**Base:** branch `feat/send-delay`, from `main` at `c12dfd2` (List only and the Appearance pane merged), plus the owner's two spec commits brought in: dark mode's spec (`1b5cf04`, the same patch as on `feat/dark-mode`), which the send-delay commit (`d4b8460`) sits on.

**Status:** approved by the owner on 2026-12-03, with each recommendation below accepted, to be executed subagent-driven.

## How this plan is staged

1. **Gate 1, passed 2026-12-03.** The owner reviewed this plan and accepted the recommendation of each question below; the tasks they touch (3, 5, 6 and 8 to 10) are written to them.
2. **Order:** 1 → 2 → 3 → 4 → 5 → 6, then 7 to 10 (views, in any order), then 11 (fixtures and snapshots). Tasks 3 and 4 make sending exactly-once on their own, before any screen changes.
3. **`scripts/check.sh` passes before every commit** that touches code. One commit per task unless a task says otherwise.
4. **Live checks are the owner's** and are listed in the Done-when check. No test touches a live account.

## Answers from the owner (2026-12-03)

The owner accepted all five recommendations. Section 14 didn't settle these; task 1 records the answers that change behaviour in the spec.

1. **The iOS branch uses the code this replaces.** `v2-ios-mail` (13 commits, not merged) reads `AppModel.pendingSend` and `Policy.undoSendWindow`. It has also moved Undo into FermataScreens (`MailActions+Compose.swift`). This plan removes all three. **Recommendation:** remove them outright here. When `v2-ios-mail` takes `main`, its banner reads `SendDesk`, like the Mac's. `SendDesk.sendAllNow()` is there for section 14's iPhone rule ("sent at that moment"), but this branch doesn't wire it. The alternative is to keep `pendingSend` and `undoSendWindow` as deprecated stand-ins until the iOS branch merges. That eases its merge, but leaves code that can undo only one message.
2. **"Send Now and Quit" when the message can't go at once** (no network, a slow server, an account that needs sign-in). **Recommendation:** the question's place shows "Sending 1 message…", and Fermata quits as soon as the message is sent or has failed. If it hasn't gone within 10 seconds, Fermata quits anyway. The message stays waiting and goes at the next launch, with the reopen notice. The alternative is to wait as long as it takes, with a "Quit Anyway" button.
3. **A message whose time is up but that hasn't started** (offline, or Off with no network). Nothing has begun to go, so by section 14's rule Undo and Edit can still win. **Recommendation:**
   - The banner leaves at 0:00.
   - The Outbox keeps the row as "Waiting to send", with Undo and Edit but no Send now. This includes a message sent with the delay Off.
   - Quitting with such a message asks too, with the line "…is waiting for a connection" in place of "sends in 0:28".
   - A send that has been tried and keeps failing doesn't make quitting ask: the notice already reports it.
4. **A send that has been tried and keeps failing** ("Couldn't send yet. Trying again"). Today the notice's Open Draft opens that draft while the runner still retries it, and Send in that window queues a second send of the same draft: a path to two copies. **Recommendation:**
   - The Outbox row for such a send offers Edit only. There is no Undo: an earlier try may have reached the server, so "Nothing was sent" could be false.
   - The notice's Open Draft becomes the same Edit. It withdraws the retry when the runner isn't sending it at that moment; otherwise it says the message is being sent.
   - The edited message keeps its Message-ID, so both backends' Sent check (RF-1) still stops a copy if an earlier try got through.

   The alternative is to leave Open Draft as it is and only refuse a second send while a draft has one queued.
5. **The notice after a sleep, and how long notices stay.** Section 14 gives only "1 message was sent when Fermata reopened." **Recommendation:**
   - After a sleep: "1 message was sent when your Mac woke." Plurals: "2 messages were sent when…".
   - Both stay until clicked away, because they report something that happened while the person wasn't watching.
   - The lines after Undo or Send now ("Back in Drafts. Nothing was sent.", "Sent to Ana Novak.") go after 4 seconds, as the mock's do.

## Calls made in this plan

Open to change at review.

1. **"Begun to go" means claimed at least once.** That is, state `running`, `done` or `failed`, or `attempts > 0`. Before that point a send can be withdrawn; after it, Undo and Edit lose and say "“Subject” was already sent." Send now never queues anything new: it only moves the waiting send's `notBefore` to now, so pressing it twice, or with Undo, can't produce a second copy.
2. **One live send per draft.** `enqueueSend` refuses a draft that already has a send queued or running. Compose's Send after Edit works, because Edit withdrew the old one first.
3. **Undo saves the draft to the server's Drafts**, as closing Compose does (`saveDraft`), and opens no window. Fermata lists Drafts from the server's copies, so the draft shows there once that save is done and the pass after it has run: seconds when online. A Drafts row for local-only drafts is outside this plan.
4. **Edit** withdraws the send, then opens the draft in Compose, which already restores recipients, subject, text, attachments, From account and thread from the draft row. The attachment files stay on disk until the send is marked done (task 4), so they are there to reopen.
5. **The preference** is the number of seconds as a string under `compose.sendDelay` in the `PreferenceStore`. A missing or unknown value reads as 10. A send's `notBefore` is fixed when Send is clicked, so a change applies from the next Send.
6. **The countdown** shows m:ss rounded up to the whole second ("0:28", "1:00", "2:00"), and never goes below 0:00. Views tick once a second with `TimelineView`. `SendDesk` takes `now` as an argument. In fixture mode it is the fixture instant, so snapshots always read 0:28.
7. **The banner** shows the counting send that goes first: earliest `notBefore`, then queue order. Its extra line counts the other sends not yet started ("2 more waiting"), and clicking it opens the Outbox. A send that keeps failing is never counted there; the notice covers it. The banner is hidden while the Outbox is open, and when nothing is counting.
8. **Lines after an action** take the mock's banner place and style:
   - Undo: "Back in Drafts. Nothing was sent."
   - Send now: "Sent to Ana Novak." once the runner has marked it done; until then the banner reads "Sending…".
   - Undo or Edit too late: "“Re: Q1 roadmap review” was already sent."

   A delay that runs out on its own shows no line.
9. **Undo Send (⌘Z)** acts on the selected waiting message while the Outbox is open, and on the banner's message elsewhere.
10. **The Outbox** is `MailboxSelection.outbox`.
    - It is a favourite under Drafts, shown while it holds a waiting, failing or failed send. Its count is the number of rows, as in the mock.
    - If it empties while open, it stays on screen as "Nothing is waiting to be sent." until another mailbox is chosen.
    - The notice at the foot of the message list for a failed send stays as it is (spec), apart from question 4.
11. **Quitting.** An app delegate (`NSApplicationDelegateAdaptor`) answers `applicationShouldTerminate`. A quit whose Apple event carries a logout, restart or shutdown reason (`kAEQuitReason`) never asks and counts as Quit (section 14). The question is an `NSAlert` with the mock's text, icon and button order: Quit, Don't Quit, then Send Now and Quit as the default button.
12. **Overdue sends.**
    - At launch, a send is overdue when it hasn't started and its `notBefore` is before the launch.
    - At wake, it is overdue when its `notBefore` fell between `willSleep` and `didWake`. On wake the app also tells every account's runner to look again, without waiting for the clock.
    - The notice counts the overdue sends that end `done`, once each. A failure goes to the failure notice instead.
13. **An approved agent draft** (section 8) gets `notBefore` = approval time + the delay at that moment. This applies to the store's `approve` and to the fixture Approvals screen, which phase 7 makes real. It is listed in the Outbox like any send. The approval banner reads "Sending from Work in 30 seconds." (or "now." with Off).
14. **No new colours.** Dark mode's palette is not on `main`: `feat/dark-mode` holds only its spec. New views use `Theme` names, which match section 13's palette names (`content`, `rail`, `hairline`, `control`, `segmentTrack`, `accent`, `text`, `secondary`, `field`, `warningBackground`, `warningText`).
    - The banner's surface is `elevated` in the palette. It uses `Theme.content` (white, the same light value) until dark mode adds `elevated`.
    - The banner's shadow is the mock's.
15. **Fixture mode works too.** `SendDesk` acts through a `SendLedger` protocol with two implementations:
    - the store, through `SyncController`;
    - an in-memory ledger over the fixture outbox, so `-fixtures` snapshots and clicks behave.
16. **Three backlog items are fixed here and removed from `backlog.md`:** "Undo at the due instant" (task 3), "One undo at a time" (task 5) and "Crash between send and clean-up" (task 4).
17. **Sweep's ten-second hold** isn't in the code yet (phase 6b). Nothing here touches it. Task 1 adds to PLAN.md's 6b.6 that the hold is its own value, not the send delay.

## Global Constraints

- macOS 27.0; iOS 27.0 for `FermataCore`, `FermataSync` and `FermataScreens`, which must build for both using only API on both. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency, in every package.
- `FermataCore`, `FermataSync` and `FermataScreens` import no UI framework. Quit, sleep and wake hooks live in the app. What they decide lives in `FermataScreens`.
- Every `.swift` file in `App/Fermata` imports SwiftUI or AppKit (`scripts/check.sh` checks).
- The App target and `FermataScreens` import no networking API.
- Preferences live in UserDefaults through `PreferenceStore`. Tests use `MemoryPreferenceStore` and never touch real defaults.
- Every outbox action is idempotent and safe to replay. No path sends a message twice.
- Exact values from the spec: delay choices 0, 10, 30, 60 and 120 s, default 10 s. Sweep's "Never again" hold stays 10 s, on its own.
- Tests run headless. Clocks are injected: `ManualClock` in `FermataSync`, a `now` argument in `FermataScreens`. No test sleeps on the real clock to pass.
- UI copy in British English.
- Commits: commitizen style, grouped by functionality, no attribution lines. Run `scripts/check.sh` before every commit that touches code. No push, merge or tag; issue 5 stays open.

**Commands used below:**
- **Package tests:** `TZ=America/Los_Angeles swift test --package-path Packages/<Package> --filter <Suite>`
- **App tests:** `scripts/generate-project.sh && xcodebuild test -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:FermataTests/<Suite>`
- **A snapshot:** `build/DerivedData/Build/Products/Debug/Fermata.app/Contents/MacOS/Fermata -fixtures -screen <name> -snapshot <name>`, written to `/private/tmp/fermata-snapshots/<name>-<n>.png`.
- After adding a file to a package, delete `build/DerivedData` before the app test run (backlog: Xcode misses new package files).

## Review Focus

Failure modes section 14 implies. Each is pinned to a task.

1. **RF-S1 Undo at the due instant.** The runner reads the send; Undo deletes it; the runner marks a missing row running and sends anyway, while Undo says "Nothing was sent". This is today's code (backlog). Test in 3 and 4.
2. **RF-S2 Two sends in quick succession.** Each can be undone on its own. The banner shows the one that goes first and counts the other. Test in 5.
3. **RF-S3 Edit, then Send.** One live send per draft. If Edit loses, nothing opens and the person is told the message was sent. Test in 3 and 5.
4. **RF-S4 A crash after the server took the message** but before it was marked done. The replay must not fail with "An attachment can't be read any more.", and must not send again (RF-1). While a send waits, its attachment files must still be there for Edit. Test in 4.
5. **RF-S5 Send Now and Quit without a network.** The quit must not hang. Test in 6.
6. **RF-S6 Asleep through the due time.** The message goes on wake and is reported once, not again at the next launch. Test in 6.
7. **RF-S7 The setting changes while a message waits.** The waiting message keeps its time. Test in 5.

## File Structure

```
Packages/FermataCore/Sources/FermataCore/
  Policy.swift                         sendDelayChoices, defaultSendDelay; undoSendWindow removed
  Store/OutboxStore.swift              claimNext, withdrawSend, sendNow, enqueueSend, approve(…sendDelay:); cancel removed
  Store/MailStore.swift                MailSnapshot.waitingSends ([WaitingSendRecord]: the action and its draft)
Packages/FermataCore/Tests/FermataCoreTests/
  SendDecisionTests.swift              claim, withdraw, send now, one live send per draft, approval
Packages/FermataSync/Sources/FermataSync/Engine/OutboxRunner.swift   runs only what it claimed; files go after markDone
Packages/FermataSync/Tests/FermataSyncTests/
  UndoSendTests.swift → SendDelayTests.swift   the race, with ManualClock and a held send
  FakeMailBackend.swift                a gate that holds `send` open until released
Packages/FermataScreens/Sources/FermataScreens/
  Settings/SendDelay.swift             the preference: titles, the pane's line, footer and approval wording
  Settings/MailLayout.swift            AppPreferences gains sendDelay
  Compose/SendDesk.swift               WaitingSend, SendOutcome, SendLedger, SendDesk (banner, actions, lines)
  Compose/SendDeskTiming.swift         QuitDecision, QuitQuestion, overdue sends at launch and wake, the notices
  Compose/ComposeModel.swift           Send uses the preference; footer note
  Store/SyncController.swift           send(draftID:account:delay:), the ledger calls, wakeOutboxes()
  Approvals/ApprovalsModel.swift       approval holds a send; banner wording
  Shell/Navigator.swift                MailboxSelection.outbox, SettingsPane.compose, launch screens
  AppModel.swift                       pendingSend removed; sendDesk
Packages/FermataScreens/Tests/FermataScreensTests/
  SendDelayPreferenceTests.swift, SendDeskTests.swift, SendDeskTimingTests.swift
Packages/FermataCore/Sources/FermataFixtures/Resources/screens.json   the mock's two Outbox sends
App/Fermata/
  Compose/SendBanner.swift             rewritten to MainSending.dc.html; the line after an action
  Compose/ReplyBuilder.swift           SendUndo removed (now SendDesk)
  Mail/OutboxScreen.swift              Outbox.dc.html: the list and the selected send
  Mail/OutboxNotice.swift              Open Draft goes through SendDesk (question 4)
  Shell/MailSidebar.swift              the Outbox favourite under Drafts
  Shell/AppDelegate.swift              quit, logout and shutdown; sleep and wake
  Shell/SendQuitAlert.swift            SendQuit.dc.html
  Shell/KeyboardMap.swift              Undo Send through SendDesk
  Settings/ComposeSettings.swift       ComposeSettings.dc.html
  Settings/SettingsView.swift          Compose after Appearance
App/FermataTests/
  ComposeDraftTests.swift (updated), SendBannerTests.swift, QuitTests.swift
```

---

## Task 1: Record the decisions

Not code. One commit: `docs: record the send delay decisions`.

- [ ] **Step 1: Spec section 9.** Add a row after "Updates":

  | Send delay | Settings › Compose: Off, 10 s, 30 s, 1 min or 2 min, 10 s by default, one value for every account, kept in UserDefaults. A send waits in the Outbox on this Mac; Undo, Edit and Send now win or lose against the send as it starts. Quitting with a message waiting asks; a message overdue after a quit or a sleep is sent on return, with a notice | Decided by the owner, 2026-12-03, from GitHub issue 5 (section 14). Two minutes at most: the Mac can't send while asleep or while Fermata is closed |

  Record the answers to this plan's questions in section 14, where they change behaviour.
- [ ] **Step 2: Global Constraints.** In `PLAN.md` and `CLAUDE.md`, replace "undo-send window 10 s" with "send delay choices 0, 10, 30, 60 and 120 s, default 10 s".
- [ ] **Step 3: `PLAN.md`.** Under "How to use this plan", add the send delay to "Work outside the phases", with a link to this plan. In 6b.6, say the ten-second hold is its own value and does not follow the send delay.

## Task 2: The delay as a preference

**Files:** `Policy.swift`, `Settings/SendDelay.swift`, `Settings/MailLayout.swift` (AppPreferences), `ComposeModel.swift` (footer), `ApprovalsModel.swift` (banner). Test: `SendDelayPreferenceTests.swift`.

**Interfaces** (produced):

```swift
// FermataCore/Policy.swift
public static let sendDelayChoices: [Int] = [0, 10, 30, 60, 120]   // seconds; 0 is Off
public static let defaultSendDelay = 10

// FermataScreens/Settings/SendDelay.swift
public nonisolated enum SendDelay: Int, CaseIterable, Hashable, Sendable {
    case off = 0, tenSeconds = 10, thirtySeconds = 30, oneMinute = 60, twoMinutes = 120
    public var title: String          // "Off", "10 seconds", "30 seconds", "1 minute", "2 minutes"
    public var settingsLine: String   // ComposeSettings.dc.html's delayLine, for this value
    public var footerNote: String     // "undo send 10 s" … "undo send 2 min"; Off: "sends at once"
    public var approvalWait: String   // "in 10 seconds", "in a minute", "in 2 minutes"; Off: "now"
}
// AppPreferences
public var sendDelay: SendDelay       // key "compose.sendDelay"; saved on change; missing or unknown → .tenSeconds
```

- [ ] **Step 1: Write the failing tests.**
  - `choicesMatchTheSpec`: `SendDelay.allCases.map(\.rawValue) == Policy.sendDelayChoices`, and the default is 10.
  - `titlesAndLines`: the five titles. The Off line is "Mail is sent the moment you click Send. There is no undo." The 1-minute line is "After you click Send, the message waits a minute on this Mac. Until then you can undo it, edit it or send it at once."
  - `savedAndRead`: set 30 through `AppPreferences(store: MemoryPreferenceStore())`; a new `AppPreferences` on the same store reads 30.
  - `unknownValueReadsAsDefault`: stored "45" and "x" both read as 10.
  - `footerFollowsTheSetting`: `ComposeModel.footerNote` with 30 is "Draft saved to Work · undo send 30 s".
  - `approvalBannerFollowsTheSetting`: an approved fixture send with 60 reads "Approved by you. Sending from Work in a minute."
- [ ] **Step 2: Run.** Package tests, `SendDelayPreferenceTests`. Expected: FAIL (no `SendDelay`).
- [ ] **Step 3: Implement.** Remove `Policy.undoSendWindow`, and fix every reader the compiler names: `ComposeModel`, `SyncController` (task 5 finishes it), `ApprovalsModel` and the tests.
- [ ] **Step 4: Run** the suite, then `scripts/check.sh`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(compose): make the send delay a preference`

## Task 3: The outbox decides

The one place that decides, at the bottom: single write transactions in `OutboxStore`. **RF-S1** and **RF-S3** at store level.

**Files:** `Store/OutboxStore.swift`, `Store/MailStore.swift`, `Store/Records.swift` if needed. Test: `SendDecisionTests.swift`.

**Interfaces** (produced, used by 4 and 5):

```swift
public enum SendWithdrawal: Equatable, Sendable {
    case withdrawn(draftID: UUID)   // removed before it began to go: nothing was sent
    case started                    // claimed at least once: it is going, or has gone
    case missing                    // no such send: already withdrawn, or cleared
}
extension MailStore {
    /// One write: the first runnable action (the rules of today's nextRunnable), marked running.
    public func claimNext(account: Account.ID, now: Date) throws -> OutboxAction?
    /// One write: deletes the send if it hasn't begun to go (call 1).
    public func withdrawSend(_ id: OutboxAction.ID) throws -> SendWithdrawal
    /// One write: a send that hasn't begun to go becomes due at `now`. False once started or missing.
    public func sendNow(_ id: OutboxAction.ID, at now: Date) throws -> Bool
    /// Queues a send unless the draft already has one queued or running (call 2). `delay` 0 means due at once.
    public func enqueueSend(draftID: UUID, account: Account.ID, origin: OutboxAction.Origin,
                            needsApproval: Bool, at now: Date, delay: Int) throws -> OutboxAction.ID?
    /// An approved send starts its delay now (call 13).
    public func approve(_ id: OutboxAction.ID, at date: Date, sendDelay: Int) throws
}
public struct WaitingSendRecord: Sendable, Equatable { public let action: OutboxAction; public let draft: Draft? }
// MailSnapshot
public var waitingSends: [WaitingSendRecord]   // sends queued or running, approved or the person's own,
                                               // with their draft, in notBefore then queue order
```

`cancel(_:)` and `nextRunnable` go. Their callers move to `withdrawSend` and `claimNext`.

- [ ] **Step 1: Write the failing tests** (in-memory database, fixed dates):
  - `withdrawBeforeClaimWins`: withdraw gives `.withdrawn(draftID:)`, then `claimNext` gives nil, and the draft row is still there.
  - `claimBeforeWithdrawWins`: claim, then withdraw gives `.started`; the row stays `running`.
  - `triedSendHasStarted`: a queued send with `attempts == 1` gives `.started`.
  - `withdrawTwice`: the second call gives `.missing`.
  - `sendNowMovesTheTime`: `notBefore` becomes `now`; once claimed, `sendNow` is false and changes nothing.
  - `oneLiveSendPerDraft`: a second `enqueueSend` for the same draft is nil while the first is queued or running, and allowed after a withdrawal.
  - `offIsDueAtOnce`: delay 0 gives `notBefore == now`, and `claimNext(now:)` returns it.
  - `approvalHoldsTheSend`: `approve(at: t, sendDelay: 30)` gives `notBefore == t + 30`; for a non-send action `notBefore` stays nil.
  - `snapshotListsWaitingSends`: queued and running sends with their drafts, in order. An unapproved agent send, a done send and a failed send are not listed. A failed send stays in `failedActions`.
  - `claimAndWithdrawRace`: 200 rounds; in each, `claimNext` and `withdrawSend` start together from two tasks on a file-backed database (`AppDatabase.open(at:)`, a pool). Exactly one wins each round.
- [ ] **Step 2: Run.** Package tests, `SendDecisionTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Each method is one `writer.write`.
  - `claimNext` selects and updates in the same transaction (`UPDATE … WHERE id = ? AND state = 'queued'`, checking the row count).
  - `withdrawSend` reads the row's state and attempts and deletes it in the same transaction.
- [ ] **Step 4: Run** the suite and the whole FermataCore package. Expected: PASS.
- [ ] **Step 5: Commit.** `fix(core): decide claim, withdrawal and send now in one write each`

## Task 4: The runner sends only what it claimed

**RF-S1** end to end, with the runner. **RF-S4**.

**Files:** `Engine/OutboxRunner.swift`; tests `SendDelayTests.swift` (renamed from `UndoSendTests.swift`) and `FakeMailBackend.swift`.

- [ ] **Step 1: Write the failing tests** (`ManualClock`; the runner's `now` follows it; a send due at 10 s):
  - `undoJustBeforeTheTimeWins`: advance to 9.999 s, withdraw, advance to 10 s. Nothing is sent and the draft is still there.
  - `undoAtTheInstantLoses`: hold the backend's `send` open with the gate, advance to 10 s, then wait until the runner is inside `send`. Withdraw gives `.started`. Release the gate: exactly one message is sent.
  - `theRaceSendsOnce`: 100 rounds of advance-to-due and withdraw started together. In each round, either one message was sent and the withdrawal says `.started`, or none was sent and it says `.withdrawn`.
  - `sendNowSendsOnce`: `sendNow` twice, then wake the runner. One message is sent.
  - `offSendsAtOnce`: delay 0 sends without advancing the clock.
  - `replayAfterACrashDoesNotFail` (RF-S4): the backend records a send and then the runner is stopped before `markDone`, simulating a crash. Restart: no failure, no second send (the fake's Sent already holds the Message-ID), and the draft's files are gone only after `markDone`.
  - The existing tests keep passing with `Policy.defaultSendDelay`.
- [ ] **Step 2: Run.** Package tests, `SendDelayTests`. Expected: `theRaceSendsOnce` and `replayAfterACrashDoesNotFail` FAIL on today's code. (`undoAtTheInstantLoses` passes there too: the old runner already marked a send running before sending. It guards the outcome from now on.)
- [ ] **Step 3: Implement.** `runNext` uses `claimNext`. `removeFiles(of:)` moves after `markDone`, into the done path.
- [ ] **Step 4: Run** the suite and the whole FermataSync package. Expected: PASS.
- [ ] **Step 5: Commit.** `fix(sync): send only what the runner claimed, and keep files until done`. Remove the "Undo at the due instant" and "Crash between send and clean-up" backlog entries in this commit.

## Task 5: Every waiting send, and the one place for Undo, Edit and Send now

**RF-S2**, **RF-S3**, **RF-S7**. Replaces `AppModel.pendingSend` and the App target's `SendUndo`.

**Files:** `Compose/SendDesk.swift`, `AppModel.swift`, `ComposeModel.swift`, `Store/SyncController.swift`, `Approvals/ApprovalsModel.swift`, `Store/StoreFeed.swift`. Test: `SendDeskTests.swift`.

**Interfaces** (produced, used by 6 to 10):

```swift
public struct WaitingSend: Identifiable, Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case counting(until: Date), due, sending, stalled, failed(reason: String) }
    public let id: OutboxAction.ID
    public let draftID: Draft.ID
    public let accountID: Account.ID
    public let subject: String          // "(No subject)" when empty
    public let firstRecipient: String   // name, or address
    public let stage: Stage
}
public enum SendOutcome: Equatable, Sendable {
    case backInDrafts                   // Undo won
    case editing(Draft.ID)              // Edit won: open this draft
    case sending                        // Send now: due now
    case alreadySent(subject: String)   // Undo or Edit lost
    case nothingWaiting
}
public struct SendBannerContent: Equatable, Sendable {
    public let sendID: OutboxAction.ID
    public let clock: String            // "0:28"
    public let about: String            // "Re: Q1 roadmap review, to Ana Novak"
    public let moreWaiting: String?     // "2 more waiting"
}
public protocol SendLedger: AnyObject {          // the store (SyncController) or the fixture outbox
    func withdraw(_ id: OutboxAction.ID) -> SendWithdrawal
    func sendNow(_ id: OutboxAction.ID, at now: Date) -> Bool
    func withdrawRetry(_ id: OutboxAction.ID) -> SendWithdrawal   // Edit on a tried send (answer 4)
    func saveToDrafts(_ draft: Draft.ID)
}
@Observable public final class SendDesk {
    public private(set) var sends: [WaitingSend]          // what the banner, the Outbox and the quit question read
    public var line: String?                              // the line after an action (call 8)
    public func banner(at now: Date, outboxOpen: Bool) -> SendBannerContent?
    public func undo(_ id: OutboxAction.ID) -> SendOutcome
    public func edit(_ id: OutboxAction.ID) -> SendOutcome
    public func sendNow(_ id: OutboxAction.ID, at now: Date) -> SendOutcome
    public func sendAllNow(at now: Date)                  // Send Now and Quit; the iPhone rule
    public func undoSendTarget(selectedInOutbox: OutboxAction.ID?, at now: Date) -> OutboxAction.ID?
    public static func clock(_ remaining: TimeInterval) -> String
}
```

`ComposeModel.send()` reads `model.preferences.sendDelay` and calls `SyncController.send(draftID:account:delay:)`, which calls `enqueueSend`. The store gains `withdrawRetry(_:)`, one write: it deletes a `.send` in state queued whatever its attempts and gives `.withdrawn(draftID:)`; running or done gives `.started`; no row gives `.missing`. The snapshot's `waitingSends` and `stalledSends` fill `SendDesk.sends` (StoreFeed). In fixture mode the fixture outbox and its approved agent sends fill it.

- [ ] **Step 1: Write the failing tests** (`now` passed in; a fake ledger whose answers a test sets):
  - `bannerShowsTheFirstToGo`: two sends due at +28 s and +55 s. The banner shows the first, "0:28", "Re: Q1 roadmap review, to Ana Novak", "1 more waiting" (RF-S2).
  - `bannerHides`: while the Outbox is open; with no counting send; at 0:00. A stalled send is never counted in "more waiting".
  - `clockText`: 28 s gives "0:28", 27.2 s gives "0:28" (rounded up), 60 gives "1:00", 120 gives "2:00", 0.4 gives "0:01", −3 gives "0:00".
  - `undoWins`: the ledger answers `.withdrawn`. The outcome is `.backInDrafts`, the draft is queued to Drafts, no draft ID is returned to open, and the line is "Back in Drafts. Nothing was sent."
  - `undoLoses`: the ledger answers `.started`. The outcome is `.alreadySent`, nothing is queued, and the line is "“Re: Q1 roadmap review” was already sent."
  - `editWinsAndLoses`: `.editing(draftID)` when withdrawn; `.alreadySent` and no window when started (RF-S3).
  - `editOnATriedSend` (answer 4): a stalled send's Edit goes through `withdrawRetry`. It wins while the send is queued, whatever its attempts, and gives `.editing(draftID)` with no "Nothing was sent" line. While the runner is sending it, it gives the line "“Subject” is being sent." Undo is not offered for a stalled send: `undo` on one gives `.nothingWaiting` and changes nothing.
  - `editThenSendQueuesOne`: Edit, then `ComposeModel.send()` on the reopened draft. One send is queued, with the delay set now.
  - `sendRunsTheChecksAgain`: Edit, remove every recipient, Send. It is refused with "Add at least one recipient." (section 14, "Checks before sending").
  - `delayChangeKeepsWaitingTime` (RF-S7): queue at 10 s, change the preference to 120. The waiting send still says "0:10" at `t0`, and the next send counts 2:00.
  - `offShowsNoBanner`: Off queues a send due now, and `banner` is nil.
  - `undoSendTarget`: the Outbox selection when the Outbox is open, else the banner's send.
  - `approvedAgentSendWaits`: approving a fixture agent send with 30 s lists it in `sends` as counting to approval + 30 s.
  - Update `ComposeDraftTests`, which reads `pendingSend`.
- [ ] **Step 2: Run.** Package tests, `SendDeskTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** Remove `pendingSend`, `PendingSend` and the App target's `SendUndo`. The store's answers come through `SyncController`, which implements `SendLedger`; `FixtureSendLedger` works on `model.outbox`.
- [ ] **Step 4: Run** the suite, then `scripts/check.sh`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(compose): know every waiting send and decide Undo, Edit and Send now in one place`. Remove "One undo at a time" from the backlog in this commit.

## Task 6: Quitting, launch and wake, decided headless

**RF-S5**, **RF-S6**. Written to questions 2, 3 and 5.

**Files:** `Compose/SendDeskTiming.swift`, `Store/SyncController.swift` (`wakeOutboxes()`). Test: `SendDeskTimingTests.swift`.

**Interfaces:**

```swift
public enum QuitReason: Sendable { case person, logoutOrShutdown }
public enum QuitDecision: Equatable, Sendable { case quit, ask(QuitQuestion) }
public struct QuitQuestion: Equatable, Sendable {
    public let title: String     // "1 message is still waiting to be sent" / "2 messages are still waiting to be sent"
    public let detail: String    // "“Re: Q1 roadmap review” to Ana Novak sends in 0:28. If you quit now, it is sent the next time Fermata opens."
}
public enum QuitAnswer: Sendable { case sendNowAndQuit, dontQuit, quit }
extension SendDesk {
    public func quitDecision(at now: Date, reason: QuitReason) -> QuitDecision
    /// What to do after the answer; `.sendNowAndQuit` makes every waiting send due and quits once each
    /// is done or failed, or after `Self.quitWait` (10 s, question 2), whichever comes first.
    public func answer(_ answer: QuitAnswer, at now: Date) -> QuitStep   // .stay, .quitNow, .waitThenQuit(deadline: Date)
    public func readyToQuit(at now: Date) -> Bool
    public func didLaunch(at: Date)                 // marks sends overdue at launch
    public func willSleep(at: Date)
    public func didWake(at: Date)                   // marks sends that fell due while asleep
    public var notice: String?                      // "1 message was sent when Fermata reopened."
    public func dismissNotice()
}
```

- [ ] **Step 1: Write the failing tests:**
  - `noWaitingSendQuits`. `logoutNeverAsks`: `.logoutOrShutdown` gives `.quit` with a send waiting.
  - `asksWithTheMockText`: one counting send gives the mock's title and detail. Two sends give the plural, naming the first.
  - `dueButNotSentAsks` (question 3): the detail reads "…is waiting for a connection…". A stalled send alone doesn't ask.
  - `answers`: Don't Quit stays. Quit quits and leaves the row queued. Send Now and Quit makes every waiting send due and gives `.waitThenQuit(deadline: now + 10 s)`.
  - `readyToQuit` turns true when the sends are done or failed, or at the deadline (RF-S5).
  - `reopenNotice`: a send due before `didLaunch` that ends done gives "1 message was sent when Fermata reopened.". Two give "2 messages were sent when Fermata reopened." A send that fails gives no notice.
  - `wakeNotice` (RF-S6): a send due between `willSleep` and `didWake` that ends done gives "1 message was sent when your Mac woke." A send due before the sleep, or after the wake, isn't counted. The next `didLaunch` doesn't count it again.
  - `noticeStaysUntilDismissed`; `actionLineGoesAfterFourSeconds` (question 5).
- [ ] **Step 2: Run.** Package tests, `SendDeskTimingTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** The notice tracks overdue IDs and settles each one as the snapshots show it done, failed or gone. `SyncController.wakeOutboxes()` calls `engine.outboxChanged(account:)` for every account.
- [ ] **Step 4: Run** the suite, then `scripts/check.sh`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(compose): decide what quitting, launch and wake do with waiting sends`

## Task 7: Settings › Compose

Layout: `ComposeSettings.dc.html`.

**Files:** `Settings/ComposeSettings.swift`, `Settings/SettingsView.swift`, `Navigator.swift` (`SettingsPane.compose`, launch screen `compose-settings`).

- [ ] **Step 1: Write the failing tests.**
  - Navigator: `.settingsPane(.compose)` selects it; `-screen compose-settings` opens Settings on it.
  - App test: the pane's five segments carry the titles in order, and choosing one writes the preference (a `MemoryPreferenceStore` model).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Build the pane** after Appearance in the sidebar:
  - the title "Compose" and the line "What happens when you click Send.";
  - the "Send delay" label and a five-segment control: `segmentTrack` with the chosen pill white, each segment 28 high and at least 104 wide;
  - the value's line;
  - the two quiet lines about quitting and sleep;
  - while not Off, "After you click Send", with a drawn banner showing that value's time ("Sending in 0:30") and its explanation.
- [ ] **Step 4: Run** the tests, then the snapshot `compose-settings`, then `scripts/check.sh`. Compare with the mock at 1000 x 740.
- [ ] **Step 5: Commit.** `feat(settings): add the Compose pane with the send delay`

## Task 8: The banner

Layout: `MainSending.dc.html`. Uses `SendDesk.banner`, `line` and `notice`.

**Files:** `Compose/SendBanner.swift`, `Shell/KeyboardMap.swift`, `Mail/OutboxNotice.swift` (Open Draft, question 4), `Navigator.swift` (launch screen `sending`).

- [ ] **Step 1: Write the failing tests.** In the app tests, on a fixture model with the mock's waiting send:
  - Undo goes through `SendDesk` and opens no window.
  - Edit asks to open the draft's Compose window.
  - The Undo Send shortcut acts on the banner's send.
  - Open Draft in the failure notice goes through `SendDesk.edit`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Build the banner and the lines.**
  - **Banner:** centred 22 from the bottom, 44 high, radius 22, with a `control` border, a white surface and the mock's shadow. "Sending in 0:28" is semibold with tabular figures, then the subject and recipient in `secondary`. Undo and Edit are bordered buttons; Send now is filled `accent`. "1 more waiting", when shown, opens the Outbox.
  - **Line after an action:** the same capsule, text only.
  - **Reopen and wake notice:** the same capsule, with a close button.
  - A `TimelineView` ticks the clock once a second.
- [ ] **Step 4: Run** the tests, then the snapshot `sending`, then `scripts/check.sh`.
- [ ] **Step 5: Commit.** `feat(mail): show every waiting send in the banner with Undo, Edit and Send now`

## Task 9: The Outbox

Layout: `Outbox.dc.html`.

**Files:** `Mail/OutboxScreen.swift`, `Shell/MailSidebar.swift`, `Navigator.swift` (`MailboxSelection.outbox`, launch screen `outbox`), `SidebarCounts.swift`.

- [ ] **Step 1: Write the failing tests** (FermataScreens):
  - The favourite shows under Drafts only while `sends` is not empty, and its count is the number of rows.
  - The row stage text:
    - "Sends in 0:28";
    - "Waiting to send" (question 3);
    - "Sending…";
    - "Couldn't send yet. Trying again";
    - a failed send: the failure reason.
  - The header line: "1 waiting · 1 could not be sent yet".
  - The actions offered for each stage:
    - counting: Undo, Edit, Send now;
    - due: Undo, Edit;
    - stalled: Edit (question 4);
    - sending: none;
    - failed: Open Draft and Dismiss, as the notice offers.
  - When the last row goes, the Outbox stays open and reads "Nothing is waiting to be sent.".
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Build it.**
  - **List column:** rows with recipient, account chip, subject, first line and the stage chip. The selected row is filled `accent`; a stalled row's chip is `warningBackground` with `warningText`. The footer line is "Mail waits here, on this Mac, until its delay ends. Until then nothing has gone to the server."
  - **Pane:** "Sends in 0:28 from Work" and the actions; the title; "To Ana Novak" and "from Work · not sent yet"; the draft's body through the existing locked-down body view.
  - **Today rail:** as on the Mail screen.
  - The banner hides while the Outbox is open.
- [ ] **Step 4: Run** the tests, then the snapshot `outbox`, then `scripts/check.sh`.
- [ ] **Step 5: Commit.** `feat(mail): add the Outbox mailbox`

## Task 10: The quit question, logout, sleep and wake

Layout: `SendQuit.dc.html`.

**Files:** `Shell/AppDelegate.swift`, `Shell/SendQuitAlert.swift`, `FermataApp.swift` (`@NSApplicationDelegateAdaptor`; `didLaunch` at start), `Navigator.swift` (launch screen `send-quit`).

- [ ] **Step 1: Write the failing tests** (app tests, `QuitTests`):
  - The quit reason from a test Apple event maps to `QuitReason`: logout, restart and shutdown give `.logoutOrShutdown`.
  - The alert has the mock's three buttons in order, with Send Now and Quit as the default.
  - Each answer gives the `NSApplication.TerminateReply` the step asks for: Don't Quit gives `.terminateCancel`; Quit gives `.terminateNow`; Send Now and Quit gives `.terminateLater`, then a reply once `readyToQuit`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `applicationShouldTerminate` asks `SendDesk.quitDecision`.
  - For Send Now and Quit, a timer checks `readyToQuit` every 0.25 s and calls `reply(toApplicationShouldTerminate: true)`.
  - `NSWorkspace.willSleepNotification` and `didWakeNotification` call `willSleep` and `didWake`, then `wakeOutboxes()`.
- [ ] **Step 4: Run** the tests, then the snapshot `send-quit`, then `scripts/check.sh`.
- [ ] **Step 5: Commit.** `feat(app): ask before quitting with a message waiting, and send overdue mail on wake`

## Task 11: Fixtures and the snapshot set

- [ ] **Step 1: Fixtures.** `screens.json` gains the mock's two sends:
  - "Re: Q1 roadmap review" to Ana Novak from Work, 28 s left at the fixture instant, with the mock's body and slots;
  - "Re: Invoice 2026-118" to Eva Petek from Side project, stalled.

  A fixture test counts them. `-screen sending` shows only the first, as `MainSending.dc.html` does.
- [ ] **Step 2: Snapshots** from `-fixtures`: `sending`, `outbox`, `compose-settings`, `send-quit`. Put the four PNG paths in the Done-when result for the owner.
- [ ] **Step 3: Run** `scripts/check.sh`.
- [ ] **Step 4: Commit.** `test(fixtures): add the mock's Outbox sends for the send delay snapshots`. Tasks 7 to 10 may each carry their own part of this instead.

## Done-when check

- [ ] Run `scripts/check.sh`. Expected: exit 0.
- [ ] Snapshots from `-fixtures` of the banner, the Outbox, the Compose pane and the quit question, written to `/private/tmp/fermata-snapshots/`, for the owner to compare with `MainSending.dc.html`, `Outbox.dc.html`, `ComposeSettings.dc.html` and `SendQuit.dc.html`.
- [ ] **Owner, live: each delay behaves as set.** For each of 10 s, 30 s, 1 min and 2 min, send to yourself. The banner counts down from that time and the message arrives just after it ends. With Off, it goes at once, with no banner and no undo.
- [ ] **Owner, live: Undo leaves a draft and opens nothing.** Send, then Undo. No window opens, the line says "Back in Drafts. Nothing was sent.", the draft is in Drafts within seconds, and nothing arrives.
- [ ] **Owner, live: Edit reopens the message complete.** Send a reply with two attachments, a Cc, and a From account other than the default, then Edit. Compose opens with the recipients, subject, text, both attachments, From account and thread. Send it: it arrives once, in its thread, with both attachments.
- [ ] **Owner, live: Send now sends once.** Send with 2 min, then Send now, twice quickly. It arrives once, and Sent holds one copy.
- [ ] **Owner, live: quitting with a message waiting asks**, and each answer does what it says:
  - Don't Quit stays.
  - Quit quits; the message goes at the next launch with "1 message was sent when Fermata reopened.".
  - Send Now and Quit sends, then quits; the message arrives.
- [ ] **Owner, live: a message left waiting over a quit or a sleep is sent on return, with the notice.**
  - Quit with a message waiting (answer Quit) and reopen after its time.
  - Separately, send with 2 min and close the lid for three minutes.
  - Each time, the message goes on return and the notice appears.
- [ ] **Owner, live:** log out with a message waiting. Fermata doesn't stop the logout, and the message goes at the next login's launch.
- [ ] Record the outcome under "Done-when result", with a plain list of what was not verified, and why.

## Execution notes

Implemented 2026-12-03 on branch `feat/send-delay`, task by task, each reviewed in a fresh context, with fix rounds where a review found a gap. Every task passed `scripts/check.sh`.

**Commits**
- Task 1, decisions recorded: 5d15c43.
- Task 2, the delay as a preference: 8022eae.
- Tasks 3 and 4, the outbox decides and the runner sends only what it claimed: 568f205, 7049607, fix 19c6f1d.
- Plan correction (task 4's expected failure, Edit on a tried send): f2891e5.
- Task 5, `SendDesk` as the one place for Undo, Edit and Send now: a9d328d, fix 64799be.
- Task 6, quitting, launch and wake decided headless: 0b07a50, fixes 7fb2d09, 3572782.
- Task 7, Settings › Compose: 9e1bc86, fix f9dda8f.
- Task 8, the banner: 8a55c0a, fix bc0cfc2.
- Task 9, the Outbox: d256540, fix 00e7e01.
- Task 10, the quit question, logout, sleep and wake: 4b94bbe.
- Task 11, the free times in the waiting reply's fixture, and the snapshots: 7fd188d.
- Final review, the two Important fixes: "Sending…" settles when a hurried send stalls or can't start (R22), 404518d; a waiting send's draft opens from Drafts only through Edit (R23), b89d656.

**Rulings that changed behaviour or copy**
- R1, R5: the store gained the new methods first and lost `cancel` and `nextRunnable` in tasks 4 and 5, so `check.sh` passed at every commit. Tasks 3 and 4 went to one implementer.
- R3: a queued send with any try is "stalled" ("Couldn't send yet. Trying again"). The failure notice keeps its threshold of 3.
- R7: a send that leaves the waiting list without a withdrawal and without failing counts as done.
- Review of tasks 3 and 4: an interrupted claim counts as a try (spec section 14: no one can cancel a message that has begun to go), so a send cut off by a quit shows "trying again" with Edit only. The runner now wakes for a send that falls due between claim and timer.
- Task 5: Edit on a tried send withdraws the retry (`withdrawRetry`), or says "“S” is being sent." when it is running. ⌘Z targets nothing while the Outbox is open with nothing selected.
- R8 and R9: the quit question's detail says "is waiting for a connection" for a due send, and names the first waiting send then ", and N more waiting." for several.
- R10: only counting or due sends make quitting ask. A quit mid-send interrupts it, and the send is retried at launch.
- R11 and R14: a send overdue at launch, or fallen due over a sleep, is sent on return. The notice keeps one count per absence from its last dismissal, for example "1 message was sent when Fermata reopened. 1 message was sent when your Mac woke."
- R12 and R12a: an action line lasts 4 s on an injected clock. "Sending…" stays until the send settles.
- R13: the Compose pane's sample and the live banner share one drawing, `SendBannerPill`.
- R15 to R17a: "· N more waiting" opens the Outbox. Open Draft in the failure notice goes through `SendDesk.edit`. The banner, the line and the notice stack at the foot of the window, bottom up in that order, as one capsule style.
- R18, R18a, R20: fixture sends (in `sends.json`, not `screens.json`, accepted) join only the launch screens `outbox` (both), `sending` (the counting send) and `send-quit` (the counting send).
- R19: Send Now and Quit shows a small panel, "Sending 1 message…", until Fermata quits or 10 s pass.
- R21 and R21a: the quit question stays an `NSAlert`, as the approved plan says. See the owner decisions below.
- Task 11: the waiting reply's body carries the mock's three slots the way Compose writes a free-times block (one list item each, day then time, en dash).
- Merged with dark mode (2026-12-04), with every colour moved to the palette (spec section 13): the banner, line and notice's shadow (black at 14%) to `segmentShadow`, the palette's one shadow (black at 12%); the white of the banner's capsule and of Undo and Edit to `elevated`; Send now's white text and a selected Outbox row's text to `onAccent`; the stage chip on a selected row to `chipOnSelection`; the chosen send delay segment to `segmentPill`; the Outbox's sidebar icon and the quit question's glyph from `accent` to `accentText`, on `accentTint` (that pair added to `Palette.pairs`); the Outbox pane's "Me" circle stays `avatar`; the Outbox row's account swatch is drawn by `Color(account:in:)`; the quit question and its sending panel follow the theme instead of forcing light; the waiting sends' fixture drafts (`sends.json`) became `00000004-…-000000000013` and `…014`, since dark mode's fixture emails took `…011` and `…012`.

## Done-when result

Built and tested. The snapshots could not be retaken at this commit (below), and the owner's live checks are still to run.

**`scripts/check.sh`** at 7fd188d: exit 0, ends "All checks passed." (FermataCore 7 + 81, FermataScreens 203, app 128 passed, the iOS builds, acknowledgements ok).

**Snapshots** (`/private/tmp/fermata-snapshots/`, from `-fixtures`, for the owner to compare with the mock). All predate HEAD and could not be retaken (see "Snapshot environment"). Each was taken from the final code for its screen, before Task 11's change, which only adds the three slots, as a list, to the Outbox pane's reply body:
- `compose-settings-0.png`, `compose-settings-1.png`: 15:18 (Task 7, fixed at f9dda8f). Compare `ComposeSettings.dc.html`.
- `sending-0.png`: 15:39 (Task 8). Compare `MainSending.dc.html`.
- `outbox-0.png`: 15:57 (Task 9). Compare `Outbox.dc.html`. It does not show the slots.
- `outboxmin-0.png`: 16:01, the Outbox at the minimum window size.
- `send-quit-0.png`, `send-quit-1.png`: 16:22 (Task 10, 4b94bbe). Compare `SendQuit.dc.html`.

**Snapshot environment.** Since about 16:22 no command-line launch of Fermata on this Mac writes a snapshot. The app runs idle and shows no window. Both a direct launch and `open -n Fermata.app --args …` of the current build wrote nothing. Not caused by the sandbox entitlement, the snapshot folder, `-ApplePersistenceIgnoreState`, `-snapshotSize`, or the build (an older build fails the same way). While running, `lsappinfo` reports the process with no WindowServer connection (`!cgsConnection`). The screen is not locked. The cause was not found, and it is outside this worktree. Retake the four after a log out and in, or from Xcode.

**Owner's live checks** (unticked):
- [ ] Each delay (10 s, 30 s, 1 min, 2 min) counts down and the message arrives just after. Off sends at once with no banner.
- [ ] Undo leaves a draft and opens nothing, with "Back in Drafts. Nothing was sent."
- [ ] Edit reopens the message complete (two attachments, Cc, From account, thread) and it arrives once.
- [ ] Send now twice quickly sends once, and Sent holds one copy.
- [ ] Quitting with a message waiting asks, and Don't Quit, Quit and Send Now and Quit each do what they say.
- [ ] A message left waiting over a quit or a sleep is sent on return, with the notice.
- [ ] Log out with a message waiting: the logout is not stopped, and the message goes at the next login's launch.

**Not verified, and why**
- Every live check above: they need a real account and the owner's Mac.
- A real quit, log out, restart, shutdown, sleep and wake: tests drive the decisions headless. Nothing here triggered the real events, so that logout carries `kAEQuitReason` is unconfirmed.
- Store-mode rendering of the Outbox pane: snapshots and tests use fixture mode.
- The `TimelineView` ticking in store mode: not observable headless.
- ⌘Z while typing in the quick reply: not exercised.
- The snapshot shadow direction: the snapshot tool flips it. A window capture showed it right, but the PNGs may show it upside down.
- The Outbox pane with the slots: the test pins the sanitised markup, but no snapshot was taken at this commit.
- The quit question's panel look (R19), the default button colour when active, the 10 s cap offline, and quitting at the deadline mid-send.
- The snapshot environment problem above.

**Owner decisions**
- The quit question's `NSAlert` differs from the mock (R21a). On macOS 27 it stacks its three buttons (Send Now and Quit at the top, then Quit, then Don’t Quit), not the mock's row. It is 260 wide, not 460. The title is 13 pt, not 15. The detail is in the primary colour, not secondary. The icon sits about 44 from the top, not 24. Text, button titles and icon match. A custom panel would match the mock, and costs standard Return, Esc and VoiceOver behaviour.
- Copy the mocks don't draw: "· N more waiting" inline in the banner; the notice capsule ("N messages were sent when Fermata reopened."); "N failed" in the Outbox header; "(No recipient)"; "from Work · not sent yet" on a stalled send; the failed pane's header.
- After Undo or Send now in the Outbox, the pane empties and the line shows in the window foot.
- The Outbox ignores the List only layout.
- The Outbox pane shows the free times as the sent list, not as the mock's chips. Chips would need the draft's free-times data in the pane.

**Minor items deferred**

Minor findings from the task reviews, left for later. None of them lets a message go twice or go when it shouldn't. The larger ones are in `docs/plans/backlog.md`, under "From the send delay review".

- **Sending and the store**
  - `theRaceSendsOnce` doesn't record that both outcomes happened across its runs.
  - `sendWaitsTenSeconds` keeps a 50 ms real sleep.
  - Test warnings from before this work: `SMTPSessionTests:75`, `SMTPReplayServer:122`, `OutboxRunnerTests:180`, `RemoteContentStore:33`.
  - `OutboxStore.markRunning` is public only for tests.
  - `SyncController.sendNow` wakes every account's runner, because the ledger call carries no account.
- **The send desk**
  - Switching to store mode doesn't re-list the desk until the first snapshot.
  - The store feed reads failed sends' drafts on the main actor at each snapshot, and the line that wires it is untested.
  - The fixture ledger's recipients leave out Bcc; the store's include it.
  - The doc comment on `sends` overstates their order.
  - `line(at:)` and `lineSaid` use two clocks that must match. Add a comment.
  - The line's timing state is split across `SendDesk.swift` and `SendDeskTiming.swift`, and `withdrew` reaches into `timing.overdue`.
  - Three things are untested: the quit question's detail with no recipient, `didWake` without `willSleep`, and `wakeOutboxes`.
  - The tick list has no cap. Cap it at 120 s.
- **The banner and the Outbox**
  - The fixture-mode check is in two places (`SendBanner.swift`, `AppModel.swift`).
  - `applyLaunch` adds fixture sends in store mode too. Guard on `syncController == nil`.
  - The Open Draft tests repeat the button's steps rather than calling one seam.
  - The lines get no VoiceOver announcement; the mock has `role=status`.
  - The banner's `.id(ticks)` is computed from `now` in `body`, so an unrelated redraw (a sync snapshot) recreates the `TimelineView`, which may drop hover or focus. Key it the way the Outbox's `SendClock` does, and keep one of the two.
  - A selected favourite's count is secondary, where the mock uses the text colour. This is true of every favourite and predates this work.
  - A long failure reason can't be read in full anywhere in the Outbox.
  - "Select the first row" is written twice (`AppModel.swift`, `SendActions.swift`).
  - `OutboxModelTests` reads `rows[0]` and `rows[1]` unguarded, and `undoSendTarget` is now called only by tests.
  - `Theme.avatar` (#E4E4EA) is a colour name outside spec section 13's palette.
  - The Outbox re-reads drafts from the store each time its body is evaluated.
  - Going from Calendar back to Mail returns to the Outbox with a stale selection, even if its favourite has gone.
- **Compose settings**
  - The sample banner's buttons are real buttons, which take clicks and focus, where the mock draws hidden spans. It also adds a redundant `.isButton` trait.
  - The segment titles test reads the same source as the view.
  - The segments are sized to their content with a 104 minimum, not as equal columns.
  - `.white` on Send now isn't a Theme name.
- **Quit and wake**
  - In fixture mode, `didLaunch` runs after `AppModel.init`'s first list, so its comment holds only in store mode.
  - The wake test doesn't pin `didWake` before `wakeOutboxes`.
  - The quit wait's 10 s cap reads `desk.now()`, which is frozen in fixture mode. Make it a tick count in `QuitFlow`.
- **This plan**
  - Task 11's text still names `screens.json` and a different commit subject. R18 and the Execution notes are right.

