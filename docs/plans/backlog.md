# Backlog

Known small issues that no phase task covers yet. Each entry says where the issue lives and which phase is likely to open that code anyway; take it up then, or in phase 8 (hardening). Delete an entry in the commit that fixes it.

Unless marked otherwise, entries come from the phase 0 final review (2026-12-01). Two items from that review are not here: they became tasks 1.0a and 1.0b of phase 1, because they must be settled before anything is persisted.

## Locale and dates

- **Host-locale digits.** `Text("\(n)")` formats counts with the host locale's digits, and no scene root sets `.environment(\.locale)`. Likely home: 1.8 (Mail screen on the store).
- **The week-number test can't catch a leak.** The "Week 49" test passes whatever week numbering the host calendar uses. Add 28 Dec 2026, which is week 53 under ISO 8601 rules and week 1 in US numbering. Likely home: phase 4.
- **Day labels without a year.** Labels such as "Thu 3 Dec" stay ambiguous for mail older than a year. Likely home: 1.8.

## Layout

- **A long account label squeezes the sender.** In a message row, a very long account label can shrink the sender's name to zero width. Likely home: 1.8.
- **The Needs approval queue doesn't scroll.** Many queued actions overflow the queue column at the minimum height. Likely home: 7.8. (Found at sign-off, 2026-12-01.)
- **"Insert my free times" truncates in narrow windows.** At the 1100 pt minimum the reply bar's button reads "Inse…". It read "Insert…" before the list column kept its width. Likely home: 5.7. (Found at sign-off, 2026-12-01.)
- **The agent server control is a checkbox.** In Agents settings it should be a switch. Likely home: 7.9.

## State and identity

- **The "awaiting approval" test is written twice**, in `SidebarCounts` and `ApprovalsModel`. Likely home: 2.1 (outbox).
- **Bindings capture array indexes.** Views bind to `AppModel` through array indexes, and editing private notes doesn't update `Event.modifiedAt`. Likely home: 4.7 (Calendar on the store).
- **Identity taken from display strings.** Examples: `Theme.accountColour(named:)`, `id: \.title`, `id: \.self` and `id: \.address`. Likely home: the phase that wires each screen to the store.
- **`lastUsed` parses formatted text.** It reads `AppFormat.relative`'s output instead of a date. Likely home: 7.9.

## Message text

- **Edge cases from real mail:**
  - a message with no recipients shows "to " with nothing after it;
  - a whitespace-only subject isn't treated as missing;
  - bodies with CRLF line endings.

  Likely home: 1.4 (MIME) and 1.8.

## Build and code hygiene

- **`check.sh`'s import check misses some forms:** `public import`, `@_exported import`, and scoped imports such as `import struct SwiftUI.Color` in `FermataCore` and `FermataSync`.
- **Fixture IDs use `%012d` with `Int`.** `String(format:)` expects a 32-bit argument for `%d`; use `%012ld` or build the string without a format.
- **`init?(coder:)` calls `fatalError`** in `MessageCellView.swift`, three times.
- **Xcode misses new package source files.** After a file is added to a local package, `xcodebuild` kept building the package without it until `build/DerivedData` was deleted; `swift test` saw it at once. `check.sh` could clear the package's intermediates when a package's file list changes. (Found in task 1.0b, 2026-12-01.)
- **Debug snapshots can't be read from outside the app.** Since the app is signed with the team (task 1.2), macOS protects its data container, so `-snapshot` PNGs written to the container's `tmp` are unreadable from a shell. Fix: a Debug-only entitlement for the Downloads folder, with snapshots written there. (Found in task 1.8, 2026-12-01.)
- **Debug launch options work in Release.** `-screen` and `-syntheticMessages` are read in Release builds too.
- **`MiniMonth.Cell ==` ignores `date`.**

## Sync

- **IMAP servers without QRESYNC report no removals between full passes.** `IMAPBackend` learns of deleted messages only from VANISHED, so on a server with CONDSTORE alone, or neither, a message deleted elsewhere stays until the next full pass. iCloud has QRESYNC, so phase 1 is unaffected. Fix: compare the UID list (`UID SEARCH ALL`) with the store's for such servers. Likely home: 8.4. (Found in task 1.5, 2026-12-01.)
- **The account row's Mail and Calendar switches don't persist in store mode.** In Accounts settings they edit the in-memory model only; the next store snapshot puts them back. Likely home: phase 4, when Calendar sync makes the switches mean something. (Found in task 1.9, 2026-12-01.)
- **Archive and other folders have no place in the sidebar.** Mail outside the inboxes, Drafts and Sent is reached only through search, which since the final review of phase 1 covers every mailbox. Whether folders get sidebar rows is the owner's call. (Found in the phase 1 final review, 2026-12-01.)
- **A body that keeps failing can hold up the rest.** Body downloads go newest first, so one message that fails with a transient or rate-limit error is retried first on every round. Cap the attempts per message. Likely home: 8.4.
- **Unknown and TLS-trust errors never reach the account row.** They count as transient and back off for ever, so the row keeps showing "Syncing…" or an old "Synced" time; a permanent error from listing mailboxes does the same. Likely home: 8.4.
- **IMAP connections outlive their account.** `IMAPBackend` has no close, so after Remove or Sign in again the command connection stays open until iCloud drops it; `ResponseQueue.next` ignores cancellation, so stopping can wait for a response timeout. The IDLE watcher can also leak a session stopped during connect, and drops events that arrive between DONE and its OK. Likely home: 8.4.
- **A message whose only part is an attachment is fetched whole and reads as unreadable.** A single-part 50 MB PDF downloads in full just to list it, and its body shows "Fermata couldn't read this message." Skip the fetch using BODYSTRUCTURE, and show an empty body with the attachment. Likely home: 2.x or 8.4.
- **The date labels freeze at launch in store mode.** `AppModel.now` is the launch time, so after midnight Today and the date labels show the day before until a relaunch. Likely home: 1.x follow-up or 8.4.
- **"0 unread across 1 accounts".** The message list subtitle doesn't make "account" singular.
- **The database opening fails into a crash loop.** Any open error other than a newer schema (disk full, a corrupt file) hits `fatalError` in `FermataApp`. Show an alert instead. Likely home: 8.4.
- **Search stops at 200 results without saying so** (`MailStore.search`).
- **VACUUM would break search.** The search index shares `message`'s implicit rowid, which VACUUM may renumber. Never VACUUM, or give `message` an explicit integer key. Likely home: 8.4.

## Message bodies

- **The CSP meta can land in the body.** If anything comes before `<head>`, WebKit ignores the meta; the rule list still blocks every load, but the CSP is then not a second lock. Put the meta at the very start of the document. Likely home: 2.7.
- **The sanitiser doesn't model raw-text elements.** `<style><a title="</style><img onerror=…>">` comes out as a real `<img onerror>`. Harmless only while scripts are off and loads blocked; settle it before the allow list (2.7) loosens anything.
- **DNS prefetching is unverified.** Whether WebKit resolves link hostnames in a message body (a tracking signal) hasn't been tested. Add a test with the body view. Likely home: 2.7.

## Tests and docs

- **Two Review Focus tests assert less than their names say.** RF1-4's test checks only that search doesn't throw, not that syntax is matched literally; the RF1-3 tests don't check that the snooze is kept.
- **`ManualClock.sleep` can hang a test** if cancellation lands before the sleeper is stored.
- **`PLAN.md` drift.** Task 1.0b still describes `Message.snoozedUntil` and a "stamps the time" proof, the phase 1 step plan link still says "draft", and `IMAPCursor`, `IMAPMessageRef`, `MailboxRoles` and `IMAPErrors` live in `IMAPConnector.swift`, not the files the plan lists.
