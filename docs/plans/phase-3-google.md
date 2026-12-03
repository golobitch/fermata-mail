# Phase 3: Google backend — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Both Google Workspace accounts sync into the unified inbox, and their mail can be read, archived, flagged, deleted, drafted and sent from Fermata, as iCloud mail already can.

**Architecture:**
- **`FermataSync`** gains a Google folder:
  - OAuth with PKCE and a token holder;
  - a small Gmail REST client over `URLSession`;
  - `GmailBackend`, which implements PLAN.md's fixed `MailBackend` and the existing `PartFetching`.

  The engine, the store and the outbox stay as they are. Gmail labels become mailboxes, the Gmail message ID is each copy's remote ID, and one history fetch per pass serves every mailbox.
- **`FermataScreens`** gains the Add Google account model. `SyncController` builds a `GmailBackend` for Google accounts.
- **The app** shows Google's sign-in page in an `ASWebAuthenticationSession` and adds the Google rows to Accounts settings.

**Tech Stack:** as phase 2, plus `URLSession` (inside `FermataSync` only), CryptoKit for PKCE, and AuthenticationServices in the app. No new package.

**Spec:** [`docs/SPEC.md`](../SPEC.md), sections 2 (Accounts, Mail), 4 and 5; [`PLAN.md`](../../PLAN.md), phase 3.

**Status:** approved by the owner on 2026-12-03, with the answers below (each recommendation accepted), to be executed subagent-driven. Phase 3 starts before phase 2's sign-off at the owner's request; phase 2's live checks run after this phase (PLAN.md).

## How this plan is staged

1. **Gate 1, passed 2026-12-03.** The owner reviewed this plan and answered its three questions (below); the tasks they touch (3.1, 3.2, 3.3a, 3.5) are written to the answers.
2. **Order:** 3.1 (its code part), 3.2, 3.3a, 3.3b, 3.4, 3.5. Task 3.1's console steps are the owner's and can happen any time before 3.5's live check.
3. **Live checks are the owner's.** They are listed in the tasks and in the Done-when check. No test touches a live account: the Gmail fixtures are written from Google's API reference, and the live checks confirm them.

## Answers from the owner (2026-12-03)

The owner accepted all three recommendations.

1. **OAuth client type: iOS (recommended) or Desktop app.** Google's two pages disagree. The Sign-In page for iOS and macOS says Mac apps must use the iOS client type; its redirect is the reversed client ID as a URL scheme, which `ASWebAuthenticationSession` catches, and it has no client secret. The native-app page says custom schemes are "no longer supported" and sends Mac apps to a Desktop app client with a loopback redirect (a local HTTP listener on 127.0.0.1). Recommendation: the iOS type, as PLAN.md assumes and as Google's own Mac Sign-In SDK does. If Google refuses the redirect at the first live sign-in (task 3.1, step 4), the fallback is a Desktop client with a loopback listener in `FermataSync`; only `GoogleOAuthClient`'s redirect and the app's authorizer change.
2. **Gmail's All Mail is the account's Archive mailbox (recommended).** Gmail has no Archive folder: archiving removes the Inbox label. Fermata shows a mailbox "All Mail" with the Archive role, holding every message not in Spam or Trash, as Gmail does. Archive then removes the Inbox label, and offline search covers the whole account. The alternative, an "Archive" view of mail in no other label, has no Gmail counterpart and hides labelled mail from it.
3. **Sign-in shares Safari's session (recommended).** Google's page then offers the Google accounts already signed in on this Mac, and "Sign in again" names the right one with `login_hint`. The alternative is a private session each time: you type the password and second factor at every sign-in, and weekly until task 3.6 publishes the project.

## Calls made in this plan

Open to change at review.

1. **Per mailbox, through the fixed `MailBackend`.** Each synced Gmail label is a mailbox, and the engine syncs it as it syncs an IMAP folder. Changes come from Gmail's history, which covers the whole account. `GmailBackend` fetches it once per pass, keeps it for 30 s keyed by its start point, and gives each mailbox the changes that concern it.
   - Cost: messages that carry several labels have their headers fetched once per label in the first sync, softened by a cache of the last 2,000 headers.
   - The alternative, an account-wide sync path in the engine and store, would change code that phases 1 and 2 proved.
2. **Mailboxes.**

   | Gmail | Fermata mailbox | Role |
   | --- | --- | --- |
   | `INBOX` | Inbox | inbox |
   | `SENT` | Sent | sent |
   | `DRAFT` | Drafts | drafts |
   | `SPAM` | Spam | junk |
   | `TRASH` | Trash | trash |
   | none: every message not in `SPAM` or `TRASH` | All Mail, provider ID `ALL` (question 2) | archive |
   | each user label | the label's name | none |

   - `UNREAD` and `STARRED` become read and flagged.
   - `IMPORTANT`, `CHAT` and `CATEGORY_*` are not mailboxes.
   - Order: Inbox, Sent, Drafts, the user labels by name, Spam, Trash, then All Mail. The Inbox arrives first, and the largest mailbox comes last.
3. **Remote IDs.** A copy's remote ID is the Gmail message ID, the same in every mailbox. That is allowed: `message_mailbox` is unique per mailbox only.
   - The store already merges copies by Message-ID.
   - A message without a Message-ID header gets `<gmail.<message ID>@fermata.invalid>`, so it still shows once (RF3-5).
   - `providerThreadID` is Gmail's thread ID.
4. **Cursors** are JSON: `{"history":"<id>"}`, plus `"page":"<token>"` during a full pass. A full pass records the profile's history ID before its first page, so changes made during the pass arrive in the next incremental fetch.
   - History's 404 means `cursorInvalid` (RF-2), and the engine then runs a full pass.
   - So does a page token that Gmail no longer accepts (400 on a list call).
5. **Polling, every 60 s.** Gmail's push needs Cloud Pub/Sub, so a server; that is ruled out (spec section 5). One history call costs 2 quota units. The engine gains `MailPolling`, a protocol beside `MailBackend`, so a backend can name its interval; IMAP keeps IDLE and the 300 s default.
6. **Quota.** Google allows 250 units per user per second. `GmailClient` spends at most 200 a second per account through a pacer on the injected clock:
   - `messages.get`, `messages.list`, `messages.modify`: 5 units;
   - `history.list`: 2;
   - `messages.batchModify`: 50;
   - `messages.send`: 100;
   - `drafts.*`: 10.

   A first sync of 50,000 messages then takes about 25 minutes of headers before bodies (more for messages in several labels).
7. **Bodies** mirror the IMAP rule from phase 1:
   - A message up to 1 MiB (1,048,576 bytes, Gmail's `sizeEstimate`) is fetched whole, as `format=raw`.
   - A larger one is fetched as `format=full`. The backend rebuilds a MIME message holding its text parts, and lists every other part as an attachment to fetch on open.
   - Attachment references keep IMAP's section numbers, which the parser already writes ("2", "2.1"), and are matched to Gmail's part tree by position.
8. **Send.** `messages.send` through the upload endpoint, with the message as `message/rfc822`: no base64 inflation, and a 35 MB request limit.
   - The Gmail API sends to the addresses in the message's To, Cc and Bcc headers, so the backend adds a Bcc header for the recipients not in To or Cc (RF3-1). Gmail removes it from the copies it delivers. The SMTP path keeps writing no Bcc.
   - Before sending, Sent is searched for the Message-ID (`rfc822msgid:`); a match ends the send without sending (RF-1).
9. **Drafts** use the Drafts API, found by Message-ID: the backend remembers each draft ID it made, and falls back to `drafts.list` with `q=rfc822msgid:`. A save updates the draft it finds, or creates one. A delete removes every match, and finding none is done.
10. **Tokens.**
    - The refresh token lives in the Keychain (the existing `.refreshToken` item); the access token only in memory.
    - Sign-in asks for the spec's three scopes, `calendar.events` included, so phase 4 needs no new consent.
    - Google lets a person untick scopes. A grant without `gmail.modify` and `gmail.send` is refused, and nothing is saved (RF3-2).
11. **The client ID is not a secret.** An iOS-type client is a public client with PKCE and no client secret, so the client ID is a build setting in `App/project.yml`, as the update key is. It reaches Info.plist as `FermataGoogleClientID`. With no client ID, Add Google account says this copy isn't set up for it. This records the client ID handling that PLAN.md's task 3.1 asks for.
12. **Naming.** A Google account's service name is "Google Workspace", or "Gmail" for `gmail.com` and `googlemail.com` addresses. Its label is the first part of the domain, capitalised: `interledger.org` becomes "Interledger". Google accounts sync mail only in this phase (`syncsCalendar: false`).

## Global Constraints

- macOS 27.0; iOS 27.0 for `FermataCore`, `FermataSync` and `FermataScreens`, which must build for both using only API on both. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency, in every package.
- `FermataCore`, `FermataSync` and `FermataScreens` import no UI framework. AuthenticationServices' web session needs an `NSWindow`, so it lives in the app; `FermataSync` builds the URLs and makes the token calls.
- All provider traffic goes through `FermataSync`. The App target and `FermataScreens` import no networking API (`scripts/check.sh` checks).
- Every `.swift` file in `App/Fermata` imports SwiftUI or AppKit (`scripts/check.sh` checks).
- Secrets live only in the Keychain: never in SQLite, UserDefaults, logs, error messages or fixtures. Fixtures use made-up tokens (`ya29.test-…`, `1//test-…`) and the `example.test` domain.
- Exact values from the spec: scopes `https://www.googleapis.com/auth/gmail.modify`, `https://www.googleapis.com/auth/gmail.send`, `https://www.googleapis.com/auth/calendar.events`. Undo-send window 10 s.
- Every outbox action is idempotent and safe to replay.
- No analytics, no telemetry, no Fermata server.
- Tests run headless. No test touches a live account. Live checks are manual and listed per task.
- UI copy in British English.
- Commits: commitizen style, grouped by functionality, no attribution lines. Run `scripts/check.sh` before every commit that touches code.

**Commands used below:**
- **Package tests:** `TZ=America/Los_Angeles swift test --package-path Packages/<Package> --filter <Suite>`
- **App tests:** `scripts/generate-project.sh && xcodebuild test -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:FermataTests/<Suite>`
- After adding a file to a package, delete `build/DerivedData` before the app test run (backlog: Xcode misses new package files).

## Review Focus

PLAN.md pins **RF-1** (3.4), **RF-2** (3.3a) and **RF-3** (3.2) for Google. These five come from the spec and the Gmail API, and no `PLAN.md` proof covers them:

1. **RF3-1 Bcc reaches its recipients.** The Gmail API reads recipients from the message's headers, and `MIMEBuilder` writes no Bcc. Without care a Bcc recipient silently gets nothing. Test in 3.4.
2. **RF3-2 Unticked permissions.** Google's consent screen lets a person untick "send email". Sign-in must refuse such a grant and say why, rather than add an account whose sends fail later. Tests in 3.2 and 3.5.
3. **RF3-3 Sign in again as someone else.** "Sign in again" for the GateHub account, and the person picks the Interledger account at Google. The refresh token must not be stored for the wrong account. Test in 3.5.
4. **RF3-4 A first sync that stops halfway.** A rate limit, a quit, or a page token that expired overnight. The sync resumes from the last finished page, or starts the pass again, with no duplicates. Tests in 3.3a.
5. **RF3-5 One message, several labels, no Message-ID.** It shows once, not once per label. Test in 3.3a.

## File Structure

```
Packages/FermataSync/Sources/FermataSync/
  Backends/Google/
    HTTPTransport.swift          HTTPTransport protocol and URLSessionTransport
    GoogleOAuth.swift            GoogleOAuthClient, GoogleAuthorization, GoogleGrant, GoogleSignInError
    GoogleTokens.swift           the access token in memory, refreshed from the Keychain's refresh token
    GmailClient.swift            REST calls, error mapping, quota pacing
    QuotaPacer.swift
    GmailModels.swift            Codable shapes of Gmail's JSON (labels, messages, history, drafts, profile)
    GmailMessageMapping.swift    metadata → IncomingMessage; payload → MIME for large messages; IMAP section ↔ part
    GmailBackend.swift           MailBackend, PartFetching, MailPolling
  Engine/AccountWorker.swift     uses MailPolling's interval when the backend has one
  Backends/Backend.swift         + MailPolling
Packages/FermataSync/Tests/FermataSyncTests/
  Google/StubTransport.swift     routes requests to fixture files and records them
  Google/GoogleOAuthTests.swift, GoogleTokensTests.swift, GmailSyncTests.swift,
  Google/GmailBodyTests.swift, GmailWriteTests.swift
  Fixtures/Gmail/*.json          hand-written from Google's API reference
Packages/FermataScreens/Sources/FermataScreens/
  Settings/AddGoogleAccountModel.swift
  Store/SyncController.swift     Google accounts: add, sign in again, backend
  Store/StoreLauncher.swift      takes the client ID
Packages/FermataScreens/Tests/FermataScreensTests/AddGoogleAccountModelTests.swift
App/Fermata/Settings/
  GoogleWebAuthenticator.swift   ASWebAuthenticationSession
  AddGoogleAccountSheet.swift
  AccountsSettings.swift         Add Google account, and Sign in again for Google rows
App/project.yml                  GOOGLE_CLIENT_ID → Info.plist FermataGoogleClientID
```

---

## Task 3.1: Google Cloud project and client ID

`PLAN.md`: External, Testing, both addresses as test users; record the client ID handling (call 11).

**Files:**
- Modify:
  - `App/project.yml`: build setting `GOOGLE_CLIENT_ID: ""`, and Info.plist `FermataGoogleClientID: $(GOOGLE_CLIENT_ID)`;
  - `docs/SPEC.md` section 4: the OAuth client bullet names the client type (question 1) and where the ID lives.
- Test: `App/FermataTests/GoogleClientIDTests.swift`.

- [ ] **Step 1: Write the failing test** `infoPlistCarriesTheClientID`: `Bundle.main.object(forInfoDictionaryKey: "FermataGoogleClientID")` is a `String`. It may be empty, so a build without the ID still passes.
- [ ] **Step 2: Run it.** App tests, `GoogleClientIDTests`. Expected: FAIL (nil).
- [ ] **Step 3: Add the setting and the Info.plist key; regenerate.** Run it again. Expected: PASS.
- [ ] **Step 4: Owner, Google Cloud console.** One project for personal use (spec section 4):
  1. Create the project. Enable the Gmail API and the Google Calendar API.
  2. Google Auth Platform › Audience: user type External, publishing status Testing, and both work addresses as test users.
  3. Data access: the three scopes in Global Constraints.
  4. Clients: create an iOS client (question 1) with bundle ID `com.fermata-mail.Fermata`.
  5. Put its client ID in `App/project.yml` as `GOOGLE_CLIENT_ID`; nothing else from the page is needed.
- [ ] **Step 5: Commit.** `git commit -m "build(app): take the Google client ID from the project"`

## Task 3.2: OAuth and tokens

`PLAN.md` proof: token-refresh tests with a stub server; **RF-3** for Google: a 400 `invalid_grant` on refresh sets `needsSignIn`. Also **RF3-2**.

**Files:**
- Create: `HTTPTransport.swift`, `GoogleOAuth.swift`, `GoogleTokens.swift`.
- Tests: `StubTransport.swift`, `GoogleOAuthTests.swift`, `GoogleTokensTests.swift`.

**Interfaces** (produced, used by 3.3a and 3.5):

```swift
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}
public struct URLSessionTransport: HTTPTransport { public init(session: URLSession = .shared) }

public struct GoogleOAuthClient: Sendable {
    public static let scopes: [String]                     // the spec's three, in that order
    public init(clientID: String, transport: any HTTPTransport)
    public var callbackScheme: String                      // "com.googleusercontent.apps.<id without suffix>"
    public func authorization(loginHint: String?) -> GoogleAuthorization
    public func exchange(callback: URL, for authorization: GoogleAuthorization) async throws -> GoogleGrant
    public func refresh(_ refreshToken: String) async throws -> GoogleAccessToken
    public func profileAddress(_ token: GoogleAccessToken) async throws -> String   // users.getProfile's emailAddress
}
public struct GoogleAuthorization: Sendable { public let url: URL /* state and verifier internal */ }
public struct GoogleAccessToken: Sendable, Equatable { public let value: String; public let expiresAt: Date }
public struct GoogleGrant: Sendable { public let refreshToken: String; public let accessToken: GoogleAccessToken }
public enum GoogleSignInError: Error, Equatable { case cancelled, denied, stateMismatch, missingScopes, noRefreshToken }

public actor GoogleTokens {
    public init(client: GoogleOAuthClient, refreshToken: @escaping @Sendable () throws -> String?, now: @escaping @Sendable () -> Date = Date.init)
    public func accessToken() async throws -> String      // refreshes when under 60 s remain; one refresh at a time
    public func invalidate()                              // after a 401
}
```

**The flow:**
- **Authorisation URL:** `https://accounts.google.com/o/oauth2/v2/auth` with:
  - `client_id`, `redirect_uri` = `<callbackScheme>:/oauth2redirect`;
  - `response_type=code`, the scopes space-separated, `code_challenge` (S256 of a 64-character verifier from unreserved characters), `code_challenge_method=S256`, a random `state`;
  - `prompt=consent` (so a refresh token always comes back) and `login_hint` when given.
- **Exchange and refresh:** `POST https://oauth2.googleapis.com/token`, form-encoded, with no client secret (an iOS client has none).
- **Profile:** `GET https://gmail.googleapis.com/gmail/v1/users/me/profile`.

- [ ] **Step 1: Write the failing tests.** `StubTransport` answers by method and path from `Fixtures/Gmail/`, and records each request.

  `GoogleOAuthTests`:
  - `authorizationURLCarriesPKCEAndScopes`: every parameter above is present; the challenge is the base64url SHA-256 of the verifier, with no padding.
  - `callbackWithWrongStateIsRefused` (`stateMismatch`)
  - `callbackWithErrorAccessDeniedIsDenied`
  - `exchangeSendsVerifierAndNoSecret`: the form has `code`, `code_verifier`, `redirect_uri`, `grant_type=authorization_code`, and no `client_secret`.
  - **RF3-2** `grantWithoutSendScopeIsRefused`: the token response's `scope` lacks `gmail.send` → `missingScopes`.
  - `grantWithoutRefreshTokenIsRefused` (`noRefreshToken`)

  `GoogleTokensTests`:
  - `refreshesWhenExpiredAndReusesUntilThen`: two calls before expiry make one refresh; one after expiry makes a second.
  - `concurrentCallsShareOneRefresh`: five `accessToken()` calls at once → one token request.
  - **RF-3** `invalidGrantIsNeedsSignIn`: 400 `{"error":"invalid_grant"}` → `BackendError.needsSignIn`.
  - `noStoredRefreshTokenIsNeedsSignIn`
  - `serverErrorIsTransient`: 503 → `.transient`.
- [ ] **Step 2: Run them.** Package tests, FermataSync, `GoogleOAuthTests|GoogleTokensTests`. Expected: compile errors, then FAIL.
- [ ] **Step 3: Implement.** CryptoKit `SHA256` for the challenge. The verifier and state come from `SystemRandomNumberGenerator`.
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0, including the iOS build of `FermataSync`.
- [ ] **Step 5: Commit.** `git commit -m "feat(sync): sign in to Google with OAuth and PKCE"`

## Task 3.3a: Gmail read path, sync

`PLAN.md` proof: recorded JSON tests, including **RF-2** (a history ID too old triggers a full resync without duplicates). Also **RF3-4** and **RF3-5**.

**Files:**
- Create: `GmailClient.swift`, `QuotaPacer.swift`, `GmailModels.swift`, `GmailMessageMapping.swift` (the metadata half), `GmailBackend.swift` (the read half).
- Modify: `Backend.swift` (`MailPolling`), `AccountWorker.swift`.
- Tests: `GmailSyncTests.swift`, and `SyncEngineTests` (`pollsAtTheBackendsInterval`).

**Interfaces:**

```swift
public protocol MailPolling: Sendable { var pollInterval: Duration { get } }   // beside MailBackend
public enum GmailError: Error, Equatable { case notFound, tooLarge }           // tooLarge gets its reason in OutboxRunner (3.4)
public actor GmailBackend: MailBackend, PartFetching, MailPolling {
    public init(accountID: Account.ID, tokens: GoogleTokens, transport: any HTTPTransport = URLSessionTransport(),
                clock: any Clock<Duration> = ContinuousClock())
    public nonisolated let accountID: Account.ID
    public nonisolated var pollInterval: Duration { .seconds(60) }
}
```

`GmailClient` calls `https://gmail.googleapis.com/gmail/v1/users/me/…` with `Authorization: Bearer`, and maps responses as follows:

| Response | Error |
| --- | --- |
| 401 | `tokens.invalidate()`, then one retry; a second 401 is `.needsSignIn` |
| 403, reason `insufficientPermissions` | `.needsSignIn` |
| 403, reason `rateLimitExceeded` or `userRateLimitExceeded`; 429 | `.rateLimited(retryAfter:)` from `Retry-After`, else 30 s |
| 404 from `history.list` | `.cursorInvalid` |
| 400 on a list call with a page token | `.cursorInvalid` |
| other 404 | `GmailError.notFound`: the caller decides |
| other 4xx | `.permanent` |
| 5xx, `URLError` | `.transient` |

**Sync:**
- **Mailboxes:** `users.labels.list`, mapped as call 2.
- **Full pass (no cursor):**
  - `users.getProfile` gives the history ID.
  - `messages.list` returns 500 IDs a page, by label (`ALL`: no label and `includeSpamTrash=false`; `SPAM` and `TRASH`: `includeSpamTrash=true`).
  - For each ID, `messages.get` with `format=metadata` and these headers: From, To, Cc, Reply-To, Subject, Date, Message-ID, In-Reply-To, References, List-Unsubscribe, List-Unsubscribe-Post, List-Id, Authentication-Results. At most 8 requests are in flight, paced (call 6).
  - One `MailChangeSet` per page, with `hasMore` while a page token follows.
- **Incremental:** `history.list` from the cursor's ID, all pages, kept 30 s per start point. Changes are worked out per mailbox:
  - Out: the message was deleted, lost this label, or, for `ALL`, gained `SPAM` or `TRASH`.
  - In: the message was added with the label, or gained it.
  - Still in, flags changed: its metadata is fetched again, and it is upserted.
  - The new cursor is the response's `historyId`.
- **Mapping:** headers become a header block for `HeaderParser.parse`. Then:
  - the date is `internalDate`;
  - the snippet is Gmail's, with HTML entities decoded;
  - read is `!labelIds.contains("UNREAD")` and flagged is `labelIds.contains("STARRED")`;
  - the Message-ID falls back as in call 3.

- [ ] **Step 1: Write the failing tests.** Fixtures: a profile, labels, two list pages, metadata for six messages (one with no Message-ID, in `INBOX` and a user label), history pages, a 404 history, a 400 page token, and a 429 with `Retry-After: 7`.

  `GmailSyncTests`, against `GmailBackend` with `StubTransport`:
  - `labelsBecomeMailboxesWithRoles`: the table in call 2, its order, and no `UNREAD`, `IMPORTANT` or `CATEGORY_*` mailbox.
  - `fullPassPagesWithHistoryIDFromBeforeTheFirstPage`: the cursor after page 1 holds the history ID and the page token, with `hasMore` true; after the last page it holds only the history ID.
  - `metadataBecomesIncomingMessage`: addresses, encoded subject, thread ID, `internalDate`, flags, list headers, authentication, and the entity-decoded snippet.
  - `historyGivesEachMailboxItsChanges`: one history fetch serves Inbox and All Mail. An archive (`labelsRemoved INBOX`) removes the message from Inbox only; a star becomes an upsert with flagged set.
  - **RF-2** `oldHistoryIDIsCursorInvalid`
  - **RF3-4** `expiredPageTokenIsCursorInvalid`
  - **RF3-4** `rateLimitCarriesRetryAfter`: `.rateLimited(retryAfter: .seconds(7))`.
  - `pacerKeepsUnder200UnitsASecond`: 60 metadata calls (300 units) on a `ManualClock` take at least 1 s of clock time, and never more than 200 units start within one second.

  Engine level, with `GmailBackend`, `StubTransport` and an in-memory `AppDatabase`:
  - **RF-2** `historyResetResyncsWithoutDuplicates`: after a first sync and a snooze, history answers 404. The full pass that follows leaves the same message rows and the snooze.
  - **RF3-5** `messageWithoutMessageIDInTwoLabelsIsOneMessage`
  - **RF3-4** `firstSyncResumesAfterTheLastFinishedPage`: the stub fails page 2 once with 503. The next pass asks for page 2 with the stored token, not page 1, and ends with six messages.

  `SyncEngineTests`: `pollsAtTheBackendsInterval`, with a fake backend conforming to `MailPolling` at 60 s on a `ManualClock`.
- [ ] **Step 2: Run them.** Package tests, FermataSync, `GmailSyncTests|SyncEngineTests`. Expected: compile errors, then FAIL.
- [ ] **Step 3: Implement.** `QuotaPacer` is an actor: `spend(_ units: Int) async` sleeps on the injected clock once 200 units have gone in the current second.
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 5: Commit in two parts.**
  1. `git commit -m "feat(sync): let a backend choose its poll interval"`
  2. `git commit -m "feat(sync): sync Gmail labels and history"`

## Task 3.3b: Gmail bodies, inline images and attachments

`PLAN.md` 3.3 (the rest of the read path). Also RF-4 for Gmail's large messages.

**Files:**
- Modify: `GmailBackend.swift` (`fetchBody`, `inlineParts`, `attachment`) and `GmailMessageMapping.swift` (the payload half).
- Test: `GmailBodyTests.swift`.

**Behaviour** (call 7):
- `fetchBody` makes one `format=minimal` call for `sizeEstimate`, then a `format=raw` call (base64url) or a `format=full` call.
- From `format=full` it rebuilds `multipart/mixed`:
  - the original headers, without `Content-Type` and `Content-Transfer-Encoding`;
  - each `text/plain` and `text/html` part that has no filename, with its own `Content-Type` and base64 content. A text part that comes with an `attachmentId` is fetched with `messages.attachments.get`.
  - Every other part goes in `omittedAttachments`, with its filename, type, `body.size` and IMAP section.
- `inlineParts` follows the phase 2 limits: Content-ID image parts, no SVG, 2 MiB each, 10 MiB in all.
- `attachment(partRef:)` finds the part by IMAP section (call 7) and returns `body.data` or `attachments.get`. A missing part is `.permanent`.

- [ ] **Step 1: Write the failing tests** (`GmailBodyTests`):
  - `smallMessageIsFetchedRaw`: the parsed plain text and HTML match the fixture's raw message.
  - `largeMessageKeepsTextAndListsTheRest`: a 30 MB `sizeEstimate`, a text part, an HTML part and a PDF. The body has both texts, and the PDF is listed with section "2" and its size. No `attachments.get` call is made.
  - `imapSectionsFindGmailParts`: "1" in a single-part message is the root; "2.1" is the second child's first child.
  - `attachmentByPartRefDecodesBase64URL`
  - `inlineImagesFollowTheLimits`: an SVG and a 3 MiB image are left out.
- [ ] **Step 2: Run them.** Package tests, FermataSync, `GmailBodyTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 5: Commit.** `git commit -m "feat(sync): fetch Gmail bodies and attachments"`

## Task 3.4: Gmail write path and send

`PLAN.md` proof: recorded JSON tests; **RF-1** for the API send. Also **RF3-1**.

**Files:**
- Modify: `GmailBackend.swift` (`apply`, `send`); `OutboxRunner.swift` (the failure reason for `GmailError.tooLarge`).
- Test: `GmailWriteTests.swift`.

**`apply`** (IDs are deduplicated; `batchModify` takes up to 1,000):

| Action | Gmail |
| --- | --- |
| `setSeen(true)` / `setSeen(false)` | `batchModify` removes / adds `UNREAD` |
| `setFlagged` | `batchModify` adds or removes `STARRED` |
| `move` to `ALL` (archive) | `batchModify` removes `INBOX` |
| `move` to `TRASH` (delete) | `messages.trash` for each ID |
| `move` to `SPAM` | `batchModify` adds `SPAM` and removes `INBOX` |
| `move` to a user label | `batchModify` adds the label and removes `INBOX` |
| `move` to `INBOX` | `messages.untrash` for each, then `batchModify` adds `INBOX` and removes `SPAM` |
| `move` to `SENT` or `DRAFT` | `.permanent` (`OutboxFailure.notSupported`) |
| `saveDraft` | update the draft found by Message-ID, else create it (call 9), through the upload endpoint as `message/rfc822` |
| `deleteDraft` | delete every match; none is done |

A 404 for one message in a trash or move means it is already gone: it is skipped, as in RF2-4.

**`send`:**
1. `messages.list` with `labelIds=SENT` and `q=rfc822msgid:<id>`. A hit returns that ID, and nothing is sent.
2. Otherwise the bytes gain a `Bcc:` header for the recipients not in To or Cc, written as `MIMEBuilder` writes addresses and placed before the header block's blank line.
3. Then `POST https://gmail.googleapis.com/upload/gmail/v1/users/me/messages/send?uploadType=media`.
4. A 413, or a 400 that says the message is too large, is `.permanent(GmailError.tooLarge)`. Its reason reads "This message is larger than Google accepts (25 MB)."

- [ ] **Step 1: Write the failing tests** (`GmailWriteTests`):
  - `archiveRemovesTheInboxLabel`
  - `deleteTrashesEachMessageOnce`: the same ID from Inbox and All Mail makes one trash call.
  - `readAndStarAreLabelChanges`
  - `goneMessageIsSkipped`
  - `draftIsUpdatedNotDuplicated`: a second save with the same Message-ID makes `drafts.update`, not `drafts.create`.
  - `deleteDraftWithNoneIsDone`
  - **RF-1** `sentCopyFoundMeansNotSentAgain`: the search finds the Message-ID, so no upload request is made.
  - **RF3-1** `bccRecipientIsInTheUploadedHeaders`: the uploaded bytes have `Bcc: Ana <ana@example.test>`, and the To line is unchanged.
  - `tooLargeIsPermanentWithGooglesLimit`
- [ ] **Step 2: Run them.** Package tests, FermataSync, `GmailWriteTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [ ] **Step 5: Commit.** `git commit -m "feat(sync): archive, flag, draft and send through Gmail"`

## Task 3.5: Add Google account

`PLAN.md`: the Add Google account flow in Accounts settings, with the "needs sign-in" state and signing in again. Also **RF3-2** and **RF3-3**.

**Files:**
- Create:
  - `FermataScreens/Settings/AddGoogleAccountModel.swift` and its tests;
  - `App/Fermata/Settings/GoogleWebAuthenticator.swift` and `AddGoogleAccountSheet.swift`.
- Modify:
  - `SyncController`: Google accounts get a `GmailBackend` with `GoogleTokens` over the Keychain's `.refreshToken`, and none while the build has no client ID; `add(_:refreshToken:)`; `signInAgain(_:refreshToken:)`;
  - `StoreLauncher.open(at:keychain:googleClientID:)`;
  - `FermataApp`, which reads `FermataGoogleClientID`;
  - `AccountsSettings`: an "Add Google account…" button beside iCloud's, and "Sign in again" opens the Google sheet for Google rows.

**Interfaces:**

```swift
@Observable public final class AddGoogleAccountModel: Identifiable {
    public enum State: Equatable { case ready, signingIn, failed(String), added(Account.ID) }
    public typealias Authorize = @Sendable (_ url: URL, _ callbackScheme: String) async throws -> URL  // throws GoogleSignInError.cancelled
    public init(controller: SyncController, client: GoogleOAuthClient?, signingInAgain: Account? = nil, authorize: @escaping Authorize)
    public func signIn() async
}
```

`signIn()` runs these steps; the first that fails ends with its message:
1. Authorise, with `login_hint` when signing in again.
2. Exchange the code.
3. Read the profile's address.
4. Check it:
   - when signing in again, it must be the account's own address;
   - otherwise, it must not be an account already added.
5. Save the refresh token, then the account (call 12), then start syncing.

Cancelling returns to `ready` with no message.

**Copy:**

| | Text |
| --- | --- |
| Title | "Add Google account" |
| Title, signing in again | "Sign in to Google again" |
| Button | "Sign in with Google…" |
| Help | "Fermata asks Google for permission to read, organise and send your mail, and to manage your calendar events. Your sign-in is kept in this Mac's Keychain." |
| Denied | "Google didn't give Fermata access." |
| Missing scopes | "Fermata needs every permission Google asked about. Sign in again and leave them all ticked." |
| Wrong account | "You signed in as {address}. To sign this account in again, choose {account address} at Google." |
| Already added | "This Google account is already added. To renew its sign-in, choose Sign in again." |
| No connection | "Couldn't reach Google. Check your connection and try again." |
| Keychain failure | "Couldn't save the sign-in in the Keychain. Try again." |
| No client ID | "This copy of Fermata isn't set up for Google sign-in." |

**`GoogleWebAuthenticator`** wraps `ASWebAuthenticationSession(url:callback: .customScheme(_:))`:
- it shares Safari's session (`prefersEphemeralWebBrowserSession = false`, question 3);
- it presents from the Settings window;
- a user cancel becomes `GoogleSignInError.cancelled`.

- [ ] **Step 1: Write the failing tests** (`AddGoogleAccountModelTests`). They use the file-based test Keychain from `AppTestStores`, a stub `authorize` that returns a callback URL, and `StubTransport` for the token and profile calls.
  - `addsTheAccountWithItsRefreshToken`:
    - the provider is `.google`, the service "Google Workspace", the label "Example" (for `ana@example.test`);
    - the Keychain's `.refreshToken` holds `1//test-refresh`;
    - the state is `added`.
  - `gmailAddressIsCalledGmail`
  - **RF3-2** `missingScopesSavesNothing`: no account, no Keychain item.
  - **RF3-3** `signingInAgainAsSomeoneElseIsRefused`: the stored token is unchanged, and the account still needs signing in.
  - `signingInAgainReplacesTheTokenAndSyncs`: the status is `.ok`.
  - `alreadyAddedIsRefused`
  - `cancelReturnsToReady`
  - `noClientIDSaysSo`

  `SyncControllerTests`: `googleAccountGetsAGmailBackend`.
- [ ] **Step 2: Run them.** Package tests, FermataScreens, `AddGoogleAccountModelTests|SyncControllerTests`. Expected: FAIL.
- [ ] **Step 3: Implement the model and the controller; then the sheet, the authenticator and the settings rows.**
- [ ] **Step 4: Run `scripts/check.sh`.** Expected: exit 0. The App target still imports no networking API.
- [ ] **Step 5: Commit in two parts.**
  1. `git commit -m "feat(screens): add and sign in Google accounts"`
  2. `git commit -m "feat(app): Google sign-in in Accounts settings"`
- [ ] **Step 6: Live check (owner).**
  - Add both work accounts. Google's page shows Fermata's name, the three permissions and an unverified-app warning; the first sync starts.
  - Revoke Fermata at myaccount.google.com › Security › Third-party apps. Within a minute the row says "Needs sign-in", the account's mail stays, and the other accounts keep syncing (RF-3).
  - Sign in again. If Google refuses the redirect at the first sign-in, stop and use question 1's fallback.

## Task 3.6: Publish the OAuth project unverified

`PLAN.md`: once sign-in works, publish to stop the seven-day expiry. Owner, in the console. Not code.

- [ ] **Step 1: Owner.** Google Auth Platform › Audience › Publish app. Google shows the unverified-app warning at sign-in from then on, and caps the project at 100 new users for its lifetime (spec section 4).
- [ ] **Step 2: Owner.** Sign both accounts in again once. Their new refresh tokens don't expire after seven days.
- [ ] **Step 3:** Record the date in spec section 4.

## Done-when check

`PLAN.md`: both work accounts sync in the unified inbox and work mail has moved over.

- [ ] Run `scripts/check.sh`. Expected: exit 0.
- [ ] **Owner, live:** both accounts finish their first sync. The Inbox and one label match Gmail on the web in count, and All Mail holds the archived mail.
- [ ] **Owner, live:** in Fermata, archive, flag, mark unread and delete one message each. Gmail on the web shows each change. Make the same four changes on the web; Fermata shows them within a minute.
- [ ] **Owner, live:** send from each account to yourself with a Bcc to another address. It arrives once at each, Sent holds one copy, and the Bcc address isn't visible to the To recipient.
- [ ] **Owner, live:** with Wi-Fi off, archive two Google messages and send one; quit. Reconnect and relaunch: each applies, and the message arrives once.
- [ ] **Owner, live:** with Wi-Fi off, search for a word from an old Google message's body: it is found.

The final review of the branch (2026-12-03) added these checks.

- [ ] **Owner, live (RF-1):** Gmail keeps the Message-ID Fermata uploads on `messages.send` and on `drafts.send`. Send from Fermata: the message shows once, and a send retried after a dropped connection doesn't go out twice.
- [ ] **Owner, live:** a message sent from Fermata after its draft autosaved to Gmail shows once in Fermata, in Sent and All Mail, not twice. It goes by `drafts.send`, which takes the new text and the Bcc recipients. Change the text after the draft has reached Gmail, add a Bcc, and send: the recipient gets the changed text, the Bcc recipient gets it too, and Gmail's Drafts no longer holds it. Then `log show --last 10m --predicate 'subsystem == "com.fermata-mail.Fermata" AND category == "Gmail"'` shows no "drafts.send found no draft" line; one means Gmail refused `drafts.send` and the message went by `messages.send`, which leaves the old duplicate risk.
- [ ] **Owner, live:** a message drafted in Gmail's web app for more than a minute, then sent there, shows once in Fermata.
- [ ] **Owner, live:** a reply to a message whose Message-ID contains '+' (Gmail's own IDs often do) stays in its thread, in Gmail and in Fermata.
- [ ] **Owner, live:** open a Gmail message larger than 1 MiB, and one with inline images. Check the text, the listed attachments and the images.
- [ ] **Owner, live:** Add Google account and Sign in again share Safari's session, signing in again starts at the account's address (`login_hint`), and Google's page appears over the Add Google account sheet.
- [ ] **Owner, live:** note the real shape and wording of Google's refusal of a send over 25 MB (400 or 413), and of `batchModify` with an ID that is gone. Where either differs from its fixture, change the fixture and `GmailClient.error(for:)` to match.
- [ ] **Owner, live:** a history record's `message.labelIds` are the labels after the change. Trash one message and mark another as spam on the web, and note which labels Gmail keeps on each. The code assumes user labels and SENT stay; Fermata should show each message in Trash or Spam only.
- [ ] **Owner, live:** a working day of Google and iCloud mail in Fermata only. Then run phase 2's deferred live checks (its "Done-when check"), and sign off phase 2, then phase 3.
- [ ] Record the outcome under "Done-when result".

## Execution notes

Not started.
