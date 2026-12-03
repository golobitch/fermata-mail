# Phase 1: Store and iCloud mail, read-only — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Real mail from the owner's iCloud account on screen, synced into a local store that works offline.

**Architecture:**
- **`FermataCore`** gains a GRDB store: schema, threading, full-text search and an observable snapshot.
- **`FermataSync`** gains the Keychain wrapper, the read half of the backend protocol, the sync engine (one worker per account), and the IMAP backend.
- **The app** observes the store and never touches the network.

The IMAP library was decided first (task 1.3, approved 2026-12-01): swift-nio-imap 0.5.0 for parsing and its client handler, with our own session on top. The tasks it shapes (1.4, 1.5, 1.9) got their steps after that approval.

**Tech Stack:** Swift 6.4, GRDB 7 (SQLite with FTS5), Security framework (Keychain), WKWebView, Swift Testing, swift-nio-imap 0.5.0 and swift-nio-transport-services 1.28.0 (task 1.3).

**Spec:** [`docs/SPEC.md`](../SPEC.md), sections 3 to 6; [`PLAN.md`](../../PLAN.md), phase 1.

**Status:** done. The plan was approved by the owner on 2026-12-01, with the answers below; task 1.3's decision was approved the same day, and the steps for 1.4, 1.5 and 1.9 were added and approved afterwards. The phase passed its Done-when and was signed off by the owner on 2026-12-01 (see "Done-when result"). Task 1.10 carries over to phase 3.

## How this plan is staged

1. **Gate 1, passed 2026-12-01.** The owner reviewed this plan, including the spike design in task 1.3, and answered its three questions (answers below).
2. **Task 1.3 runs first.** It ends in a decision record (filled in under task 1.3) that needs your approval.
3. **While you consider the decision,** I work on the tasks that do not depend on it, in this order:
   - 1.0a and 1.0b;
   - 1.1 and 1.2;
   - 1.7, then 1.6, then 1.8.
4. **Gate 2, passed 2026-12-01 (candidate A).** I write the steps for 1.4, 1.5 and 1.9 around the chosen library and bring them to you before starting them. Until then, those three tasks below list scope and proofs only.
5. **Task 1.10 is yours, any time.** It blocks phase 3, not phase 1.

## Answers from the owner (2026-12-01)

1. **Signing: the owner has an Apple developer team.** The app signs with it (automatic signing), and secrets go in the data-protection keychain. Task 1.2 makes the switch.
2. **Message bodies download in the background.** Once headers are in, text bodies download newest first; opening a message moves its body to the front. Attachments stay on the server until opened. Search therefore covers body text offline. Spec section 5 is updated. Task 1.6 schedules the downloads, and 1.4 and 1.5 decide how only the text parts are fetched.
3. **The remote-content allow list goes to phase 2,** as task 2.7 in `PLAN.md`. Phase 1 blocks remote content for every sender.

## Calls made in this plan

Open to change at review.

1. **Snooze leaves `Message` (task 1.0b).** It becomes its own Fermata-only record, keyed by account plus the RFC 5322 `Message-ID` header.
   - A resync can rebuild message rows (RF-2), and the phone will give the same message a different UUID. The header is the only key that means the same message on both devices.
   - The cheaper alternative, a `snoozeModifiedAt` field on `Message`, fails both cases.
2. **Primary keys.** Every table keeps a UUID primary key, as the phase 0 models do. The only Fermata-only table in this phase is `snooze`. The schema test holds the list, and later phases add to it.
3. **Mailbox membership is a join table** carrying the server's UID for that copy. One message can sit in several mailboxes.
   - When `UIDVALIDITY` changes, the mailbox's memberships are rebuilt and matched by `Message-ID`. Message rows and their UUIDs survive.
   - Messages without a `Message-ID` header are never merged.
4. **Threading uses headers only:** `Message-ID`, `In-Reply-To` and `References`. Two messages with the same subject but no references stay apart, because a wrong merge is worse than a split thread. Threading runs inside the store's write transaction, so a thread is never half-built. Gmail's own thread IDs take precedence in phase 3.
5. **Search ignores diacritics.** FTS5 uses `unicode61 remove_diacritics 2`, so "soca" finds "Soča".
6. **Message HTML has three locks** (task 1.8):
   - page scripts off;
   - a Content-Security-Policy that allows only `data:` images and inline styles;
   - a `WKContentRuleList` that blocks every other load.

   A non-persistent website data store is used, and link clicks open in the default browser. `cid:` inline images are not shown in phase 1.
7. **The fixture path stays.**
   - With `-fixtures`, with any `-screen` or `-snapshot` launch, and in every app test, the app runs on `FixtureSet` as in phase 0.
   - Otherwise Mail reads the store.
   - Calendar, Subscriptions, Needs approval and Agents stay on fixtures until their phases. Their account lookups fall back to the fixture accounts.
8. **The live spike is yours to run.** It signs in to iCloud with your app-specific password, which only you enter. I write the code and read its redacted report.
9. **The network entitlement waits for task 1.9.** That is the first task where the app itself syncs, so `com.apple.security.network.client` joins the app's entitlements in `project.yml` then.
10. **`MailBackend` grows in halves.** This phase declares only its read methods. `apply` and `send` join in tasks 2.2 and 2.3, under the names `PLAN.md` fixes.

## Global Constraints

- macOS 27.0; iOS 27.0 for `FermataCore` and `FermataSync`, which must build for both using only API on both. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency, in every package.
- `FermataCore` and `FermataSync` import no UI framework (no SwiftUI, AppKit, UIKit, WebKit). GRDB, Security and Foundation are fine.
- Fermata-only state uses UUID primary keys and a modified-at timestamp.
- All provider traffic goes through `FermataSync`. The App target imports no networking API for mail or calendar.
- Secrets live only in the Keychain: never in SQLite, UserDefaults, logs, error messages, fixtures or spike reports.
- Message bodies render with JavaScript disabled and remote content blocked.
- No analytics, no telemetry, no Fermata server.
- Tests run headless with `swift test` (packages) or `xcodebuild test` (app). No test touches a live account. Live checks are manual and listed per task.
- UI copy in British English.
- Commits: commitizen style, grouped by functionality, no attribution lines. Run `scripts/check.sh` before every commit that touches code.

**Commands used below:**
- **Package tests:** `TZ=America/Los_Angeles swift test --package-path Packages/<Package> --filter <Suite>`
- **App tests:** `scripts/generate-project.sh && xcodebuild test -quiet -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:FermataTests/<Suite>`

## Review Focus

Failure modes this phase implies but no `PLAN.md` proof covers. Each is pinned to a test in its task.

1. **RF1-1 First sync interrupted.** Quitting, sleep or a network drop part-way through a large mailbox. Sync resumes from the last saved batch, with no duplicates and no restart from zero. Pinned in 1.6.
2. **RF1-2 Remote loads by any route.** `img`, CSS `url()`, `@import`, `<link>`, `iframe`, video `poster`, `<meta http-equiv=refresh>` and form posts. None leaves the Mac. Pinned in 1.8.
3. **RF1-3 A message moved or copied on another device.** One message row with the right mailboxes; its snooze is kept. Pinned in 1.6.
4. **RF1-4 Search text containing FTS5 syntax.** Quotes, `AND`/`OR`/`NOT`, `-`, `*`, `:` and parentheses are searched literally and never raise an error. Pinned in 1.7.
5. **RF1-5 A database written by a newer build** (after a downgrade). Opening refuses with a clear error and leaves the file byte-for-byte unchanged. Pinned in 1.1.

`PLAN.md`'s RF-2 (cursor reset) is pinned in 1.5 and 1.6, RF-3 (sign-in expires) in 1.6, and RF-4 (hostile MIME) in 1.4.

## File Structure

```
Packages/FermataCore/
  Package.swift                      + GRDB (exact version)
  Sources/FermataCore/Models/        Snooze.swift (new); Message (no snoozedUntil); OutboxAction (labelled payload);
                                     Account (+ syncStatus); IncomingMessage.swift, MailboxChanges.swift (new)
  Sources/FermataCore/Store/         AppDatabase.swift   open, migrate, newer-schema refusal
                                     Migrations.swift    named migrations, schema
                                     Records.swift       row <-> model mapping (internal)
                                     MailStore.swift     transactional writes, reads, observation
                                     Threading.swift     header threading inside the write transaction
  Sources/FermataCore/Search/        SearchIndex.swift   FTS5 table upkeep and query building
  Sources/FermataFixtures/           FixtureSet gains snoozes; agents.json payload key renamed
  Tests/FermataCoreTests/            StoreMigrationTests, MailStoreTests, ThreadingTests, SearchIndexTests
Packages/FermataSync/
  Package.swift                      + test target; + swift-nio-imap 0.5.0, swift-nio-transport-services 1.28.0
  Sources/FermataSync/Secrets/       Keychain.swift
  Sources/FermataSync/Backends/      Backend.swift (read half of MailBackend, Remote* types, BackendError)
                                     Standards/IMAP/ (1.5: session, backend, IDLE watcher, iCloud sign-in check)
  Sources/FermataSync/MIME/          MIMEParser, HeaderParser, Charsets, TransferDecoding, HTMLSanitizer, Snippet (1.4)
  Sources/FermataSync/Engine/        SyncEngine.swift, AccountWorker.swift, Backoff.swift
  Tests/FermataSyncTests/            KeychainTests, SyncEngineTests, FakeMailBackend.swift
App/Fermata/
  Store/StoreFeed.swift              store snapshots -> AppModel, on the main actor
  Mail/MessageBodyView.swift         WKWebView wrapper with the three locks
  Mail/BodyPolicy.swift              CSP, content rule list JSON, link policy
App/FermataTests/                    MessageBodyViewTests, StoreFeedTests, MessageListModelTests (+ search, snooze)
```

---

## Task 1.3: IMAP library decision (first; output is a decision)

**What you approve:** the library `FermataSync` builds its IMAP client on, the exact version pinned, and what we write ourselves. **Time box:** two working days for steps 1 to 4. Step 5 is your live run.

### Desk research (2026-12-01)

Sources: each project's GitHub repository (README, `Package.swift`, releases, issues), Apple's iCloud Mail settings page, and two public reports of iCloud's IMAP capabilities. The URLs are at the end of this task.

| | `apple/swift-nio-imap` | `Cocoanetics/SwiftMail` | `MailCore/mailcore2` |
| --- | --- | --- | --- |
| **Licence** | Apache-2.0 | BSD-2-Clause | BSD-style |
| **Latest release** | 0.5.0, 13 Nov 2026 | 1.18.0, 21 Nov 2026 | 0.6.4, 1 Aug 2020 |
| **Activity in 2026** | 62 commits; Apple maintainers | 308 commits; one maintainer | 19 commits, none on IMAP |
| **Language mode** | Swift 6 | Swift 5 (tools 5.9) | Objective-C++ |
| **What it is** | Three layers: a parser and encoder (`NIOIMAPCore`); client and server channel handlers (`NIOIMAP`); and an async connection (`IMAPCommands`) with TLS, tagging, IDLE and auth, but no reconnection | Full client on top of swift-nio-imap: IMAP actor with IDLE and recovery, SMTP, MIME/EML parser | Full client: IMAP, SMTP, MIME |
| **TLS** | NIOSSL; `IMAPCommands` hard-codes `clientDefault` (issue #883) | NIOSSL | OpenSSL |
| **Replays a transcript without a socket** | Yes (`EmbeddedChannel`) | Yes (`EmbeddedChannel`) | No |
| **Its own statement or known risks** | README: "not yet ready for use in production". #895: a BODYSTRUCTURE over 8 KiB throws with the default buffer; the spike found the configurable buffer (#849) is in 0.5.0. #860: BYE during IDLE never reaches the client; in 0.5.0 the spike sees it arrive as an untagged `bye` status | Pins an unreleased swift-nio-imap commit for the #895 fix. QRESYNC only partly supported. No COMPRESS | Binary xcframework from 2020; no Swift 6 |

**iCloud** (`imap.mail.me.com:993`, TLS, app-specific password):
- It accepts `AUTHENTICATE PLAIN` (2022 report).
- After login it advertises `CONDSTORE ENABLE QRESYNC UIDPLUS ESEARCH ID IDLE LIST-STATUS` and others (report of July 2026).
- It does not advertise `MOVE`, `SPECIAL-USE` or `COMPRESS`. `MOVE` is reported to work anyway.
- Without `SPECIAL-USE`, mailbox roles must come from names ("Sent Messages", "Deleted Messages", "Drafts", "Junk", "Archive").
- Quirks reported in 2021 and not confirmed since:
  - `ENABLE` without an untagged `ENABLED`;
  - a QRESYNC `SELECT` returning sequence number −1;
  - `UID FETCH n:*` returning nothing.
- Connection limits and the IDLE timeout are not documented. The spike measures them.

### Options

- **A. swift-nio-imap as the protocol layer, our own session on top.**
  - We use `NIOIMAPCore` and `NIOIMAP`'s client handler in our own channel pipeline. The pipeline runs over swift-nio-transport-services (Network.framework TLS: system trust store, TLS 1.2 minimum, no BoringSSL).
  - We write the session ourselves: connect, authenticate, command and response correlation, IDLE with a watchdog, reconnection.
  - Variant: if the spike shows that `IMAPCommands` lets us choose the transport and TLS policy, we use it and write less.
- **B. SwiftMail.** It is the most complete: IMAP, SMTP and MIME in one package. Against it:
  - It builds in Swift 5 mode, so its types reach our strict code without checked `Sendable`.
  - It has one maintainer.
  - It pins an unreleased commit of the library it is built on.
  - RF-4 (hostile MIME) would then depend on a third party's parser.
- **Not spiked:**
  - **MailCore2:** no release since August 2020, an Objective-C++ binary, and no way to replay transcripts.
  - **Writing our own IMAP parser:** the parser is the hardest part, and A gives us Apple's.

**Recommendation: A, if the spike passes.** We would own the parts where the known bugs are (connection life, IDLE, reconnection, TLS policy). The hard part, parsing, stays with Apple and stays in Swift 6 mode. The cost is code we write and maintain: the session now, SMTP in phase 2 (a small protocol), and MIME in 1.4, which `PLAN.md` already planned to write. If A fails a gate below and B passes, the record says B and why.

### Gates

A candidate must pass all of these:

1. **Builds as `FermataSync` builds:** Swift 6 mode, strict concurrency, for macOS 27 and for generic iOS 27, with no warnings from our code.
2. **The replay tests (step 2) pass without a socket.**
3. **Live, against iCloud (step 5), every step succeeds:**
   - signs in;
   - lists every mailbox with non-ASCII names intact;
   - `SELECT` returns `UIDVALIDITY`, `UIDNEXT` and `HIGHESTMODSEQ`;
   - fetches headers and BODYSTRUCTURE for the newest 1,000 INBOX messages with zero parse errors;
   - `CHANGEDSINCE` picks up a flag you set on the phone;
   - IDLE reports a message you send within 60 s;
   - a dropped or timed-out IDLE is noticed and reconnected within 30 min.
4. **TLS 1.2 or later is enforced,** and the server certificate is checked against the system trust store.
5. **Permissive licence;** every transitive dependency is listed; nothing contacts any host other than the mail server.

Weighed, but not gates: how much code we must own, maintenance signals, API churn before 1.0, and fit for SMTP (2.3) and MIME (1.4).

### Steps

- [x] **Step 1: Scaffold the spike.** Done 2026-12-01 as three packages, `Spikes/IMAPSpike/Shared`, `A` and `B` (ledger rulings: SwiftMail's commit pin cannot share a graph with A's 0.5.0). As planned: `Spikes/IMAPSpike/Package.swift` (tools 6.4, macOS 27 and iOS 27, Swift 6 mode) has:
  - targets `SpikeA` and `SpikeB` (libraries, one per candidate);
  - an executable `imap-spike`;
  - a test target `IMAPSpikeTests`.

  Dependencies, each pinned exactly:
  - swift-nio-imap: 0.5.0, or the `main` commit with the #849 fix if 0.5.0 lacks it;
  - swift-nio-transport-services;
  - SwiftMail 1.18.x.

  `check.sh` does not build `Spikes/`.
- [x] **Step 2: Write the replay tests first.** Done; the transcript is Swift data in `Shared/Sources/SpikeReplay/Transcript.swift`, so literal sizes are computed. As planned: A hand-written synthetic transcript in `Tests/IMAPSpikeTests/Transcripts/session.txt` contains no real mail:
  - the greeting;
  - CAPABILITY and `AUTHENTICATE PLAIN`;
  - `SELECT INBOX (CONDSTORE)`, returning `UIDVALIDITY 1700000000`, `UIDNEXT 4242` and `HIGHESTMODSEQ 99001`;
  - a `UID FETCH` of three messages with header fields and one 12 KiB BODYSTRUCTURE;
  - `IDLE` with `* 4243 EXISTS`, then `* BYE`.

  `replaysTheSession` runs once per candidate (parameterised) and asserts:
  - the parsed UIDVALIDITY, UIDNEXT and HIGHESTMODSEQ;
  - three messages with their `Message-ID`s;
  - the 12 KiB BODYSTRUCTURE is parsed, not rejected;
  - the EXISTS is surfaced;
  - the BYE ends the session with a "server closed" error, not a hang.
- [x] **Step 3: Run it.** `swift test --package-path Spikes/IMAPSpike/A` (and `B`) Expected: FAIL (no session code yet). Both failed with "not implemented".
- [x] **Step 4: Implement the minimum.** Done; results in the decision record below. In `SpikeA`, a session over the `NIOIMAP` client handler with a swift-nio-transport-services bootstrap; first try `IMAPCommands` with an injected transport and TLS policy. In `SpikeB`, the same flow through SwiftMail's API.
  - Run the tests: record pass or fail per candidate as evidence. Do not force a pass.
  - Build `SpikeA` and `SpikeB` for generic iOS with `xcodebuild build -scheme SpikeA -destination 'generic/platform=iOS'` (and the same for `SpikeB`).
  - Count the lines of session code each candidate needed.
- [x] **Step 5: The live run (owner).** Done 2026-12-01, after a first attempt refused at sign-in (a non-app-specific password). The steps were in `Spikes/IMAPSpike/README.md`, removed with the spike (git history, commit `ee5170f`):
  1. Store the app-specific password yourself: `security add-generic-password -s com.fermata-mail.imap-spike -a <your iCloud address> -w`. It prompts for the password, which then never appears in shell history.
  2. Run `swift run --package-path Spikes/IMAPSpike/A imap-spike-a --address <address>`, and the same for `B` (`imap-spike-b`).
  3. The tool prompts you to flag a message on the phone and to send yourself a mail, then idles for up to 31 minutes.

  The tool tries the full address as the user name, then the local part. Each run writes `build/spike/<candidate>.md` (`build/` is gitignored) containing:
  - capabilities before and after login;
  - mailbox count;
  - timings for each step;
  - parse errors, with every quoted string and literal replaced by its length;
  - IDLE latency and drop behaviour.

  The report contains no password, address, subject or body. Delete the Keychain item afterwards: `security delete-generic-password -s com.fermata-mail.imap-spike`.
- [x] **Step 6: Fill in the decision record** below from the test results and both reports, and ask for your approval.
- [x] **Step 7: After approval, one commit.** It contains:
  - the record;
  - `PLAN.md`'s tech stack line updated;
  - the spec's section 9 row "IMAP library" updated;
  - `Spikes/` deleted (git keeps it).

  `git commit -m "docs(plans): record the IMAP library decision"`

### Decision record

Filled in on 2026-12-01 from the replay tests and the owner's live run against iCloud, and approved the same day (last row).

| | |
| --- | --- |
| Chosen | **A:** swift-nio-imap as the protocol layer (`NIOIMAPCore`'s parser, `NIOIMAP`'s client handler), with our own session in `FermataSync` over swift-nio-transport-services. |
| Version pinned | swift-nio-imap `exact: "0.5.0"`; swift-nio-transport-services `exact: "1.28.0"`; swift-nio `from: "2.105.0"` (resolved 2.105.2). Each upgrade is deliberate and runs the transcript suite. |
| What we write ourselves | **The session:** connect over Network.framework TLS 1.2+; AUTHENTICATE PLAIN; one tagged command at a time; IDLE restarted every 25 minutes; any DONE unanswered after 30 s treated as a dead connection; reconnection with backoff. The spike needed 297 lines for this, without reconnection. **Responses:** VANISHED handling, BYE in both forms, and mailbox roles by name. **Elsewhere:** MIME parsing (1.4, as planned) and SMTP (2.3), both on swift-nio. |
| Gate results, A | **1 passes:** Swift 6 strict; builds for macOS and generic iOS; no warnings in our code. **2 passes** through public API only: `IMAPClientHandler(maximumBufferSize:)` on a `NIOAsyncTestingChannel`. It needed a 1 MiB buffer for the transcript's 17 KiB BODYSTRUCTURE. **3 passes** (live, 2026-12-01): signed in with the full address; listed 10 mailboxes; SELECT returned its values. The newest 1,000 all came back with a Message-ID and a BODYSTRUCTURE, with 0 parse errors, in 3.8 s. CHANGEDSINCE found 3 changes. The owner's mail was reported 14 s after sending. The DONE sent at 31 minutes went unanswered; the watchdog caught it at 33 minutes and reconnected in 1.0 s. A replay test confirms A's own DONE path works, so the silence came from iCloud. **4 passes:** Network.framework TLS with a 1.2 minimum and the system trust store; the live connection succeeded. **5 passes:** Apache-2.0. The session links swift-nio, swift-nio-transport-services, swift-nio-imap and swift-collections. swift-nio-imap's manifest also resolves (but does not link) swift-nio-ssl, swift-nio-extras and swift-log for `IMAPCommands`. Nothing but the mail connection opens a socket. **Found:** in 0.5.0 a BYE during IDLE arrives as an untagged `bye` status, not `.fatal`, so the session handles both. **Size:** 297 lines of session code, with no reconnection yet. `IMAPCommands` was not usable: no transport or TLS-policy setting, and no socket-free seam. |
| Gate results, B | **1 passes:** our Swift 6 code compiles cleanly against SwiftMail, which itself builds in Swift 5 mode; macOS and generic iOS. **2 passes only through internals:** `@testable import SwiftMail`, `replaceConnectForTesting` and `replaceChannelForTesting`; there is no public seam. **3 passes, with a defect** (live): the same values, and 1,000 BODYSTRUCTUREs with 0 parse errors in 3.3 s. But only 986 of the 1,000 Message-IDs came back; A read all 1,000 from the same messages. CHANGEDSINCE found 1 change. The owner's mail was reported 10 s after sending. iCloud closed the idle connection at 32 min 19 s without BYE, and B reconnected in 1.3 s. **4 passes** by default: TLS 1.2 minimum and full verification, through swift-nio-ssl, which checks certificates with the Security framework on Apple platforms. **5: licence passes (BSD-2), maintenance counts against it.** SwiftPM refuses SwiftMail as a version requirement, because SwiftMail pins swift-nio-imap to a commit; we would pin a commit too (tag 1.18.0 is `3b09f6e`). It also brings Cocoanetics' SwiftCross shims, swift-log, and BoringSSL through swift-nio-ssl, and resolves swift-dotenv and swift-argument-parser for its command-line tools. **Size:** 84 lines of adapter. |
| iCloud as observed (capabilities, quirks, IDLE drop time, user name form) | **Sign-in:** the full address with an app-specific password, through AUTHENTICATE PLAIN. Any other password is refused with `AUTHENTICATIONFAILED`. **Capabilities before login:** `XAPPLEPUSHSERVICE IMAP4 IMAP4REV1 SASL-IR AUTH=ATOKEN AUTH=PLAIN AUTH=ATOKEN2 AUTH=XOAUTH2`. **After login:** `CONDSTORE ENABLE QRESYNC QUOTA XAPPLELITERAL NAMESPACE UIDPLUS UNSELECT SORT ESEARCH ESORT CONTEXT=SORT WITHIN SASL-IR ID IDLE X-APPLE-REMOTE-LINKS LIST-STATUS`, plus `XAPPLEPUSHSERVICE IMAP4 IMAP4REV1`; no MOVE, SPECIAL-USE or COMPRESS. **QRESYNC:** ENABLE QRESYNC answers OK with no untagged ENABLED, yet VANISHED arrives during IDLE, so QRESYNC is on. **Mailboxes:** INBOX, Sent Messages, Drafts, Deleted Messages, Junk, Archive, Notes (iCloud Notes, not mail) and three more; none has a non-ASCII name, so that decoding is untested against iCloud. **Numbers:** HIGHESTMODSEQ is around 4 × 10^14, so it needs 64 bits. **IDLE:** new mail arrives in 10 to 14 s. An idle connection goes quiet at about 30 minutes: DONE at 31 minutes is never answered, and iCloud closed one connection at 32 min 19 s without BYE. **Connection time:** TLS connect 0.46 to 1.2 s (four samples). |
| Consequences for 1.4, 1.5, 1.9 and 2.3 | **1.4:** our own MIME parser, as planned. **1.5:** `IMAPBackend` on our session, with these rules: CONDSTORE/QRESYNC incremental sync, with QRESYNC treated as on whenever it is advertised; VANISHED handled in fetches and during IDLE; mailbox roles taken from names, with "Notes" hidden; IDLE restarted every 25 minutes, and a DONE unanswered after 30 s means reconnect; Message-ID read from the raw header, not the envelope; a 1 MiB client buffer; header batches of 200 by sequence number (about 50 s for a 13,400-message inbox). **1.9:** sign in with the full address and an app-specific password, and the form explains how to make one. Authorising with the Apple Account (iCloud offers XOAUTH2) is worth a look later. **2.3:** SMTP written on swift-nio and swift-nio-transport-services, with no library. |
| Risks and how we watch them | **Pre-1.0 library:** swift-nio-imap says it is not ready for production. We pin the exact version, upgrade deliberately, and run the transcript suite on every upgrade. **Open upstream issues:** #858 (write promises, IDLE misuse) and #555 (re-entrancy). Our session sends one command at a time, and only DONE during IDLE. **Our own session layer:** each path gets a transcript test, including the live quirks above: ENABLE without ENABLED, VANISHED during IDLE, an unanswered DONE, and a close without BYE. **iCloud changing its behaviour:** the IDLE watchdog and the full resync (RF-2) cover a silent change. |
| **Approved by the owner** | golobitch, 2026-12-01 |

**Sources:**
- https://github.com/apple/swift-nio-imap (README, `Package.swift`, releases, issues #849, #858, #860, #883, #895)
- https://github.com/Cocoanetics/SwiftMail (README, `Package.swift`, releases)
- https://github.com/MailCore/mailcore2
- https://support.apple.com/en-us/102525
- https://codeberg.org/astoff/minimail/issues/6
- https://sourceforge.net/p/isync/mailman/message/37680640/
- https://developer.apple.com/forums/thread/694251

---

## Task 1.0a: Name the event payload in a queued action

**Files:**
- Modify: `Packages/FermataCore/Sources/FermataCore/Models/OutboxAction.swift`
- Modify: `Packages/FermataCore/Sources/FermataFixtures/Resources/agents.json` (the `upsertEvent` object's key `_0` becomes `event`)
- Modify: `Packages/FermataCore/Tests/FermataCoreTests/ModelCodingTests.swift`
- Modify: `App/Fermata/Approvals/ApprovalsModel.swift`, only if the compiler asks.

**Interfaces:**
- Produces: `case upsertEvent(event: EventDraft, calendarID: UUID)`

- [x] **Step 1: Write the failing test.** `upsertEventEncodesNamedKeys` encodes `OutboxAction` with `.upsertEvent(event: draft, calendarID: id)`. It asserts that the JSON object under `kind.upsertEvent` has exactly the keys `["calendarID", "event"]`, and that the value decodes back equal.
- [x] **Step 2: Run it.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataCore --filter ModelCodingTests` Expected: compile error (no `event:` label), then, once the test compiles, FAIL on the keys (`_0`).
- [x] **Step 3: Implement.** Add the label and rename the key in `agents.json`.
- [x] **Step 4: Run the FermataCore tests.** Expected: PASS. `FixtureSetTests` still counts 3 pending outbox actions.
- [x] **Step 5: Commit.** `git commit -m "fix(core): give the queued event payload a named key"`

## Task 1.0b: Snooze becomes its own Fermata-only record

**Files:**
- Create: `Packages/FermataCore/Sources/FermataCore/Models/Snooze.swift`
- Modify: `Message.swift` (remove `snoozedUntil`); `FixtureSet.swift` (`snoozes: [Snooze]`, empty in the fixtures)
- Modify: `App/Fermata/AppModel.swift` (`snoozes`, and `listRevision` bumps on change); `App/Fermata/Mail/MessageListModel.swift` (the `.snoozed` selection)
- Test: `ModelCodingTests`, `App/FermataTests/MessageListModelTests.swift`

**Interfaces:**
- Produces:

  ```swift
  public struct Snooze: Codable, Sendable, Hashable, Identifiable {
      public let id: UUID
      public var accountID: UUID
      public var messageIDHeader: String   // RFC 5322 Message-ID: the same on every device
      public var until: Date
      public var modifiedAt: Date
  }
  ```

  Also `AppModel.snoozes: [Snooze]`.

- [x] **Step 1: Write the failing tests.**
  - `snoozeRoundTrips` (Codable, all fields).
  - `snoozedSelectionListsSnoozedMessages`: add a `Snooze` for Ana's message's header in the fixture model. `MessageListModel.rows(.snoozed, …)` then holds exactly that message.
  - `snoozeForAnotherAccountDoesNotMatch`: same header, other account; no rows.
- [x] **Step 2: Run them.** Package and app test commands, suites `ModelCodingTests` and `MessageListModelTests`. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** Remove `Message.snoozedUntil` and fix each call site the compiler names.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "refactor(core): keep snoozes as their own record keyed by Message-ID"`

## Task 1.1: Database and migrations

**Files:**
- Modify: `Packages/FermataCore/Package.swift`: add `.package(url: "https://github.com/groue/GRDB.swift", exact: "<latest 7.x at task start>")`, and make `FermataCore` depend on product `GRDB`. Commit `Package.resolved`.
- Modify: `Account.swift`: add `syncStatus: SyncStatus` (default `.ok`), with `enum SyncStatus: Codable, Sendable, Hashable { case ok, needsSignIn, failing(reason: String) }`.
- Create: `Store/AppDatabase.swift`, `Store/Migrations.swift`, `Store/Records.swift`, `Store/MailStore.swift`, `Models/IncomingMessage.swift`, `Models/MailboxChanges.swift`.
- Test: `Packages/FermataCore/Tests/FermataCoreTests/StoreMigrationTests.swift`, `MailStoreTests.swift`.

**Schema** (migration `"v1"`, snake_case columns, UUIDs as GRDB's default 16-byte blobs, dates as GRDB's default):

| Table | Columns | Notes |
| --- | --- | --- |
| `account` | `id` PK, `provider`, `service_name`, `display_name`, `address`, `color_hex`, `syncs_mail`, `syncs_calendar`, `agent_read` (default 0), `agent_queue` (default 0), `last_synced_at`, `sync_status` (JSON) | |
| `mailbox` | `id` PK, `account_id` → account ON DELETE CASCADE, `name`, `role`, `provider_id`, `unread_count` | unique (`account_id`, `provider_id`) |
| `thread` | `id` PK, `account_id` → account CASCADE, `provider_id`, `subject`, `last_message_at` | |
| `message` | `id` PK, `account_id` → account CASCADE, `thread_id` → thread, `provider_id`, `message_id_header` (NULL when the mail has none), `from_address` (JSON), `to_addresses` (JSON), `cc_addresses` (JSON), `subject`, `snippet`, `date`, `is_read`, `is_flagged`, `list_unsubscribe`, `list_unsubscribe_post`, `list_id`, `authentication` | indexes: `date`; `thread_id`; (`account_id`, `message_id_header`) |
| `message_mailbox` | `message_id` → message CASCADE, `mailbox_id` → mailbox CASCADE, `remote_uid` TEXT, `resync_generation` INTEGER | PK (`message_id`, `mailbox_id`); unique (`mailbox_id`, `remote_uid`) |
| `message_reference` | `message_id` → message CASCADE, `header` | for threading; index on `header` |
| `message_body` | `id` PK, `message_id` → message CASCADE UNIQUE, `plain_text`, `sanitized_html` | |
| `attachment` | `id` PK, `message_id` → message CASCADE, `filename`, `mime_type`, `byte_count`, `local_path` | |
| `sync_state` | `id` PK, `account_id` → account CASCADE, `mailbox_id` → mailbox CASCADE, `calendar_id`, `cursor`, `resync_generation`, `updated_at` | unique (`account_id`, `mailbox_id`) |
| `snooze` | `id` PK, `account_id` → account CASCADE, `message_id_header`, `until`, `modified_at` | Fermata-only; unique (`account_id`, `message_id_header`); no foreign key to `message`, so it outlives a resync |

**Interfaces:**
- Produces, for 1.6, 1.7, 1.8 and 1.9:

  ```swift
  public final class AppDatabase: Sendable {
      public enum OpenError: Error, Equatable { case newerSchema(unknownMigrations: [String]) }
      public static func open(at url: URL) throws -> AppDatabase      // DatabasePool, WAL, migrates forward
      public static func inMemory() throws -> AppDatabase              // DatabaseQueue, for tests
      public static let fermataOnlyTables: [String]                    // ["snooze"]; later phases append
  }

  public struct MailStore: Sendable {
      public init(_ database: AppDatabase)
      public func save(_ account: Account) throws
      public func deleteAccount(_ id: Account.ID) throws               // cascades; snoozes too
      public func setSyncStatus(_ status: Account.SyncStatus, for id: Account.ID) throws
      public func saveMailboxes(_ mailboxes: [Mailbox], for account: Account.ID) throws // replaces the list; matched by provider_id, so UUIDs stay
      public func apply(_ changes: MailboxChanges) throws              // one transaction; in 1.1 each new message gets its own thread
      public func saveBody(_ body: MessageBody, attachments: [Attachment] = [], snippet: String? = nil) throws   // a snippet replaces the message's
      public func save(_ snooze: Snooze) throws
      public func syncState(account: Account.ID, mailbox: Mailbox.ID) throws -> SyncState?
      public func snapshot() throws -> MailSnapshot
      public func snapshots() -> AsyncThrowingStream<MailSnapshot, Error> // coalesced; at most one per 250 ms
  }

  public struct MailSnapshot: Sendable, Equatable {
      public var accounts: [Account]; public var mailboxes: [Mailbox]; public var threads: [MailThread]
      public var messages: [Message]; public var bodies: [MessageBody]; public var attachments: [Attachment]
      public var snoozes: [Snooze]
  }
  ```

  `MailSnapshot.bodies` holds only bodies already fetched. The write types, whose rules 1.6 completes:

  ```swift
  public struct IncomingMessage: Sendable, Hashable {
      public var remoteUID: String                 // this copy's RemoteMessage.ID raw value; the engine hands it back to fetchBody
      public var messageIDHeader: String?
      public var inReplyTo: String?
      public var references: [String]
      public var providerThreadID: String?         // Gmail, phase 3; nil for IMAP
      public var from: EmailAddress; public var to: [EmailAddress]; public var cc: [EmailAddress]
      public var subject: String; public var snippet: String; public var date: Date
      public var isRead: Bool; public var isFlagged: Bool
      public var listUnsubscribe: String?; public var listUnsubscribePost: String?; public var listID: String?
      public var authentication: Message.AuthenticationResult?
  }
  public struct MailboxChanges: Sendable {
      public var accountID: Account.ID
      public var mailboxID: Mailbox.ID
      public var upserted: [IncomingMessage]
      public var removedRemoteUIDs: [String]
      public var cursor: String                    // saved in the same transaction (RF1-1)
      public var resyncGeneration: Int?            // set during a full resync: memberships written carry it
      public var finishesResync: Bool              // drops this mailbox's memberships with an older generation
  }
  ```

- [x] **Step 1: Write the failing tests.** In `StoreMigrationTests`:
  - `migratesFromEmpty`: every table above exists.
  - `migratingTwiceIsANoOp`.
  - `fermataOnlyTablesHaveUUIDKeyAndModifiedAt`: from `PRAGMA table_info`, each of `AppDatabase.fermataOnlyTables` has `id` as its only primary key column and a NOT NULL `modified_at`.
  - `everyEntityTableHasAUUIDKey`: all tables except `message_mailbox` and `message_reference`.
  - **RF1-5** `refusesADatabaseFromANewerBuild`: write a file database, insert `"v99"` into `grdb_migrations`, close it, and hash the file. `AppDatabase.open(at:)` throws `.newerSchema(unknownMigrations: ["v99"])`, and the file's hash is unchanged.

  In `MailStoreTests`, `roundTripsOneRowPerTable`: save a fixture account and mailbox, `apply` one `IncomingMessage` with two recipients, then save a body, an attachment and a snooze. `snapshot()` returns each with the same field values, the message in that mailbox and in a new thread, and the sync state holding the batch's cursor.

  `deletingAnAccountRemovesEverythingItOwns`: no rows remain in any table for it.
- [x] **Step 2: Run them.** Package test command, suites `StoreMigrationTests` and `MailStoreTests`. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** For `apply(_:)`, write only what the round trip needs; 1.6 drives the rest. Check the newer-schema case before migrating: compare `try migrator.appliedIdentifiers(db)` with the known list, inside a read.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0, including the iOS build of `FermataCore` with GRDB.
- [x] **Step 5: Commit.** `git commit -m "feat(store): add the GRDB database, schema and mail store"`

## Task 1.2: Keychain wrapper

**Files:**
- Modify: `Packages/FermataSync/Package.swift` (add the test target `FermataSyncTests`).
- Create: `Packages/FermataSync/Sources/FermataSync/Secrets/Keychain.swift`, `Tests/FermataSyncTests/KeychainTests.swift`.
- Delete: `Sources/FermataSync/FermataSync.swift` (the placeholder), if nothing else remains in it.
- Modify: `App/project.yml`, so the app signs with the owner's team:
  - `DEVELOPMENT_TEAM`, `CODE_SIGN_STYLE: Automatic` and `CODE_SIGN_IDENTITY: Apple Development`, replacing `-`;
  - the entitlement `keychain-access-groups: [$(AppIdentifierPrefix)com.fermata-mail.Fermata]`, which the data-protection keychain needs.

  The team ID is read from your Apple Development certificate. It is not a secret, but I confirm it with you before committing it.
- Modify: `scripts/check.sh`: pass `-allowProvisioningUpdates` to `xcodebuild` if the development profile has to be created.
- Test: `App/FermataTests/AppKeychainTests.swift`.

**Interfaces:**
- Produces:

  ```swift
  public struct Keychain: Sendable {
      public enum Kind: String, Sendable { case appPassword, refreshToken }
      public enum Store: Sendable { case dataProtection, fileBased }   // the app: .dataProtection; package tests: .fileBased
      public struct Failure: Error, Equatable { public let status: OSStatus }   // never carries the secret
      public init(service: String = "com.fermata-mail.Fermata", store: Store)
      public func set(_ secret: String, account: Account.ID, kind: Kind) throws
      public func get(account: Account.ID, kind: Kind) throws -> String?
      public func delete(account: Account.ID, kind: Kind) throws       // no error when absent
  }
  ```

  Each item is a generic password: service `"<service>.<kind>"`, account the account's UUID string, accessible after first unlock, not synchronised.

- [x] **Step 1: Write the failing tests.** Each test uses `Keychain(service: "com.fermata-mail.tests.\(UUID())", store: .fileBased)` and deletes its items in `defer`.
  - `setThenGetReturnsTheSecret`
  - `setTwiceReplaces`
  - `getMissingIsNil`
  - `deleteMissingDoesNotThrow`
  - `accountsAndKindsAreSeparate`
  - `failureDescriptionNeverContainsTheSecret`: `set` through `store: .dataProtection` fails in an unsigned test process (`errSecMissingEntitlement`). The test asserts that it threw, and that `String(describing:)` of the error does not contain the secret.

  In the signed app's test host, `appUsesTheDataProtectionKeychain`: `set`, `get` and `delete` round-trip through `store: .dataProtection` with a test service name.
- [x] **Step 2: Run them.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataSync --filter KeychainTests`, and the app test command for `AppKeychainTests`. Expected: compile errors, then FAIL. The app test fails with `errSecMissingEntitlement` until the signing change lands.
- [x] **Step 3: Implement** with `SecItemAdd` / `SecItemUpdate` / `SecItemCopyMatching` / `SecItemDelete`. `.dataProtection` sets `kSecUseDataProtectionKeychain`. Make the `project.yml` signing change, then regenerate.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0. It now runs `FermataSync` tests and builds it for iOS.
- [x] **Step 5: Commit in two parts.** `git commit -m "build(app): sign with the developer team for the data-protection keychain"` for `project.yml` and `check.sh`, then `git commit -m "feat(sync): add the Keychain wrapper for account secrets"`.

## Task 1.7: Search

**Files:**
- Create: `Packages/FermataCore/Sources/FermataCore/Search/SearchIndex.swift`
- Modify: `Migrations.swift` (migration `"v1-search"`: FTS5 table `message_search(message_id UNINDEXED, subject, sender, body)`, tokenizer `unicode61 remove_diacritics 2`); `MailStore.swift` (keep the index current in `apply` and `saveBody`, and drop a message's entry when the message goes).
- Test: `Packages/FermataCore/Tests/FermataCoreTests/SearchIndexTests.swift`

**Interfaces:**
- Produces: `MailStore.search(_ text: String, limit: Int = 200) throws -> [Message.ID]`, ordered by `bm25`, then newest first.
- Query building:
  - split the input on whitespace;
  - wrap every token in double quotes, doubling any quote inside it;
  - add `*` after the last token;
  - join with spaces, which FTS5 reads as AND.

- [x] **Step 1: Write the failing tests.** All on `AppDatabase.inMemory()` with a few saved messages:
  - `findsBySubjectWord`
  - `findsBySenderNameAndAddress`
  - `findsBodyWordsOnceTheBodyIsSaved`
  - `ignoresDiacritics`: "soca" finds "Soča", and "Soča" finds "Soca".
  - `matchesAPrefixOfTheLastWord`: "roadm" finds "roadmap".
  - `blankQueryFindsNothing`
  - `removedMessageLeavesTheIndex`
  - **RF1-4** `queryOperatorsAreTakenLiterally`, parameterised over `"`, `AND`, `OR x`, `NOT x`, `a-b`, `*`, `(x`, `subject:x`, `"unclosed`: none throws.
- [x] **Step 2: Run them.** Expected: compile error, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(store): add full-text search over subject, sender and body"`

## Task 1.6: Sync engine, read side

**Files:**
- Create in `FermataCore`: `Store/Threading.swift` and `Tests/FermataCoreTests/ThreadingTests.swift`. `MailStore.apply` gains the full semantics.
- Create in `FermataSync`: `Backends/Backend.swift`, `Engine/SyncEngine.swift`, `Engine/AccountWorker.swift`, `Engine/Backoff.swift`, `Tests/FermataSyncTests/FakeMailBackend.swift` and `SyncEngineTests.swift`.

**Interfaces:**
- Consumes: `MailStore`, `AppDatabase`, `IncomingMessage`, `MailboxChanges` (1.1); `Keychain` is not used here (1.9 wires it).
- Produces in `FermataCore`: the full semantics of `MailStore.apply(_:)` for the types 1.1 defined, and the queue of bodies still to download:

  ```swift
  public struct BodyRequest: Sendable, Hashable { public var messageID: Message.ID; public var remoteUID: String }
  extension MailStore {
      public func bodyQueue(account: Account.ID, limit: Int) throws -> [BodyRequest]   // messages without a body, newest first
  }
  ```

  `apply` rules, all in one transaction:
  - An upsert whose account already holds its `Message-ID` header reuses that message row and adds or updates the membership. Without a header, the message is matched only by (`mailbox`, `remoteUID`).
  - A message left with no memberships is deleted. Snoozes are not touched.
  - Threading runs as in call 4.
- Produces in `FermataSync`, with the read half of `PLAN.md`'s `MailBackend`:

  ```swift
  public struct RemoteMailbox: Sendable, Hashable, Identifiable {
      public struct ID: Sendable, Hashable, Codable { public var rawValue: String }
      public var id: ID; public var name: String; public var role: Mailbox.Role?
  }
  public struct SyncCursor: Sendable, Hashable, Codable { public var rawValue: String }   // opaque to the engine
  public struct MailChangeSet: Sendable {
      public var upserted: [IncomingMessage]; public var removedRemoteUIDs: [String]
      public var cursor: SyncCursor; public var hasMore: Bool                            // batches resume (RF1-1)
  }
  public struct RemoteMessage { public struct ID: Sendable, Hashable, Codable { public var rawValue: String } }
  public struct RawMessage: Sendable { public var bytes: Data; public var omittedAttachments: [ParsedAttachment] = [] }
  public enum BackendError: Error { case needsSignIn, cursorInvalid, rateLimited(retryAfter: Duration),
                                    transient(underlying: any Error), permanent(underlying: any Error) }
  public protocol MailBackend: Sendable {
      var accountID: Account.ID { get }
      func listMailboxes() async throws -> [RemoteMailbox]
      func fetchChanges(in mailbox: RemoteMailbox.ID, since cursor: SyncCursor?) async throws -> MailChangeSet
      func fetchBody(of message: RemoteMessage.ID) async throws -> RawMessage
  }
  public struct ParsedAttachment: Sendable, Hashable { public var filename: String; public var mimeType: String; public var byteCount: Int }
  public struct ParsedBody: Sendable, Hashable {
      public var plainText: String?; public var sanitizedHTML: String?; public var snippet: String
      public var attachments: [ParsedAttachment]
  }
  public typealias BodyParser = @Sendable (RawMessage) -> ParsedBody   // never throws: 1.4 returns a fallback body (RF-4)
  public actor SyncEngine {
      public init(store: MailStore, backend: @escaping @Sendable (Account) -> (any MailBackend)?,
                  parseBody: @escaping BodyParser,
                  clock: any Clock<Duration> = ContinuousClock(), pollInterval: Duration = .seconds(300))
      public func start() async                        // one AccountWorker per account that syncs mail
      public func stop() async
      public func syncNow(account: Account.ID) async   // IDLE (1.5) and the menu command call this
      public func resync(mailbox: Mailbox.ID) async    // drops the cursor; next pass is a full resync (1.9)
      public func loadBody(of message: Message.ID) async  // moves that body to the front of the queue (1.9)
  }
  ```

  Engine rules:
  - **`needsSignIn`:** sets the account to `.needsSignIn`, stops that worker and keeps its data (RF-3).
  - **`transient`:** backoff of 1, 2, 4 … s, capped at 5 min on the injected clock. The status stays `.ok`.
  - **`rateLimited`:** waits `retryAfter`.
  - **`cursorInvalid`:** starts a full resync of that mailbox with a new generation (RF-2).
  - **`permanent`:** sets `.failing(reason:)` and moves on to the next mailbox.
  - **Bodies:** after each header pass, the worker downloads bodies from `bodyQueue` in batches of 25, newest first, parses each with `parseBody`, and saves it with its attachments' metadata and snippet. A due header pass or a `loadBody` request is taken between batches. A `permanent` error on one body skips that message until the next launch; a `transient` one backs off as above.

- [x] **Step 1: Write the failing threading tests** (`ThreadingTests`, `FermataCore`, on an in-memory store):
  - `replyJoinsItsParentsThread`
  - `childArrivingBeforeParentStillJoins`
  - `aMessageThatBridgesTwoThreadsMergesThem`: into the oldest.
  - `sameSubjectWithoutReferencesStaysApart`
  - `threadsNeverCrossAccounts`
  - `threadKeepsRootSubjectAndLatestDate`
- [x] **Step 2: Run them.** Expected: compile errors, then FAIL.
- [x] **Step 3: Implement** `Threading.swift` and `apply`'s membership and threading rules.
- [x] **Step 4: Run them.** Expected: PASS.
- [x] **Step 5: Write the failing engine tests.** `SyncEngineTests` uses a scripted `FakeMailBackend` (per-call results, including thrown errors), a test clock and an in-memory store.
  - `firstSyncReachesAKnownStoreState`: two mailboxes, three batches each.
  - **RF1-1** `interruptedFirstSyncResumesWithoutDuplicates`: a transient failure after batch 2. The next pass asks for batch 3 with batch 2's cursor, and the final count is exact.
  - **RF-3** `needsSignInKeepsDataAndOtherAccountsSync`
  - `transientErrorsBackOffWithoutNeedingSignIn`: retries at 1 s, then 2 s, on the test clock.
  - **RF-2** `cursorResetRebuildsTheMailboxKeepingRowsAndSnoozes`: same `Message-ID`s and new UIDs. Message UUIDs are unchanged, a message gone from the server is gone, and the snooze remains.
  - **RF1-3** `messageMovedElsewhereKeepsItsRow`: removed from INBOX, present in Archive with a new UID. One row, membership `[Archive]`.
  - **RF1-3** `copyInTwoMailboxesIsOneMessage`
  - `messagesWithoutMessageIDStayDistinct`
  - `resyncMailboxStartsAFullPass`
  - `bodiesDownloadNewestFirstAfterHeaders`
  - `bodyDownloadResumesWhereItStopped`
  - `requestedBodyGoesFirst`
  - `aBodyThatFailsDoesNotStopTheRest`
- [x] **Step 6: Run them.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataSync --filter SyncEngineTests` Expected: compile errors, then FAIL.
- [x] **Step 7: Implement** `SyncEngine`, `AccountWorker` and `Backoff`.
- [x] **Step 8: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 9: Commit in two parts.** `git commit -m "feat(store): thread mail by headers and rebuild mailboxes on resync"` for the `FermataCore` part, then `git commit -m "feat(sync): add the read-side sync engine with one worker per account"`.

## Task 1.8: Wire the Mail screen to the store

**Files:**
- Create: `App/Fermata/Store/StoreFeed.swift`, `App/Fermata/Mail/MessageBodyView.swift`, `App/Fermata/Mail/BodyPolicy.swift`.
- Modify:
  - `AppModel.swift`: `apply(_ snapshot: MailSnapshot)` replaces accounts, mailboxes, threads, messages, bodies, attachments and snoozes. Fixture events, calendars, suggestions, subscriptions, outbox and agents stay. `account(_:)` falls back to the fixture accounts.
  - `FermataApp.swift`:
    - With `-fixtures`, `-screen` or `-snapshot`, the app runs as in phase 0.
    - Otherwise it opens `AppDatabase` at `Application Support/Fermata/fermata.sqlite` in the container and starts a `StoreFeed`.
    - If the database is newer than the build (RF1-5), an alert says "This copy of Fermata is older than your mail database. Install the newer version to open it." and the app quits without touching the file.
  - `LaunchOptions.swift`: add `-fixtures`.
  - `ReadingPane.swift`: `MessageBodyView` when the body has sanitised HTML, the phase 0 paragraphs otherwise, and "Loading…" while the body is missing. Opening a message without a body calls `AppModel.requestBody(_ id: Message.ID)`, a no-op closure until 1.9 connects it to the engine.
  - `MessageListColumn.swift` and `MessageListModel.swift`: the search field filters by `MailStore.search`. A new parameter, `matching: Set<Message.ID>?`, is `nil` when the field is empty.
- Test: `App/FermataTests/MessageBodyViewTests.swift`, `StoreFeedTests.swift`, `MessageListModelTests.swift`.

**Interfaces:**
- Consumes: `MailStore.snapshots()`, `MailStore.search(_:limit:)`, `MailSnapshot` (1.1, 1.7).
- Produces:
  - `MessageBodyView(html: String, openLink: @escaping (URL) -> Void)`.
  - `BodyPolicy.contentSecurityPolicy`: `"default-src 'none'; img-src data:; style-src 'unsafe-inline'"`, injected as the first element of `<head>`.
  - `BodyPolicy.ruleListJSON`: block every URL, then allow `^data:` and `^about:blank$`.
  - `BodyPolicy.decide(url: URL, isLinkActivation: Bool, isInitialLoad: Bool) -> Decision`: `.allow` for the initial `about:blank` load only; `.openExternally(url)` for link activation of `http`, `https` and `mailto`; `.cancel` for everything else.

  The web view uses `WKWebsiteDataStore.nonPersistent()`, `allowsContentJavaScript = false`, and no JavaScript bridge.

- [x] **Step 1: Write the failing tests.**

  `MessageBodyViewTests`, on an offscreen web view. Every remote URL in these tests uses a scheme `fermata-probe:` served by a `WKURLSchemeHandler` that counts requests; since the policy allows only `data:`, it stands for any remote host.
  - `pageScriptsDoNotRun`: `<script>document.title='ran'</script>`. The title read with `evaluateJavaScript` in `.defaultClient` is not "ran".
  - **RF1-2** `noRemoteLoadByAnyRoute`: one page with `img src`, CSS `background:url()`, `@import`, `<link rel=stylesheet>`, `<iframe>`, `<video poster>`, `<meta http-equiv=refresh>` and a self-submitting `<form>`. The counting handler records 0 requests after load plus 1 s.
  - `dataImagesStillShow`: `naturalWidth > 0`.
  - `linkActivationOpensExternally`: `BodyPolicy.decide` returns `.openExternally` for a clicked https link and `.cancel` for a non-user navigation.

  `StoreFeedTests`:
  - `snapshotReplacesMailButKeepsFixtureCalendars`
  - `snoozesArriveWithTheSnapshot`

  `MessageListModelTests`:
  - `searchMatchesNarrowTheList`
  - `emptySearchShowsEverything`
- [x] **Step 2: Run them.** App test command, the three suites. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0, with the boundary check confirming that `App/Fermata` still imports no networking API.
- [ ] **Step 5: Manual check.** Launch without arguments: Mail shows an empty store with "No message selected", and Calendar still shows fixture data. Launch with `-screen mail`: the phase 0 screen, unchanged (compare with a `-snapshot`).
  **Partly done.** The `-screen mail` half was checked at sign-off, once snapshots could be read again (see "Execution notes"). It shows the phase 0 Mail screen on fixture data; it was looked over, not compared pixel by pixel with a phase 0 snapshot. The empty-store half was never run. During the task the executor couldn't read the app's snapshots, and by sign-off the store held the owner's account, so the owner's live run checked store mode instead.
- [x] **Step 6: Commit in two parts.** `git commit -m "feat(mail): render message bodies with scripts and remote content blocked"` for the body view and policy, then `git commit -m "feat(mail): show mail from the local store"`.

---

## Tasks shaped by the decision

Steps written on 2026-12-01, after the owner approved candidate A. They start from the spike's session and replay server, which git keeps: `git show ee5170f:Spikes/IMAPSpike/A/Sources/SpikeA/IMAPSessionA.swift`, and `Spikes/IMAPSpike/Shared/Sources/SpikeReplay/` in the same commit.

### Task 1.4: MIME parsing

**Files:**
- Create `Packages/FermataSync/Sources/FermataSync/MIME/`:
  - `MIMEParser.swift` (the entry point);
  - `HeaderParser.swift` (unfolding, RFC 2047 encoded words, RFC 2231 parameters, address lists, dates);
  - `Charsets.swift` (IANA name to encoding through `CFStringConvertIANACharSetNameToEncoding`; an unknown charset decodes as UTF-8, lossily);
  - `TransferDecoding.swift` (base64, quoted-printable, 7bit, 8bit, binary);
  - `HTMLSanitizer.swift`, `Snippet.swift`.
- Create tests: `Tests/FermataSyncTests/MIMEParserTests.swift`, `HeaderParserTests.swift`, `HTMLSanitizerTests.swift`, with synthetic fixtures in `Tests/FermataSyncTests/Fixtures/mime/*.eml` (no real mail; Slovenian text for the charset cases).
- Modify `Package.swift`: the test target copies `Fixtures`.

**Call:** MIME sits in `FermataSync/MIME/`, not under `Backends/Standards/`, because both backends parse raw messages (Gmail returns RFC 822 in phase 3).

**Interfaces:**
- Consumes: `RawMessage`, `ParsedBody`, `ParsedAttachment` and `BodyParser` (1.6). `RawMessage` gains `omittedAttachments: [ParsedAttachment]`: parts the backend left on the server, described from BODYSTRUCTURE. The parser appends them to `ParsedBody.attachments`.
- Produces:

  ```swift
  public enum MIMEParser {
      public static func parse(_ raw: RawMessage) -> ParsedBody        // a BodyParser: never throws, never hangs
  }
  public struct ParsedHeaders: Sendable, Equatable {
      public var from: EmailAddress?; public var to: [EmailAddress]; public var cc: [EmailAddress]
      public var subject: String; public var date: Date?
      public var messageID: String?; public var inReplyTo: String?; public var references: [String]
      public var listUnsubscribe: String?; public var listUnsubscribePost: String?; public var listID: String?
      public var authentication: Message.AuthenticationResult?
  }
  public enum HeaderParser { public static func parse(_ header: Data) -> ParsedHeaders }   // 1.5 parses fetched header fields
  public enum HTMLSanitizer { public static func sanitize(_ html: String) -> String }
  ```

**Rules:**
- **Plain text:** the first `text/plain`, or text derived from the HTML (tags stripped, entities decoded).
- **Sanitised HTML:** the first `text/html`, sanitised.
- **Attachments:** a leaf counts as an attachment when it has `Content-Disposition: attachment`, a filename, or a type that isn't text. Its byte count comes from the encoded length, and its body is never decoded, so memory stays bounded.
- **Depth:** parsing stops at 20 levels of nested multiparts.
- **Fallback:** a message with nothing readable gets the plain text "Fermata couldn't read this message." (RF-4).
- **Authentication result** (spec section 7), from the top-most `Authentication-Results` header:
  - `dmarc=pass` gives pass;
  - `dmarc=fail`, or both `spf=fail` and `dkim=fail`, gives fail;
  - anything else gives no result;
  - no header gives `nil`.
- **Snippet:** the first 200 characters of the plain text, with whitespace collapsed, quoted (`>`) lines skipped, and everything after a `-- ` signature line dropped.
- **Sanitiser removes:**
  - `script` (with its content), `iframe`, `object`, `embed`, `link`, `base`, and `meta http-equiv`;
  - every `on…` attribute;
  - `javascript:` and `vbscript:` URLs;
  - `form` (its text stays).
- **Sanitiser keeps:** inline styles and remote `src` and `href`. The viewer (1.8) blocks every load, and the allow list (2.7) may later allow images.

- [x] **Step 1: Write the failing tests.**

  `HeaderParserTests`:
  - `unfoldsFoldedHeaders`
  - `decodesEncodedWords`: `=?UTF-8?B?…?=` and `=?ISO-8859-2?Q?…?=` both give "Šola".
  - `parsesAddressLists`: quoted names, groups, an address with no name.
  - `readsTheFourListHeaders`
  - `readsReferencesInOrder`
  - `authenticationResults`, parameterised: pass, fail, no result, missing.
  - `parsesDates`: with and without a weekday, and obsolete zone names; `nil` for garbage.

  `MIMEParserTests`:
  - `plainUTF8`
  - `quotedPrintableLatin2`
  - `htmlOnlyDerivesPlainText`
  - `alternativeKeepsBoth`
  - `attachmentWithRFC2231FilenameIsListed`: "Poročilo.pdf".
  - `crlfAndLFBodiesReadAlike`
  - `snippetSkipsQuotesAndSignature`
  - `omittedAttachmentsAreListed`
  - **RF-4** `unknownCharsetFallsBackToUTF8`
  - **RF-4** `missingBoundaryReadsAsText`
  - **RF-4** `fiftyMegabyteAttachmentIsListedNotDecoded`: the message is generated in the test. Parsing takes under 2 s, and the byte count is within 1 % of 50 MB.
  - **RF-4** `thirtyLevelsOfNestingStopAtTwenty`: a fallback body, no crash.
  - **RF-4** `garbageNeverCrashes`, parameterised: empty input, headers only, binary bytes, a lone boundary.

  `HTMLSanitizerTests`:
  - `removesScriptsAndTheirContent`
  - `removesEventAttributes`: `onload`, `OnClick`.
  - `removesJavascriptURLs`
  - `removesMetaRefreshAndBase`
  - `removesFramesObjectsEmbedsAndLinks`
  - `dropsFormsButKeepsTheirText`
  - `keepsInlineStylesAndRemoteImages`
  - `survivesUnclosedTagsAndComments`
- [x] **Step 2: Run them.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataSync --filter "MIMEParserTests|HeaderParserTests|HTMLSanitizerTests"` Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit in two parts.** `git commit -m "feat(sync): parse MIME messages with fallbacks for broken mail"`, then `git commit -m "feat(sync): sanitise message HTML"`.

### Task 1.5: `IMAPBackend` read path

**Files:**
- Modify `Packages/FermataSync/Package.swift`:
  - add swift-nio-imap `exact: "0.5.0"`, swift-nio-transport-services `exact: "1.28.0"` and swift-nio `from: "2.105.0"`;
  - `FermataSync` depends on `NIOIMAP`, `NIOCore`, `NIOConcurrencyHelpers` and `NIOTransportServices`;
  - the test target depends on `NIOEmbedded`.
- Create `Sources/FermataSync/Backends/Standards/IMAP/`:
  - `IMAPSession.swift`: from the spike, with timeouts on an injected clock;
  - `IMAPConnector.swift`, `IMAPBackend.swift`, `IMAPCursor.swift`, `IMAPMessageRef.swift`;
  - `MailboxRoles.swift`, `IMAPIdleWatcher.swift`, `IMAPErrors.swift`.
- Create `Tests/FermataSyncTests/IMAP/`:
  - `ReplayServer.swift`: from the spike;
  - `ManualClock.swift`;
  - `Transcripts.swift`: synthetic, shaped like iCloud's responses in the spike;
  - `IMAPBackendTests.swift`, `IMAPIdleWatcherTests.swift`.
- Modify `Engine/AccountWorker.swift` (1.6): when the backend also conforms to `MailPushing`, the worker runs a pass for each change it yields.

**Interfaces:**
- Consumes: `MailBackend`, `RemoteMailbox`, `SyncCursor`, `MailChangeSet`, `RawMessage`, `BackendError` (1.6); `HeaderParser` (1.4).
- Produces:

  ```swift
  public struct IMAPServerSettings: Sendable, Equatable {
      public var host: String; public var port: Int; public var user: String
      public static func iCloud(address: String) -> IMAPServerSettings   // imap.mail.me.com:993, user = the full address
  }
  public enum IMAPConnector: Sendable {
      case network                                                     // Network.framework, TLS 1.2 or later
      case channel(@Sendable () async throws -> any Channel)           // tests: a NIOAsyncTestingChannel
  }
  public protocol MailPushing: Sendable {
      func changes() -> AsyncStream<RemoteMailbox.ID>                   // ends when the backend stops
  }
  public final class IMAPBackend: MailBackend, MailPushing {
      public init(accountID: Account.ID, server: IMAPServerSettings,
                  password: @escaping @Sendable () throws -> String,   // read from the Keychain at each connect
                  connector: IMAPConnector = .network, clock: any Clock<Duration> = ContinuousClock())
  }
  ```

  Internal encodings:
  - `RemoteMessage.ID` and `IncomingMessage.remoteUID` are `"<uidValidity>-<uid>-<mailbox>"`, with the mailbox last, so dashes in its name are harmless.
  - `SyncCursor` is JSON: `{uidValidity, highestModSeq, uidNext, pendingUIDs}`. `pendingUIDs` is a UID set, present only during a first sync.

**Rules:**
- **Sign-in.** AUTHENTICATE PLAIN with SASL-IR. `NO [AUTHENTICATIONFAILED]` means `needsSignIn`. The backend never keeps the password, and no error carries it.
- **Mailboxes.**
  - `LIST "" "*"` with names decoded from modified UTF-7; `\Noselect` mailboxes are skipped.
  - Roles come from SPECIAL-USE when advertised. Otherwise they come from names:
    - inbox: INBOX;
    - sent: "Sent Messages" or "Sent";
    - drafts: "Drafts";
    - trash: "Deleted Messages" or "Trash";
    - junk: "Junk" or "Spam";
    - archive: "Archive".
  - iCloud's "Notes" is not listed.
- **First sync** (cursor `nil`):
  1. SELECT with CONDSTORE.
  2. `UID SEARCH RETURN (ALL) ALL` (ESEARCH) to get every UID.
  3. UID FETCH in batches of 200, newest first, with `UID FLAGS MODSEQ INTERNALDATE RFC822.SIZE` and `BODY.PEEK[HEADER.FIELDS (FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES LIST-ID LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST AUTHENTICATION-RESULTS)]`.

  The date comes from the Date header, or INTERNALDATE when it is missing or unreadable. `hasMore` stays true while UIDs remain.
- **Incremental sync.**
  - A changed UIDVALIDITY throws `cursorInvalid` (RF-2).
  - With QRESYNC advertised, ENABLE QRESYNC once per connection. Treat it as on even without an untagged ENABLED (iCloud sends none). Then `UID FETCH 1:* (UID FLAGS MODSEQ) (CHANGEDSINCE m VANISHED)` gives flag changes and removals.
  - Without QRESYNC: CHANGEDSINCE for flags, and a UID SEARCH compared with the store for removals.
  - New UIDs (from the cursor's UIDNEXT up) are fetched with headers.
- **Bodies.**
  - `fetchBody` SELECTs the mailbox only when another one is selected. A changed UIDVALIDITY is `permanent` for that message; the next pass resyncs the mailbox.
  - When `RFC822.SIZE` is 1 MiB or less, the body is fetched whole (`BODY.PEEK[]`); the parser keeps attachment metadata only.
  - Larger messages fetch `BODY.PEEK[HEADER]` plus each `text/plain` and `text/html` leaf (`BODY.PEEK[n.MIME]` and `BODY.PEEK[n]`), rebuilt as one multipart/mixed message. The other leaves go into `omittedAttachments`, described from BODYSTRUCTURE.
- **Protocol handling.** A 1 MiB client-handler buffer; one command at a time; 60 s allowed per response.
- **Error mapping.**
  - `transient`: a BYE (as `.fatal` or an untagged `bye`), or a closed connection.
  - `rateLimited(retryAfter: .seconds(60))`: `NO [UNAVAILABLE]` or `NO [LIMIT]`.
  - `permanent`: a parse error.
- **Push** (`MailPushing`).
  - IDLE runs on INBOX over a second connection, and restarts every 25 minutes.
  - A DONE unanswered after 30 s means the connection is dead: reconnect with backoff.
  - EXISTS, EXPUNGE, VANISHED and FETCH each yield INBOX's ID, coalesced to at most one every 2 s.

- [x] **Step 1: Write the failing tests.** All transcripts are synthetic.

  `IMAPBackendTests`:
  - `signsInWithPlainAndTheFullAddress`
  - `refusedSignInNeedsSignIn`
  - `listsMailboxesWithRolesFromNames`: iCloud's ten names; Notes hidden; `\Noselect` skipped; `&AWA-ola` decodes to "Šola".
  - `firstSyncFetchesNewestFirstInBatches`: 450 UIDs give batches of 200, 200 and 50, with `hasMore` true, true, false, and the sync resumes from the second cursor.
  - `headersBecomeIncomingMessages`: an encoded-word subject, references and list headers; a missing Date falls back to INTERNALDATE.
  - `incrementalSyncReadsChangedSinceAndVanished`
  - `qresyncWorksWithoutAnEnabledResponse`
  - **RF-2** `uidValidityChangeThrowsCursorInvalid`
  - `smallBodyIsFetchedWhole`
  - `largeBodyFetchesTextPartsOnly`: a 5 MB message; only parts 1.1 and 1.2 are fetched, and the PDF is in `omittedAttachments`.
  - `seventeenKilobyteBodyStructureParses`
  - `byeInEitherFormIsTransient`
  - `closedConnectionIsTransient`
  - `passwordIsInNoError`

  `IMAPIdleWatcherTests` (on `ManualClock`):
  - `newMailYieldsInbox`
  - `idleRestartsEvery25Minutes`
  - `unansweredDoneReconnects`
  - `byeDuringIdleReconnects`

  `SyncEngineTests`: `pushedChangeRunsAPass`.
- [x] **Step 2: Run them.** `TZ=America/Los_Angeles swift test --package-path Packages/FermataSync --filter "IMAP|SyncEngineTests"` Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.** Start from the spike's session and replay server.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0, including the iOS build of `FermataSync` with swift-nio-imap.
- [x] **Step 5: Commit in three parts.**
  1. `git commit -m "build(sync): add swift-nio-imap and swift-nio-transport-services"`
  2. `git commit -m "feat(sync): add the IMAP session and the read path of IMAPBackend"`
  3. `git commit -m "feat(sync): push new mail through IDLE"`

### Task 1.9: Add iCloud account flow

**How iCloud sign-in works for other apps (2026-12-01).** Any app can use an app-specific password. Apple also runs "Auth 2.0 for iCloud Mail, Calendar, and Contacts", which lets users authorise an app with their Apple Account. That is a closed pilot: developers can register interest through a form, there is no public documentation, and Outlook is the only known participant. iCloud already advertises `AUTH=XOAUTH2`. Phase 1 builds the app-specific password flow. The Keychain wrapper's `refreshToken` kind and the session's SASL support leave room to add Apple's sign-in once the programme opens.

**Files:**
- Create:
  - `App/Fermata/Settings/AddICloudAccountModel.swift`, `AddICloudAccountSheet.swift`;
  - `App/Fermata/Store/SyncController.swift`: owns `AppDatabase`, `MailStore`, `SyncEngine` and `Keychain` for the app;
  - tests `App/FermataTests/AddICloudAccountModelTests.swift`, `SyncControllerTests.swift`;
  - in `FermataSync`, `Backends/Standards/IMAP/ICloudSignIn.swift`: `verify(address:password:connector:) async throws`, which connects, signs in and logs out.
- Modify:
  - `App/project.yml`: the entitlement `com.apple.security.network.client`;
  - `AccountsSettings.swift`: "Add account" opens the sheet. The account row shows sync progress, plus "Needs sign-in" with "Sign in again", and "Remove".
  - `FermataApp.swift`: `SyncController` starts with the app in store mode;
  - the Mailbox menu: "Resync This Mailbox", calling `SyncEngine.resync(mailbox:)`;
  - `AppModel.requestBody`: calls `SyncEngine.loadBody(of:)`, and the engine gets `MIMEParser.parse`.

**Interfaces:**

```swift
@Observable final class AddICloudAccountModel {
    enum State: Equatable { case editing, checking, failed(String), added(Account.ID) }
    var address: String
    var password: String
    var state: State
    var canSubmit: Bool                 // an address with "@" and a password, while not checking
    var passwordWarning: String?        // set when the password lacks the app-specific shape
    func submit() async                 // verify, then Keychain, then store, then start syncing; always clears `password`
}
```

**Copy:**
- Sheet title: "Add iCloud account".
- Fields: "iCloud email address" and "App-specific password".
- Help text: "Use your main iCloud Mail address. iCloud needs an app-specific password for mail apps other than Apple's: make one at account.apple.com, under Sign-In and Security, App-Specific Passwords." It sits next to a button, "Open account.apple.com".
- Warning: "This doesn't look like an app-specific password (four groups of four letters)."
- Errors:
  - "iCloud refused that password. Check that it is an app-specific password, not your Apple Account password."
  - "Couldn't reach iCloud. Check your connection and try again."
- New accounts take the first colour from the account palette that no other account uses. Agent access starts off.

- [x] **Step 1: Write the failing tests.**

  `AddICloudAccountModelTests`, with a fake verifier and a test Keychain service:
  - `submitNeedsBothFields`
  - `nonAppSpecificPasswordWarns`
  - `refusedSignInShowsTheRefusalAndStoresNothing`
  - `successfulSignInStoresTheSecretAndTheAccount`: provider `.iCloud`, `syncsMail` true, agent flags false.
  - `passwordIsClearedAfterSubmit`

  `SyncControllerTests`:
  - `removingAnAccountLeavesNothingBehind`: store rows and Keychain items.
  - `secretNeverReachesTheDatabaseFile`: add an account with a known secret, then scan the SQLite file and its `-wal` for the secret's bytes. None are found.
  - `resyncDropsTheCursor`
  - `needsSignInShowsOnTheAccountRow`
- [x] **Step 2: Run them.** App test command, the two suites. Expected: compile errors, then FAIL.
- [x] **Step 3: Implement,** including the entitlement in `project.yml`, then regenerate.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit in two parts.** `git commit -m "feat(settings): add an iCloud account with an app-specific password"`, then `git commit -m "feat(mail): resync a mailbox on request"`.
- [x] **Step 6: Live check (owner).** Launch without `-fixtures` and add the iCloud account with a new app-specific password. The first sync finishes, the inbox shows, and a mail sent from the phone appears within a minute.

### Task 1.10: Ask both Workspace admins (owner)

Not code; it blocks phase 3. Ask the GateHub and Interledger admins whether an OAuth client with `gmail.modify`, `gmail.send` and `calendar.events` will be allowed or marked Trusted. Record each answer in the spec, section 4.

**Not done at phase 1 sign-off:** no answer is recorded yet. It blocks phase 3, not phase 1, so it carries over.

**Answered 2026-12-03:** the owner confirmed that both Workspaces allow Fermata's OAuth client (spec section 4).

---

## Done-when check

`PLAN.md`: the whole iCloud mailbox is synced, survives a restart, and search finds an old message with the network off.

- [x] Run `scripts/check.sh`. Expected: exit 0.
- [x] **Owner, live:** add the iCloud account (1.9) and let the first sync finish. The message count per mailbox matches the iCloud web app.
- [x] **Owner, live:** quit and relaunch. The mail is there at once, before any sync, and no full resync starts.
- [x] **Owner, live:** once the background download has finished, turn Wi-Fi off. Search for a word from the body of a message more than a year old: it is found, and opening it shows the body.
- [x] **Owner, live:** flag a message and archive another on the phone. Both changes appear in Fermata within the poll or IDLE interval.
- [x] Record the outcome under "Done-when result" and get the owner's sign-off before phase 2 starts.

## Execution notes

Implemented 2026-12-01 on branch `phase-1-store-icloud`, in the order "How this plan is staged" gives. Every task passed `scripts/check.sh`. A fresh-context review of the whole branch found 1 critical, 7 important and 12 minor issues. The critical and important ones were fixed, each with a failing test first. Task 1.3's findings are in its decision record above.

**Decisions taken during execution** (deviations from this plan, with what each costs if wrong):

*Store and search*
- **`MailSnapshot` carries no bodies.** It names the messages that have one (`bodiedMessageIDs`), and a view reads a body with `MailStore.body(of:)` when it is shown. The outer snapshot stream keeps only the newest value. At the owner's scale every snapshot would otherwise carry hundreds of MB. Cost: one store read per opened message.
- **Flag changes travel on their own.** `MailChangeSet` and `MailboxChanges` gained `flagChanges`, applied only to copies the store knows, so an unknown UID can't become a junk row.
- **Full passes survive an interruption.** Migration `v1-full-pass` adds `sync_state.in_full_pass`, the store gained the calls the engine needs (`syncPosition`, `beginFullPass`, `bodyQueue` and others), and every first sync is a full pass. `saveMailboxes` returns the stored list. A clean pass stamps `Account.lastSyncedAt`, which tells a first sync from a finished one.
- **Copies with one Message-ID.** Two copies in the same mailbox stay two messages. A copy merges with a message found by Message-ID only when that message has no copy in this mailbox (during a full pass: only a copy from an older generation).
- **The search index shares `message`'s rowid,** kept current by triggers, which also fire on the cascading deletes when an account goes. Cost: VACUUM could renumber rowids, so never VACUUM (backlog). Words with no letter or digit are dropped from a query.
- **A search covers every mailbox of every account** and replaces the view's list while it is on. The spec makes search full-text and offline, not tied to a view, and the Done-when needs archived mail found. Cost: no search within one view.

*Sync*
- **Threading also joins siblings that share an ancestor,** even a missing one (as JWZ threading does). Cost: two unrelated messages citing the same Message-ID would share a thread.
- **Orphans go at the end of a clean header pass,** not in `apply`, so a move seen in two mailboxes keeps its row (RF1-3). Cost: an orphan stays on disk, unseen, until the pass ends.
- **A second `cursorInvalid` in one pass of a mailbox is permanent,** which stops a reset loop. Cost: that mailbox waits for the next pass.
- **A requested resync starts between fetches,** when the next pass reaches that mailbox. The review's critical finding was a resync racing a fetch in flight, which emptied the mailbox.
- **Header batches are 200 UIDs, newest first, from one ESEARCH of all UIDs kept in the cursor,** not by sequence number as the decision record said: UIDs stay valid if mail is expunged between batches. Cost: the pending list lives in the cursor, about 70 KB of JSON for 13,400 messages.
- **Large messages.** Over 1 MiB, only a multipart message is split (its text parts fetched, the rest listed as attachments); a single-part one downloads whole (backlog). An omitted base64 attachment's size is estimated as encoded octets × 3 / 4.
- **Errors.** A tagged NO or BAD other than AUTHENTICATIONFAILED, UNAVAILABLE or LIMIT is permanent. A dropped connection (a Network.framework, NIO channel or I/O error) is transient. A message gone from the server is skipped by its UID, so a moved message is fetched again from its new mailbox.
- **Removals come only from VANISHED** (QRESYNC). Servers without it see them at the next full pass. iCloud has QRESYNC (backlog, 8.4).
- **IDLE.** The watcher signs in and selects INBOX without CAPABILITY or ENABLE QRESYNC; EXPUNGE and VANISHED both count as changes. It renews at a fixed 25-minute deadline, coalesces changes to one every 2 s, stops on `needsSignIn` (the sync pass reports it) and waits `retryAfter` on `rateLimited`. The deadline is measured through a `Clock.countdown` extension, because with Foundation imported this toolchain won't open `any Clock<Duration>` into a generic parameter.
- **`IMAPConnector.channel(open:ready:)` is the socket-free seam.** The tests drive the real session and backend over `NIOAsyncTestingChannel`.

*Message bodies*
- **Only `text/plain` and `text/html` become body text.** Other `text/*` parts (an invite's ICS, a CSV) are listed as attachments; phase 5 reads invites.
- **HTML becomes text in one linear pass,** after the review found quadratic time on unclosed markup.
- **`com.apple.security.network.client` came with task 1.8, not 1.9.** Without it WebKit's content process quit at once and every page was blank. Bodies still load nothing (the three locks), and only `FermataSync` opens connections.
- **The RF1-2 test is one page per route.** In a combined page the instant meta refresh hid every other load, so the test couldn't fail.

*App and settings*
- **Fixture path.** `-snapshot` alone keeps store mode, so store mode can be snapshotted; only `-fixtures` and `-screen` force fixtures. The test host runs with `-fixtures`, so tests never open the real database.
- **`AppModel.now` is the launch time in store mode,** not the fixture instant, so real mail isn't dated in the future. Cost: after midnight the date labels lag until a relaunch (backlog; it opens phase 2).
- **A new iCloud account** is named "iCloud", has Calendar off until CalDAV (phase 4) and agent flags off, and takes the first unused colour: the mock's three, then `#2E8B57`, `#C2410C`, `#B03A78`.
- **Copy beyond the brief:** the refusal of an address already added, the Keychain failure, "Sign in to iCloud again", the buttons "Add Account" and "Sign In", the removal dialog, and the row states "Syncing…", "N messages so far", "Needs sign-in" and "Sync failed".
- **Sign in again** reuses the add sheet with the address fixed. `SyncEngine.stop(account:)` lets an account start again, and Remove stops the worker first. Account switches bind by ID, after the review found that Remove could crash Settings.
- **Resync This Mailbox** acts on the mailboxes behind the selected row: All Inboxes, every inbox; an account, its inbox; Drafts; Sent; a folder, that folder. Today, Flagged and Snoozed are views, so it is off there.
- **Folder rows** (the owner's decision after the review, recorded in spec section 6): under each account, every mailbox but Inbox, Drafts and Sent. Archive first, then the person's own folders A to Z by full path, then Junk and Trash, each with its unread count.
- **The Mail and Calendar switches on an account row don't persist in store mode** (backlog, phase 4).

*Build and tests*
- **Signing:** team `4Q272JMW8P`, this Mac registered with the team once, and `check.sh` passes `-allowProvisioningUpdates`.
- **`FermataSync` declares `OrderedCollections` and `NIOFoundationCompat` itself.** The app's test bundle links `FermataSync` too, so Xcode builds package products as dynamic frameworks that link only the dependencies they declare. The app test target links `FermataSync`, and `Package.resolved` is committed for all three packages.
- **Where a test's RED was only a compile error, the test was checked by mutation:** RF1-5, RF1-4, the IDLE watcher's coalescing and sign-in refusal, the database secret scan, and the MIME boundary rule.
- **Test messages are built inline in Swift,** not as `.eml` files: the 50 MB case is generated anyway, and the CRLF details stay visible.
- **Debug snapshots land in `/private/tmp/fermata-snapshots/`** (a backlog item, fixed at sign-off). Since team signing, macOS keeps other apps out of the app's container. The backlog suggested the Downloads folder, but a shell is refused there too without a privacy grant, so Debug builds get a sandbox exception for that one folder; Release builds are unchanged. XcodeGen gives every configuration the same entitlements file, so `scripts/generate-project.sh` writes the Debug copy and points the Debug configuration at it. `DebugSnapshotTests` failed on the sandbox before the exception and passes with it.
- **Housekeeping.** The spike lived in three throwaway packages (SwiftMail pins swift-nio-imap to a commit, which can't share one dependency graph with 0.5.0) and was deleted after the decision. The commits of the review's fix pass were reset and redone once, before anything was pushed, after a staging loop gave them the wrong messages; the redone trees were checked against the ones `check.sh` had passed.

**Deferred from the final review** (minor): all in [`backlog.md`](backlog.md), under Sync, Message bodies, and Tests and docs. At the owner's request, several of them open phase 2.

## Done-when result

**Passed, 2026-12-01.** The owner ran the four live checks above against iCloud, and all passed. For the message counts the owner compared the store with the server's own IMAP STATUS counts rather than the iCloud web app: they match for all seven mailboxes, 46,499 messages in all.

Found in the live check: a signature image showed as a broken-image icon. Phase 2 takes it up next to task 2.7: inline `cid:` images from the message's own parts, and no broken-image icon for a blocked remote image.

`scripts/check.sh` passed at sign-off: 89 app tests, FermataCore 40, FermataSync 80, FermataAgent 4, and the iOS builds.

**Signed off** by the owner (golobitch), 2026-12-01. Phase 2 may start.
