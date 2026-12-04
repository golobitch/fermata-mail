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
- **Debug launch options work in Release.** `-screen` and `-syntheticMessages` are read in Release builds too.
- **`MiniMonth.Cell ==` ignores `date`.**

## Sync

- **IMAP servers without QRESYNC report no removals between full passes.** `IMAPBackend` learns of deleted messages only from VANISHED, so on a server with CONDSTORE alone, or neither, a message deleted elsewhere stays until the next full pass. iCloud has QRESYNC, so phase 1 is unaffected. Fix: compare the UID list (`UID SEARCH ALL`) with the store's for such servers. Likely home: 8.4. (Found in task 1.5, 2026-12-01.)
- **The account row's Mail and Calendar switches don't persist in store mode.** In Accounts settings they edit the in-memory model only; the next store snapshot puts them back. Likely home: phase 4, when Calendar sync makes the switches mean something. (Found in task 1.9, 2026-12-01.)
- **A body that keeps failing can hold up the rest.** Body downloads go newest first, so one message that fails with a transient or rate-limit error is retried first on every round. Cap the attempts per message. Likely home: 8.4.
- **IMAP connections outlive their account.** `IMAPBackend` has no close, so after Remove or Sign in again the command connection stays open until iCloud drops it; `ResponseQueue.next` ignores cancellation, so stopping can wait for a response timeout. The IDLE watcher can also leak a session stopped during connect, and drops events that arrive between DONE and its OK. Likely home: 8.4.
- **"0 unread across 1 accounts".** The message list subtitle doesn't make "account" singular.
- **Search stops at 200 results without saying so** (`MailStore.search`).
- **VACUUM would break search.** The search index shares `message`'s implicit rowid, which VACUUM may renumber. Never VACUUM, or give `message` an explicit integer key. Likely home: 8.4.

## Tests and docs

- **`ManualClock.sleep` can hang a test** if cancellation lands before the sleeper is stored.
- **`PLAN.md` drift.** Task 1.0b still describes `Message.snoozedUntil` and a "stamps the time" proof, and `IMAPCursor`, `IMAPMessageRef`, `MailboxRoles` and `IMAPErrors` live in `IMAPConnector.swift`, not the files the plan lists.

## From the phase 2 review (2026-12-02)

Minor findings deferred at the owner's choice of fix pass. Likely home: 8.4 unless marked.

- **Needs sign-in hidden by IMAP.** SMTP refusing the password sets "Needs sign-in" and stops the runner, but the worker's next clean IMAP pass sets the account back to OK; the outbox stays stopped until relaunch.
- **TLS failures and the outbox.** A TLS failure is permanent, which suits sync but fails every queued action for good with "The server refused the change." on a network that intercepts TLS. Give the outbox its own handling and reason.
- **Archive outside the inbox does nothing.** Only Inbox copies move to Archive; from a folder, Junk or Sent the overlay shows it archived, then it comes back. Offer Archive only where it applies, or move from the shown mailbox.
- **An archived row can be recreated.** `markDone` drops the inbox copy; a pass that already passed Archive can then delete the row as an orphan, and it returns with a new ID, its body fetched again and its downloaded files left behind.
- **Size warning counts raw bytes.** Base64 adds about a third, so 20 to 27 MB of attachments pass the warning and fail at send.
- **Drafts on the server.** Closing an untouched new message or reply saves an empty draft to Drafts; changing From after an autosave leaves a copy in the old account's Drafts.
- **Reply to a message without a Message-ID** writes an empty In-Reply-To and References entry.
- **Header line lengths.** A non-ASCII subject over about 45 bytes gives an 81-character first line (RFC 2047 allows 76); an ASCII word over 998 characters in a header isn't folded.
- **Placeholder alt text isn't escaped** (2.7b). Scripts are off and loads blocked, so this is defence in depth, but `<` and `>` in an alt can bring markup back.
- **The outbox keeps every done action,** and each action, the mark-read on opening included, runs a full pass of every mailbox. Likely home: 8.3.
- **Draft files outlive their account.** `Drafts/<draft ID>` folders aren't removed with the account (attachment folders are).
- **Snooze times are computed when the menu is built,** not when chosen, so a menu left open for hours can offer a time already past. Compute the time in the action.
- **Quotes in a part's media type or Content-ID** would reach the `data:` URL of an inline image unescaped. Escape it.
- **A bare CR in a received address** could reach `RCPT TO` and the To header of a reply. Clean addresses before SMTP.
- **`UID EXPUNGE` without UIDPLUS.** It is sent without checking the capability; iCloud has it, a generic server might not. Likely home: 8.4 (generic IMAP).
- **Performance at scale.** Each action writes three outbox states, each producing a full snapshot; recipient suggestions rebuild over every message on the main thread when the list changes. Measure in 8.3.

## From the phase 3 review (2026-12-03)

- **"Move to…" must carry the source mailbox.** Nothing queues a move to a chosen mailbox yet: only archive (Inbox copies to All Mail) and delete (to Trash) reach `GmailBackend.apply(.move)`. When a "Move to…" command lands, its outbox action must carry the source mailbox, and the Gmail move must then untrash, remove SPAM and remove the source label. Today a move out of Trash or Spam to anything but Inbox leaves TRASH or SPAM in place, and a move from one label to another keeps the source label. Likely home: the phase that adds "Move to…".


## From the send delay review (2026-12-03)

Found in the send delay's final review (spec section 14) and left for later.

- **Files after a crash.** In `OutboxRunner.runNext` a sent draft's files go only after `markDone`, so a crash between `markDone` and `removeFiles` leaves the draft's folder behind, and nothing removes it later. Likely home: 8.4.
- **Search on other screens.** `Navigator.showsMessages` turns off the Message menu away from a mailbox's messages, and Search with it (`KeyboardMap`). When the Find screen comes (spec section 12), Search must work there again. Likely home: phase 6b.
- **`approve` is unguarded.** `OutboxStore.approve(_:at:sendDelay:)` approves an action that is already approved: re-approving moves `notBefore`, and `modifiedAt` uses `Date()`, not the time passed in. Once an approval can be undone in store mode, ruling R7 (a send that leaves the waiting list without a withdrawal or a failure counts as done) would read an un-approved hurried or overdue send as sent. Likely home: phase 7.
- **A tried send, edited and sent again, gets Undo back.** Edit on a tried send withdraws the retry; Send from the reopened draft queues a new send at attempts 0 (`enqueueSend`), so its Undo says "Nothing was sent" although the earlier try may have reached the server. Owner to decide.
- **A failed send outlives its draft.** After Open Draft on a failed send and a successful resend, the old failed row stays in the Outbox and reads "(No subject)", because the sent draft is gone. Clear a draft's failed sends once a later send of it is done (`markDone`). Likely home: phase 8.
