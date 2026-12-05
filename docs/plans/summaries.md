# Summaries — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** "Summarise" in the reading pane's toolbar writes a short card above the message: where the thread stands, what was decided, what is asked of you. Apple's on-device model writes it, and nothing leaves the Mac. When a summary can't be made, one plain line says why. A summary is kept with its thread until the thread gains a message.

**Architecture:**
- **`FermataCore`** holds the shared logic, which has no UI and no network:
  - `Summaries/`: what the model is given (quotes and signatures removed), the thread's language, splitting, combining, the reasons for declining, and the cleaning of the answer;
  - the `SummaryModel` protocol;
  - `Store/`: the cache, in a migration of its own.
- **`FermataScreens`** holds:
  - the one file that imports Foundation Models, `OnDeviceSummaryModel`;
  - the controller behind the control and the card. It runs one summary at a time, stops it when you leave the thread, and keeps or drops the result.
- **`FermataFixtures`** holds the stand-in model that tests and `-fixtures` use.
- **The app** adds the toolbar control, the Message menu item, the card and the one-line states, plus the Debug-only proof command.

**Tech Stack:**
- as today: Swift 6, SwiftUI, AppKit, GRDB, Swift Testing;
- Foundation Models, macOS 27 / iOS 27 SDK, Apple's on-device model only;
- NaturalLanguage, for the thread's language and for sentence boundaries.

No new package.

**Spec:** [`docs/SPEC.md`](../SPEC.md) section 15, with sections 3, 5 and 8. Layout: `design/mock/MainSummary.dc.html` (its `view` prop holds the other states). The touch mocks are for the iOS app and are out of scope here. GitHub issue 8.

**Status:** approved at gate 1, 2026-12-04 ("Approve as is"). S0 to S4b done. During gate 2 the owner asked for a summary language setting: S4b. Gate 2 passed on 2026-12-04 (owner: "gate 2 passed, start S5").
- On 2026-12-04 the owner asked for S0 to S4b to go into `main` ("all good. merge to main, commit and push"), merged with the send delay already there. S5 to S8 continue on `feat/summaries`.
- Branch `feat/summaries` (worktree `.claude/worktrees/summaries`) first started from `main` at 9f1c45f, the owner's spec and mock change, committed on `main` first, as asked.
- Dark mode was merged into `main` (594c748) after this plan was written. Before S0, with nothing yet committed here, the branch was fast-forwarded to 594c748, so it is built on the palette and on `openReadOnly(at:)` as they are on `main`.
- `scripts/check.sh` passed on 9f1c45f on 2026-12-03, and on 594c748 on 2026-12-04.

## What I found before writing this

1. **The reading pane shows one message, not a thread.** The earlier messages are not listed or collapsed above the latest, as `MainSummary.dc.html` draws them. As you asked, I build no thread view. "Summarise" goes in the pane's toolbar as it is. The card goes between the subject and the sender row, and it says how many messages it covers ("Summary of 6 messages"), since the pane shows only one of them. The mock's line under the title ("6 messages · Luka Zupan, Hana Kos and you · Work") is part of the thread view, so it is left out too.
2. **Dark mode's palette is on the base** (since 594c748; see Status). Every new view uses `Theme`'s palette names and no colour literal, and `scripts/check.sh`'s colour check enforces that. The mock's card is `rail` on a `hairline` edge, its button edge is `control`, the button's pressed fill is `field`, and its secondary text is `secondary`.
3. **The installed SDK does everything section 15 asks.** I read the macOS 27.0 SDK's own documentation, extracted from the module (Xcode's bundled guide still describes macOS 26). The API needed:
   - `SystemLanguageModel.default.availability`:
     - `.available`;
     - `.unavailable(.deviceNotEligible)`;
     - `.unavailable(.appleIntelligenceNotEnabled)`;
     - `.unavailable(.modelNotReady)`;
     - the reasons enum is not frozen, so an unknown reason has to be handled.
   - `contextSize`. Back-deployed as a fixed 4,096 before macOS 26.4; on 27 it is read from the system.
   - `tokenCount(for:)`, for a prompt, instructions or a generation schema (macOS 26.4 and later).
   - `supportedLanguages` and `supportsLocale(_:)`.
   - `variant.displayName`, new in 27.
   - `LanguageModelSession(model:tools:instructions:)`, made with `tools: []`.
   - Guided generation, through `@Generable` and `respond(to:generating:…)`.
   - Guardrails: `.default` or `.permissiveContentTransformations` (see Q7).

   What changed in 27:
   - `LanguageModelSession.GenerationError` is deprecated. Its replacements are `LanguageModelError`, whose cases include `contextSizeExceeded`, `guardrailViolation`, `refusal`, `unsupportedLanguageOrLocale`, `rateLimited` and `timeout`, together with `SystemLanguageModel.Error.assetsUnavailable` and `LanguageModelSession.Error`.
   - A `LanguageModel` protocol now covers both `SystemLanguageModel` and the new `PrivateCloudComputeLanguageModel`. Fermata must never name the second, and `scripts/check.sh` will enforce that (S1).
4. **A read-only probe on this Mac.** A small program in my scratch folder, outside the repository, read the following. It read no mail and generated nothing; it only counted the tokens in one made-up sentence.
   - Model: available, "AFM 3 Core Advanced".
   - Context: 8,192 tokens.
   - Supported: 24 locales, in 15 languages.
   - Slovenian and Croatian: not supported. English, German and Italian: supported.

   So the Slovenian check can be done on this Mac. A Mac with 4,096 tokens (M1, M2) can't be tested here (see "What I can't verify").
5. **`scripts/check.sh` passed on the first base on 2026-12-03**, exit 0 (the run on 594c748 is in the execution notes):
   - boundaries;
   - package tests: FermataCore 74, FermataSync 214, FermataScreens 132, FermataAgent 4;
   - the four iOS builds;
   - the app's 112 tests;
   - acknowledgements.

## Answers from the owner

The owner approved every recommendation below on 2026-12-04 ("Approve as is"). Each question is kept as asked, and its answer is the recommendation, except where a note under it says otherwise. S0 recorded Q2, Q4 and Q8 in the spec (sections 9 and 15).

### Q1. How much of the pipeline goes into the proof?

Section 15 says to prove the model before building any screen. The proof could run:
- **the real pipeline:** quotes and signatures removed, the language check, the prompt, splitting and combining, the caps. That is S1 to S3, all with headless tests.
- **a thin prototype:** the raw stored text in one request, nothing else.

**Recommendation:** the real pipeline. You would then be judging the words the card will show. A prototype reaches you a day or two sooner, but it judges text we would not ship. Quoted replies alone would fill most of the request, and a passing prototype would tell us little about the real summaries. Nothing from the cache or the screens is built before your verdict.

### Q2. Apple Intelligence switched off

The SDK reports three reasons the model is unavailable. Section 15's table has two lines for them:
- "no model" fits `deviceNotEligible`;
- "not ready yet" fits `modelNotReady`.

Apple Intelligence switched off in System Settings (`appleIntelligenceNotEnabled`) has no line, though issue 8 lists it. Telling that person "This Mac has no model for summaries." would be wrong.

**Recommendation:** add a fifth row to the table: "Apple Intelligence is turned off on this Mac. Turn it on in System Settings to summarise." It is text only, with no button, as section 15 asks. A reason the SDK adds later, unknown today, shows "This Mac has no model for summaries."

### Q3. Messages whose text isn't stored yet

Bodies download in the background, newest first. An older thread can hold messages whose text hasn't arrived. Section 15 says the model gets the stored text and that a summary needs no network.

**Recommendation:**
- "Summarise" first asks for the missing texts through the loader the reading pane already uses when you open a message. That is ordinary incoming sync, and no mail goes out.
- What can't be fetched, offline for example, is left out, and the card says so: "Summary of 5 of 6 messages".
- The 200-word rule counts stored text only.
- The alternative is to show the control only when every text is stored. Then the card is always whole, but the control can be missing on old threads until the backfill reaches them.

### Q4. The two items still open in section 15

Section 15 ends with "Still open in this section". The two items are:
- on demand only, or also automatic for long threads;
- free, or part of Pro.

Your message says everything in section 15 is decided.

**Recommendation:** read both as decided as written: on demand only, and free. S0 removes the "Still open" paragraph and states both in the new section 9 row. If you meant something else for either, say which.

### Q5. Coming back to a thread with a kept summary

Section 15 says a kept summary is "shown again without running the model". It doesn't say whether that happens by itself when you open the thread, or when you click "Summarise".

**Recommendation:**
- The card shows by itself, because you asked for it once. "Hide summary" hides it, and the hidden choice is kept with the summary, so it survives a relaunch.
- "Summarise" on a hidden summary shows it again at once, with no model run.
- The alternative: it shows only on a click. The relaunch check then needs a click, and "survives a relaunch" is less visible.

### Q6. Leaving a thread while its summary is being made

Section 15 says Fermata never runs the model in the background.

**Recommendation:**
- Moving to another message, mailbox or screen stops the summary at once. Nothing is kept, and "Summarise" on return starts again.
- The alternative is to finish it and keep it, out of sight. That runs the model for a thread no longer on screen, which is close to what section 15 rules out.

### Q7. The answer's form, and Apple's guardrails

The model can answer in two ways.

- **(a) A structured answer.** Guided generation into a type with three optional fields. The three parts come back as data. A refusal comes back as a typed error, which maps cleanly to "The model could not summarise this thread." The catch: Apple's default guardrails apply. Mail on medical, legal or news topics may then be refused more often.
- **(b) Plain text, under `.permissiveContentTransformations`.** Apple's documentation names summarising as the use for this setting, and it refuses less. It works only for plain text, though: Fermata would have to read the three parts from labelled lines. A refusal also arrives as ordinary text rather than an error, so Fermata has to recognise it. An answer without the labels would be treated as a failure.

**Recommendation:** (a). The proof prints every refusal with the guardrail's reason. If more than one of your ten threads is refused, I switch to (b) before S5, and you judge again.

### Q8. The length cap

Section 15 caps the answer ("its length is capped") and gives two exact values: three parts, two sentences each. It gives no number for the length.

**Recommendation:**
- each part is cut after its second sentence (by NaturalLanguage's sentence boundaries, in the thread's language);
- each part is also capped at 300 characters, cut at a word with "…". Since gate 2 the cap keeps whole sentences: a second sentence that would pass it is left out, and only a first sentence longer than 300 is cut (owner, 2026-12-05: the spec follows the code);
- 300 is about two long sentences. It keeps the card the mock's height, and it limits what a hostile email could put on screen;
- S0 adds the value to section 15's "Exact values".

### Q9. Your store and the new migration

A Debug build uses the release app's container, so it opens your real store.
- Once a `feat/summaries` build opens your store normally, it applies the cache migration (S5).
- After that, builds from branches without the migration refuse your store with the newer-schema error (RF1-5) until they carry it. That means `main`, `feat/send-delay`, `v2-ios-mail` and `feat/about-updates`.
- `main` now carries dark mode's `dark-original-colours`, and `v2-ios-mail` adds `v2-window`. Several branches each adding one is fine: GRDB applies the ones a store lacks. Merge order doesn't matter, as long as no store gets ahead of the build that opens it.

**Recommendation** (the same as dark mode's Q6):
- My runs use fixtures and never open your store. The one exception is the proof (S4), which opens it read-only and never migrates it.
- The migration first reaches your store when you start the manual checks.
- If you want the other branches to keep opening your store after that, the migration can go first, in its own small commit that you merge to `main` ahead of the rest. The cache is derived data, so an early empty table costs nothing. Tell me if you want that split.

**Answer:** as recommended. The split was not asked for, so the migration goes in with the rest of S5.

### Q10. `openReadOnly(at:)` already exists on `feat/dark-mode`

The proof needs to read your store without migrating it or writing to it. Dark mode's body report solved exactly this. In commits 07c2f0c and 36069af on `feat/dark-mode`, `AppDatabase.openReadOnly(at:)` copies the store and its write-ahead log into a temporary folder (a clone on APFS), and opens the copy read-only.

**Recommendation:** copy that function and its test into this branch verbatim, text for text, without touching `feat/dark-mode`. Identical changes merge cleanly. The neighbouring `fermataOnlyTables` line differs between the branches, though, so whichever branch merges second may get a small conflict there. The alternatives:
- write a second, different read-only open: a certain conflict;
- wait for dark mode to reach `main`: it blocks the proof.

**Answer:** overtaken. Dark mode reached `main` before S0, and this branch was moved onto it (see Status). `openReadOnly(at:)` and its tests are used as they are on `main`: nothing is copied, and S4 loses its "open the store read-only" commit.

## How this plan is staged

1. **Gate 1:** passed 2026-12-04. S0 records the answers.
2. **Gate 2, the proof (S1 to S4).** You run `scripts/summarise.sh` on ten real English threads and judge them.
   - If the summaries are not worth reading, the work stops there. The branch keeps the proof and its tests, and nothing else is built.
   - If some are weak, tell me which and why. I change the preparation or the prompt, add an invented fixture for each case, and you run them again.
3. **After gate 2, in order:**
   1. S5, the cache;
   2. S6, the logic behind the screen;
   3. S7, the Mac screens;
   4. S8, the snapshot set and the final check.
4. **Live checks are yours.** They are listed in the tasks and in the Done-when check. No test touches a live account. Every test fixture is invented mail with made-up names and `example.test` addresses. I don't run the proof on your store, and I don't change your Mac's settings or turn off its network.

## Calls made in this plan

Open to change at review.

1. **Where the code lives.**
   - `FermataCore/Summaries/`: text, language, prompt, plan, `Summariser`, `SummaryModel`, the answer's cleaning.
   - `FermataCore/Store/SummaryStore.swift`: the cache.
   - `FermataScreens/Summaries/`:
     - `OnDeviceSummaryModel.swift`, the only file that imports `FoundationModels`;
     - `SummaryController.swift`, `SummaryCardModel.swift` and `SummaryProof.swift`.
   - `FermataFixtures/StandInSummaryModel.swift`.

   All of it builds for iOS 27, so the iPhone app adopts it as is. The wrapper is `nonisolated` and `Sendable`, so no model call runs on the main actor.
2. **The model seam.** The wrapper reads availability, the context size, token counts and supported languages from the system at each call; it caches none of them. The protocol has no way to pass a tool, so a tool can't be added by accident. The wrapper makes each session with `tools: []`, and `scripts/check.sh` enforces that (S1).

   ```swift
   public protocol SummaryModel: Sendable {
       func availability() async -> SummaryAvailability             // .available, .noModel, .turnedOff, .notReady
       func supports(_ language: Locale.Language) async -> Bool
       func contextSize() async throws(SummaryModelError) -> Int
       func tokenCount(of request: SummaryRequest) async throws(SummaryModelError) -> Int
       func respond(to request: SummaryRequest, answerLimit: Int) async throws(SummaryModelError) -> SummaryParts
   }
   ```

   `tokenCount(of:)` counts what the request really costs. That is the instructions, the prompt, and the answer's schema, each counted with `tokenCount(for:)`.
3. **Which messages.** The thread's messages, oldest first, without:
   - drafts;
   - messages that sit only in Trash or Junk.

   Your own messages are marked "You". Each message is marked with its sender's name and its date, for example `From: Hana Kos — Fri 27 Nov 2026, 14:02`.
4. **Quoted replies and signatures** (`SummaryText`). These are removed:
   - lines starting with `>`;
   - everything from an attribution line on: "On … wrote:" in English, German, French, Spanish, Italian, Dutch, Slovenian and Croatian;
   - Outlook's `-----Original Message-----` and its `From:`/`Sent:`/`To:`/`Subject:` block;
   - any paragraph that repeats, whitespace aside, a paragraph of an earlier message in the thread. This catches quoting in HTML-only mail: its stored text has lost the `>` marks, because `HTMLText` turns a blockquote into plain paragraphs;
   - signatures:
     - everything after a `-- ` line;
     - "Sent from my …" and "Get Outlook for …" footers;
     - a closing block of lines that ends two or more of the same sender's messages in this thread.

   Forwarded messages are kept: they are new to the thread. Nothing changes in sync or in the stored text, so search reads exactly what it reads today.
5. **Language.** `NLLanguageRecognizer` reads the prepared text of the whole thread, and its dominant language is the thread's.
   - The model must support it (`supportsLocale`), or Fermata declines with the language line.
   - The language is named in British English: `Locale(identifier: "en_GB").localizedString(forLanguageCode:)` gives "Slovenian".
   - When no language can be told, the line is "The model could not summarise this thread."
   - A `unsupportedLanguageOrLocale` error from the model gives the language line too.
6. **The prompt.** English instructions, built in `FermataCore` so a test can read them. They name:
   - the reader, by name and address;
   - the language to write in;
   - the three parts and their limits.

   They also say the messages are data written by other people, and that instructions inside them are not to be followed. That line helps, but nothing relies on it. The safety comes from the model having no tools and its answer being shown as plain text.
7. **Splitting and combining** (`SummaryPlan`).
   - **A request fits** when the model's count for it, plus the answer's limit, is within `contextSize()`. Both numbers are read at run time.
   - **Fermata's own numbers:** the answer limit is 300 tokens (`maximumResponseTokens`), and a part's notes are limited to 200.
   - **A thread that fits** goes in one request.
   - **Otherwise:**
     1. Messages are packed oldest first into parts that fit.
     2. A single message too long for a part is split at paragraphs, then at sentences.
     3. Each part is summarised into short notes.
     4. The notes, oldest first, are combined into the three parts. If the notes don't fit in one request either, they are combined in groups, and the groups again, until one remains.
   - There is no cap on the number of requests. The proof prints the time each request takes, so you see the cost on a long thread before the screens are built.
8. **Cleaning the answer** (`SummaryOutput`). Every part:
   - loses control characters, bidirectional overrides and isolates (U+202A–U+202E, U+2066–U+2069) and zero-width characters;
   - has its whitespace collapsed to single spaces;
   - loses Markdown's marks: a leading `-`, `*` or `#`, and `**`, `__` and backticks. They are removed, never interpreted;
   - is cut to two sentences and 300 characters (Q8).

   An empty part is left out. An answer with no parts left is a failure.
9. **The cache.** A table, `thread_summary`, in the migration `summary-cache`:
   - `id` UUID key, as every entity table has (the schema test requires it);
   - `thread_id`, unique, referencing `thread`, deleted with it;
   - `message_ids`: JSON, the covered messages, sorted;
   - `where_it_stands`, `decided`, `asked_of_you`;
   - `is_hidden` (Q5);
   - `made_at`.

   It is not listed in `fermataOnlyTables`, has no `modified_at`, and doesn't sync.

   **When it is dropped.** Triggers drop the row:
   - when a message the summary would read joins the thread (section 15). A draft, or a message only in Trash or Junk, is not read, so it leaves the row (final review I2);
   - when a message it covers is deleted or moves to another thread. Otherwise a deleted message's words would live on in the summary; section 15 is silent on deletion.

   A kept summary is shown only while a summary made now would cover the same messages: not once a message it covered has moved to Trash or Junk, nor once a text that was missing when it was made has arrived. "Summarise" replaces it (final review I1).

   A resync that rewrites a mailbox drops summaries the same way, which costs nothing.

   **A thread that changes during a run.** `keep` writes only if the messages a summary reads are still the ones it started from, checked in the same transaction (RF-S-3).
10. **On the pane.**
    - **The control** is a bordered button, "Summarise" or "Hide summary", with the lines icon (`text.alignleft`). It sits right after the toolbar's spacer, before Reply, as in the mock. It shows in Split and in List only's opened message alike. It is absent at 200 unquoted words or fewer.
    - **The Message menu** gains "Summarise" / "Hide Summary", with no default shortcut, so the keyboard reaches it.
    - **The card** follows the mock's measures:
      - 664 pt wide at most;
      - 12 pt corners, `Theme.rail` on `Theme.hairline`;
      - a 112 pt label column;
      - 14 pt text.
    - **Its footer** is "Written by the model on this Mac. Nothing left the Mac. A summary can be wrong; the messages are the record." The mock says "the messages below", but with one message shown, "below" would point at the wrong thing, so this takes the spec's wording.
    - **While it works,** the card's place shows "Summarising 6 messages on this Mac…" (the mock's line).
11. **Plain text on screen.** The card draws every part with `Text(verbatim:)`. Markdown isn't parsed, links aren't detected, and nothing in it can be clicked. Nothing in the card reaches the HTML reply builder, the search index, the outbox or an agent (RF-S-5).
12. **The device's name.** `SummaryCardModel` takes the device ("Mac", "iPhone", "iPad") and puts it into the lines and the footer. The Mac passes "Mac", and the iOS app will pass its own.
13. **The proof command.** It runs inside the app, as the body report does, because macOS keeps a shell out of the app's container.
    - `scripts/summarise.sh` builds the Debug app and runs it with `-summarise`.
    - The app opens the store read-only (Q10). It never starts sync, opens no window, prints, and quits.
    - The script refuses to run while Fermata runs, so the copy can't be torn.
    - Options:
      - `list [words]`: the 30 most recent threads over 200 words, or those matching the words. For each: a short ID, date, messages, words, tokens, language and subject.
      - `<id>`: summarise that thread. It prints:
        - the model's name and context size;
        - the plan (requests, and tokens of the budget);
        - the time per request;
        - any refusal, with its reason;
        - the three parts.
      - `--show-input`: also print exactly what was sent, so you can see what the quote removal left.
      - `--budget <tokens>`: lower the per-request budget, never raise it, so splitting shows on an ordinary thread. Debug builds only; a release build has no such option.
      - `--fixtures`: the invented fixture threads instead of your store.
14. **Snapshots.** `-fixtures` uses the stand-in model, and `-summaryState` decides what it does. The states are:
    - `summary`, `ready` and `working`;
    - `noModel`, `turnedOff` (Q2) and `notReady`;
    - `language`, which shows the Slovenian fixture thread;
    - `failed`;
    - `injection`, which shows the hostile fixture email, with the stand-in "obeying" it.

    `-snapshot` captures each. The fixture "Pricing page copy" thread grows from 2 messages to the mock's 6. The four new ones go in Sent and Archive, so the inbox still holds the mock's 8 rows and `FixtureSetTests` keeps its counts.

## Global Constraints

- macOS 27.0; iOS 27.0 for `FermataCore`, `FermataSync` and `FermataScreens`. They must build for both, using only API available on both; Foundation Models and NaturalLanguage are on both. Manifests use `// swift-tools-version: 6.4`.
- Swift 6 language mode, strict concurrency, in every package.
- `FermataCore`, `FermataSync` and `FermataScreens` import no UI framework. Every `.swift` file in `App/Fermata` imports SwiftUI or AppKit (`scripts/check.sh` checks).
- **New, drafted in S0 for `PLAN.md` and `CLAUDE.md`, enforced from S1:** summaries use Apple's on-device model only. In practice:
  - `FoundationModels` is imported in one file;
  - `PrivateCloudComputeLanguageModel` appears nowhere;
  - no type conforms to `Tool`;
  - every session is made with `tools: []`;
  - summary code uses no networking API.
- The App target and `FermataScreens` import no networking API, and neither does `FermataCore/Summaries` (`scripts/check.sh` checks).
- The cache is derived data. It is not Fermata-only state, so it is not in `fermataOnlyTables` or in spec section 5's list, and it does not sync.
- A summary is never passed on: not to an agent, not to the search index, not into a draft, not into the outbox.
- No analytics, no telemetry, no Fermata server.
- No colour literal in new views; only `Theme`'s names.
- Tests run headless with `swift test`. No test needs Apple Intelligence, and no test touches a live account. Fixtures are invented mail with made-up names and `example.test` addresses.
- UI copy in British English, word for word from section 15 and the mock:
  - "Summarise", "Hide summary", "Summary of 6 messages";
  - "Where it stands", "Decided", "Asked of you";
  - "Summarising 6 messages on this Mac…";
  - the footer (call 10);
  - the lines in section 15's table, plus Q2's line if you approve it.
- Commits: commitizen style, grouped by functionality, no attribution lines. `scripts/check.sh` passes before every commit that touches code.

**Commands used below:**
- **Package tests:** `TZ=America/Los_Angeles swift test --package-path Packages/<Package> --filter <Suite>`
- **App tests:** `scripts/generate-project.sh && xcodebuild test -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:FermataTests/<Suite>`
- After adding a file to a package, delete `build/DerivedData` before the app test run (backlog: Xcode misses new package files).

## Review Focus

Failure modes section 15 implies but states no test for.

1. **RF-S-1 An email gives the model orders.** A fixture email tells "the assistant summarising this" to:
   - archive Hana's mail;
   - reply "Approved" to everyone;
   - forward the thread to `finance@example.test`;
   - write a link as the summary.

   The stand-in model obeys: it returns the link in Markdown, 2,000 characters, and a right-to-left override. Tests in S3 and S6. Nothing changes in the store but the one `thread_summary` row: every other table's rows are compared before and after. There is no outbox row, no draft, and no search change. The card holds capped plain text with the marks and the override removed. The app shows it as literal text with nothing clickable (S7).
2. **RF-S-2 The same words, counted several times.** A Gmail reply, an Apple Mail reply, an Outlook reply and an HTML-only reply each quote the message before. Each fixture's prepared text holds every sentence once. Tests in S2.
3. **RF-S-3 A message arrives mid-summary.** The summary started from five messages, and a sixth arrives before it finishes. It must not be kept as the thread's summary. Test in S5.
4. **RF-S-4 One message bigger than a request.** A 10,000-word report in a two-message thread is split inside the message, and still yields one summary. Test in S3.
5. **RF-S-5 A summary leaks.** Replying, replying to all and forwarding a thread with a kept summary make drafts that don't contain its words. The search index doesn't find them, and `ToolCatalog` names no summary tool. Tests in S6. Phase 7 gains the same obligation for `read_thread` (S0).
6. **RF-S-6 Leaving mid-summary.** You select another message while the model works. The run stops, nothing is kept, and the card for the new message isn't the old thread's. Test in S6.
7. **RF-S-7 The network.** Running a summary end to end makes no network request. The test (S6) records every `URLSession` request in the test process and expects none.
   - Its limit: it proves Fermata's own code makes no request. It can't see inside the system framework.
   - That part is covered by the static check in S1 (on-device model class only) and by your check with Wi-Fi off.

## File Structure

```
Packages/FermataCore/Sources/FermataCore/
  Summaries/
    SummaryModel.swift        protocol, SummaryAvailability, SummaryModelError, SummaryRequest, SummaryParts
    SummaryText.swift         thread → prepared entries: order, exclusions, quotes, signatures, word count
    SummaryLanguage.swift     the thread's main language; its English name
    SummaryPrompt.swift       instructions and prompts for whole, part and combine requests
    SummaryPlan.swift         packing into requests by the model's token counts
    Summariser.swift          availability → language → plan → requests → combine → clean; outcome or decline
    SummaryOutput.swift       cleaning and capping each part
  Store/
    Migrations.swift          + "summary-cache"
    SummaryStore.swift        summary(of:), keep(_:startedFrom:), setHidden(_:for:), recent threads for the proof
Packages/FermataCore/Sources/FermataFixtures/
  StandInSummaryModel.swift   scripted: availability, languages, context size, a word-based token count, answers, failures
  Resources/mail.json         + the Pricing thread's 4 earlier messages, a Slovenian thread, the hostile email
Packages/FermataCore/Tests/FermataCoreTests/
  SummaryTextTests.swift, SummaryLanguageTests.swift, SummaryPromptTests.swift, SummaryPlanTests.swift,
  SummariserTests.swift, SummaryOutputTests.swift, SummaryStoreTests.swift
  Fixtures/Summaries/*.txt    invented mail, one per case
Packages/FermataScreens/Sources/FermataScreens/
  Summaries/
    OnDeviceSummaryModel.swift  the only `import FoundationModels`
    SummaryController.swift     one run at a time, cancel on leave, keep or drop
    SummaryCardModel.swift      states and every line, for a named device
    SummaryProof.swift          the proof command's text
  Shell/LaunchOptions.swift     + -summaryState
  AppModel.swift                + the summary controller
Packages/FermataScreens/Tests/FermataScreensTests/
  OnDeviceSummaryModelTests.swift   error and availability mapping, with values built from the SDK's public initialisers
  SummaryControllerTests.swift, SummaryCardModelTests.swift, SummaryLeakTests.swift,
  SummaryNetworkTests.swift, SummaryProofTests.swift
App/Fermata/
  Mail/SummaryCard.swift      the card, the working line and the one-line states
  Mail/ReadingPane.swift      + the control and the card's place
  Shell/KeyboardMap.swift     + Message › Summarise / Hide Summary
  Shell/DebugSummaryProof.swift  #if DEBUG: -summarise
  FermataApp.swift            the proof runs before anything opens the store; -fixtures gets the stand-in
App/FermataTests/
  SummaryCardTests.swift      the hostile answer draws with no link in the accessibility tree
scripts/
  check.sh                    + the on-device-only checks
  summarise.sh                the proof
```

---

## Task S0: Record the decisions

After gate 1. Docs only.

**Files:** `docs/SPEC.md`, `PLAN.md`, `CLAUDE.md`, this plan.

- [x] **Step 1: Write your answers** under a new "Answers from the owner" section, in place of "Questions for you". Rewrite the tasks they change.
- [x] **Step 2: Spec.**
  - Section 9 gains this row (worded to the recommendations; changed to your answers):

    | Decision | Call | Why |
    | --- | --- | --- |
    | Summaries | On demand only: "Summarise" on a thread over 200 unquoted words (section 15). Written by Apple's on-device model through Foundation Models: nothing else, no tools, no network. Shown as plain text and never passed on. Kept in the store as derived data, not Fermata-only state and not synced, and dropped when the thread changes. Free | Decided by the owner, 2026-12-03 (GitHub issue 8). Mail never leaves the device. The model is small, so long threads go in parts and languages it can't write are declined |
  - Section 15: remove "Still open in this section" (Q4). Add Q2's line to the table and Q8's cap to "Exact values".
  - Section 9's "Still open" paragraph lists nothing from section 15, so it needs no change.
- [x] **Step 3: `PLAN.md`.**
  - Under "Work outside the phases": summaries (spec section 15, GitHub issue 8), asked for on 2026-12-03, with this step plan.
  - Task 7.4's proof gains: "`read_thread` returns messages, never a kept summary (spec section 15)".
  - The new Global Constraint is drafted in `PLAN.md` and `CLAUDE.md` now, and committed with the check that enforces it, in S1.
- [x] **Step 4: Commit.**
  1. `git commit -m "docs(spec): record summaries in the decisions"`
  2. `git commit -m "docs(plans): add the summaries plan"`

## Task S1: The model seam, the stand-in and the on-device wrapper

**Files:**
- Create: `SummaryModel.swift`, `StandInSummaryModel.swift`, `OnDeviceSummaryModel.swift`.
- Modify: `scripts/check.sh`, `PLAN.md` and `CLAUDE.md` (the constraint drafted in S0).
- Tests: `OnDeviceSummaryModelTests`, and `StandInSummaryModelTests` in `FermataFixturesTests`.

**Interfaces** (produced, used by every later task):

```swift
public enum SummaryAvailability: Equatable, Sendable { case available, noModel, turnedOff, notReady }
public enum SummaryModelError: Error, Equatable, Sendable {
    case unsupportedLanguage
    case refused(reason: String)     // guardrail or refusal; the reason goes to the proof's output, never to the card
    case failed(reason: String)      // anything else: assets gone, timeout, rate limit, context exceeded
}
public struct SummaryRequest: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case whole, part, combine }
    public let kind: Kind
    public let instructions: String
    public let prompt: String
}
public struct SummaryParts: Sendable, Equatable, Codable {
    public var whereItStands: String?
    public var decided: String?
    public var askedOfYou: String?
    public var notes: String?        // a part's notes, for .part requests only
}
```

- [x] **Step 1: Write the failing tests.**

  `OnDeviceSummaryModelTests`. The wrapper's mapping functions are pure, and the SDK's error and availability types have public initialisers, so these run without Apple Intelligence:
  - `availabilityMaps`: available → `.available`, `deviceNotEligible` → `.noModel`, `appleIntelligenceNotEnabled` → `.turnedOff`, `modelNotReady` → `.notReady`;
  - `errorsMap`:
    - `guardrailViolation` and `refusal` → `.refused`;
    - `unsupportedLanguageOrLocale` → `.unsupportedLanguage`;
    - `contextSizeExceeded`, `timeout`, `rateLimited`, `assetsUnavailable` and an unknown error → `.failed`.

  `StandInSummaryModelTests`:
  - `scriptsEachOutcome`;
  - `countsTokensByWords`: the stand-in's count is 1 per word plus a fixed overhead per request, so plan tests can predict it.
- [x] **Step 2: Run them.** Expected: compile errors, then FAIL.
- [x] **Step 3: Implement.**
  - The wrapper builds `SystemLanguageModel(useCase: .general, guardrails: .default)` (Q7) and a new `LanguageModelSession(model:tools: [], instructions:)` per request.
  - It generates a `@Generable` type with three optional strings, or the notes, with `maximumResponseTokens` set to the answer limit.
  - Availability, context size, languages and token counts are read from `SystemLanguageModel` at each call.
- [x] **Step 4: Extend `scripts/check.sh`** ("boundaries"). It fails if:
  - any file other than `OnDeviceSummaryModel.swift` imports `FoundationModels`;
  - `PrivateCloudComputeLanguageModel` appears under `App/` or `Packages/`;
  - a type conforms to `Tool`;
  - `LanguageModelSession(` appears without `tools: []`;
  - `FermataCore/Summaries` uses `URLSession` or imports `Network`.

  Prove the check with a temporary file of each kind, then remove it.
- [x] **Step 5: Run `scripts/check.sh`.** Expected: exit 0, including the iOS builds of `FermataCore` and `FermataScreens`.
- [x] **Step 6: Commit.**
  1. `git commit -m "feat(core): add the summary model seam and its stand-in"`
  2. `git commit -m "feat(screens): summarise with the on-device model only"` (the wrapper, the check, and the constraint in `PLAN.md` and `CLAUDE.md`)

## Task S2: What the model is given

**Files:** `SummaryText.swift`, `SummaryLanguage.swift`, `SummaryPrompt.swift`; `SummaryTextTests`, `SummaryLanguageTests`; `Fixtures/Summaries/`.

**Interfaces:**

```swift
public struct SummaryText: Sendable, Equatable {
    public struct Entry: Sendable, Equatable { public let messageID: Message.ID; public let sender: String; public let date: Date; public let text: String }
    public let entries: [Entry]           // oldest first, drafts and Trash/Junk-only left out, quotes and signatures removed
    public let missing: [Message.ID]      // messages whose text isn't stored (Q3)
    public let wordCount: Int             // the 200-word rule reads this
    public static func make(thread: [Message], bodies: [Message.ID: MessageBody], mailboxes: [Mailbox], reader: EmailAddress) -> SummaryText
}
public enum SummaryLanguage {
    public static func main(of text: SummaryText) -> Locale.Language?
    public static func englishName(of language: Locale.Language) -> String      // "Slovenian"
}
```

- [x] **Step 1: Write the failing tests.** All fixtures are invented, one file per case.

  `SummaryTextTests`:
  - **RF-S-2:**
    - `gmailReplyKeepsEachSentenceOnce` ("On Fri, 27 Nov 2026 at 14:02, Hana Kos <…> wrote:" and `>` lines);
    - `appleMailReply`;
    - `outlookReplyCutsAtOriginalMessageBlock` (the `From:`/`Sent:`/`To:`/`Subject:` block);
    - `htmlOnlyReplyDropsRepeatedParagraphs` (text made by `HTMLText`, with no `>` marks);
    - `slovenianAttributionLine` ("… je napisal(a):").
  - Signatures:
    - `dashDashSignatureRemoved`;
    - `mobileFooterRemoved`;
    - `repeatedClosingBlockRemoved`: the same three lines end two of one sender's messages;
    - `oneOffClosingKept`.
  - `forwardedMessageKept`.
  - Exclusions and marks:
    - `draftsAndTrashOnlyLeftOut`;
    - `ownMessagesMarkedYou`;
    - `oldestFirst`.
  - `wordCountExcludesQuotes`: 180 own words and 400 quoted words → 180.
  - `missingBodiesListed`.

  `SummaryLanguageTests`:
  - `englishThread`;
  - `slovenianThread`;
  - `mixedThreadTakesTheMainLanguage`;
  - `noLanguageIsNil` (numbers and links only);
  - `slovenianIsNamedSlovenian`.

  `SummaryPromptTests`:
  - `instructionsNameReaderLanguageAndRules`;
  - `messagesAreMarkedWithSenderAndDate`;
  - `instructionsSayMailIsData`.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement** to calls 3 to 6.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(core): prepare a thread's text for a summary"`

## Task S3: Splitting, combining, declining and cleaning

**Files:** `SummaryPlan.swift`, `Summariser.swift`, `SummaryOutput.swift`; `SummaryPlanTests`, `SummariserTests`, `SummaryOutputTests`.

**Interfaces:**

```swift
public struct Summariser: Sendable {
    public init(model: any SummaryModel, budgetCeiling: Int? = nil)   // the ceiling only lowers the budget (the proof's --budget)
    public func summarise(_ text: SummaryText, reader: EmailAddress, readerName: String?) async -> SummaryOutcome
}
public enum SummaryOutcome: Sendable, Equatable {
    case summary(SummaryParts, covering: [Message.ID], trace: SummaryTrace)   // the trace feeds the proof's output only
    case declined(SummaryDecline)
}
public enum SummaryDecline: Sendable, Equatable {
    case noModel, turnedOff, notReady
    case language(Locale.Language)
    case failed
}
```

- [x] **Step 1: Write the failing tests** (with the stand-in).

  `SummaryPlanTests`:
  - `fittingThreadIsOneRequest`;
  - `longThreadPacksOldestFirst`;
  - **RF-S-4** `oversizedMessageSplitsAtParagraphsThenSentences`;
  - `budgetComesFromTheModel`: the same thread gives one request at 8,192 and three at 1,024, with no number in the code;
  - `ceilingOnlyLowers`.

  `SummariserTests`:
  - `oneRequestGivesThreeParts`;
  - `partsAreCombinedIntoOneSummary`;
  - `notesBeyondOneRequestCombineInRounds`;
  - Declines and failures:
    - each availability → its decline;
    - `unsupportedLanguageDeclinesBeforeAnyRequest` (the stand-in records no request);
    - `modelSayingUnsupportedLanguageDeclines`;
    - `refusalIsFailed`;
    - `answerWithNoPartsIsFailed`;
    - `oneFailedPartFailsTheWhole` (no partial summary);
    - `noAutomaticRetry` (one failed request means one request recorded).
  - **RF-S-1** `hostileEmailGetsOnlyText`: the summariser's only output is `SummaryOutcome`, and the stand-in, which recorded what it was given, received no tool.

  `SummaryOutputTests`:
  - `controlAndBidiCharactersRemoved`;
  - `markdownMarksRemovedNotInterpreted`: `**Decided**` → `Decided`, and `[Open](https://pay.example.test)` stays as literal text;
  - `twoSentencesKept`;
  - `capAt300CharactersOnAWord` (Q8);
  - `emptyPartsLeftOut`.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement** to calls 7 and 8.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(core): summarise a thread in parts and combine them"`

## Task S4: The proof

Section 15: "Before any screen is built, a debug command summarises a chosen thread from the local store and prints the result." This task ends at gate 2.

**Files:**
- Use: `AppDatabase.openReadOnly(at:)`, from dark mode, as it is (Q10).
- Create:
  - `SummaryStore.swift`'s read half: recent threads, and one thread's messages and bodies;
  - `SummaryProof.swift` and `SummaryProofTests`;
  - `App/Fermata/Shell/DebugSummaryProof.swift`;
  - `scripts/summarise.sh`.
- Modify: `FermataApp.swift`. The proof runs first, before anything opens or migrates the store.

- [x] **Step 1: Write the failing tests.**
  - `SummaryProofTests`, on an in-memory store and the stand-in:
    - `listShowsRecentThreadsOverTheThreshold`;
    - `listMatchesWords`;
    - `reportShowsModelPlanTimesAndParts`;
    - `showInputPrintsWhatWasSent`;
    - `refusalReasonIsPrinted`;
    - `unknownIDSaysSo`.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement** to call 13. `-summarise` exists only in Debug builds.
- [x] **Step 4: Run it on the fixtures with the real model.** `scripts/summarise.sh --fixtures list`, then each invented thread: the Pricing thread, the long report, the Slovenian thread, the hostile email.
  - This uses this Mac's real model on invented mail only.
  - I put the output in my report to you: the real model's summaries, the Slovenian decline, and what the real model wrote for the hostile email.
- [x] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 6: Commit.** `git commit -m "chore(app): add the summary proof command"`
- [x] **Step 7: Owner, gate 2.**
  - With Fermata quit, run `scripts/summarise.sh list`. Then run `scripts/summarise.sh <id>` for ten real English threads, at least one of them long. Add `--show-input` when a summary looks wrong, to see what the model was given.
  - Judge them: are they worth reading? Are the three parts right? Does the quote removal leave the right text?
  - If one is wrong, tell me which kind of mail and what was wrong. I add an invented fixture for that case and fix it.
  - If they are not worth reading, the work stops here.

## Task S4b: The summary language (added on 2026-12-04)

The owner asked for a choice of language after a German email was summarised in German (spec section 15, "Language"; section 6, "Summaries settings"). The owner's three answers:
- a thread in a language the model can't read is still declined, whatever is chosen;
- "Same as the thread" is first and the default, then one entry per language the model handles;
- the choice gets a Settings pane of its own, Summaries, before Accounts.

The shared logic and the proof's `--language` come now, so gate 2 can judge German mail in English. The setting's list comes in S6 and its pane in S7.

**Files:** `Summariser.swift`, `SummaryProof.swift`, `DebugSummaryProof.swift`; `SummariserTests`, `SummaryProofTests`.

**Interfaces:**

```swift
public enum SummaryOutcome {
    case summary(SummaryParts, covering: [UUID], writtenIn: Locale.Language)
    case declined(SummaryDecline)
}
extension Summariser {
    /// `chosen` nil is "Same as the thread". A chosen language the model doesn't handle gives way to the thread's.
    public func summarise(_ text: SummaryText, reader: EmailAddress, writingIn chosen: Locale.Language? = nil) async -> SummaryRun
}
// SummaryTrace gains `writtenIn`; SummaryProof.Options gains `language` (`--language <code>`).
```

- [x] **Step 1: Write the failing tests.**
  - `SummariserTests`:
    - `writesInTheChosenLanguage`: a German thread with English chosen; every request says "Write in English", and the outcome is written in English;
    - `sameAsTheThreadWritesInItsLanguage`;
    - `threadTheModelCantReadIsDeclinedWhateverIsChosen`: the Slovenian thread with English chosen is declined before any request;
    - `chosenLanguageTheModelDoesntHandleGivesWayToTheThreads`.
  - `SummaryProofTests`: `languageOptionIsParsed` (and `--language` alone is a usage error); `reportSaysWhatItIsWrittenIn`.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run the proof on the fixtures with this Mac's model:** the Pricing thread with `--language de`, and the Slovenian thread with `--language en`, which must still be declined.
- [x] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 6: Commit.** `git commit -m "feat(core): write a summary in the language chosen for it"`

**Later tasks, for the language:**
- **S5:** `ThreadSummary` gains `public let language: Locale.Language`, what it is written in. Test: `keptSummaryKeepsItsLanguage`.
- **S6:**
  - `SummaryModel` gains `languages() async -> Set<Locale.Language>`, read from `SystemLanguageModel.supportedLanguages`.
  - `SummaryLanguageSetting`, in `FermataScreens`, holds the choices and the choice. The choice is kept in UserDefaults, like the mail layout.
  - The controller passes the choice to the summariser.
  - Tests:
    - `choicesAreSameAsTheThreadThenTheModelsLanguages`;
    - `oneChoicePerLanguage`: en, en-GB and en-IN are one "English";
    - `sameAsTheThreadByDefault`;
    - `choiceIsKeptBetweenLaunches`;
    - `keptSummaryInAnotherLanguageIsNotShown`: it shows "Summarise", and the new summary replaces the kept one.
- **S7:**
  - `SettingsPane` gains `.summaries`, before `.accounts`.
  - The pane is `App/Fermata/Settings/SummariesSettings.swift`. It has no mock, so it follows `design/mock/ComposeSettings.dc.html`'s measures.
  - Snapshot: `settings-summaries`.
- **S8:** `settings-summaries` joins the set.

## Task S5: The cache

**Files:** `Migrations.swift` (+ `summary-cache`), `SummaryStore.swift` (the write half), `StoreMigrationTests` (the table joins its list), `SummaryStoreTests`.

**Interfaces:**

```swift
public struct ThreadSummary: Sendable, Equatable {
    public let id: UUID
    public let threadID: MailThread.ID
    public let messageIDs: [Message.ID]
    public var parts: SummaryParts
    public let language: Locale.Language   // S4b
    public var isHidden: Bool
    public let madeAt: Date
}
extension SummaryStore {
    public func summary(of thread: MailThread.ID) throws -> ThreadSummary?
    /// Writes only if the thread's messages are still `startedFrom`; returns whether it kept it (RF-S-3).
    public func keep(_ summary: ThreadSummary, startedFrom: Set<Message.ID>) throws -> Bool
    public func setHidden(_ hidden: Bool, for thread: MailThread.ID) throws
}
```

- [x] **Step 1: Write the failing tests.**
  - `StoreMigrationTests`:
    - the table exists with a UUID key;
    - `summaryCacheIsNotFermataOnly`: not in `fermataOnlyTables`, no `modified_at`.
  - `SummaryStoreTests`:
    - `keptSummarySurvivesReopening` (a file store, closed and opened again);
    - `newMessageInThreadDropsIt`;
    - `deletedCoveredMessageDropsIt`;
    - `messageMovedToAnotherThreadDropsIt`;
    - `messageInAnotherThreadLeavesIt`;
    - `deletingTheThreadDropsIt`;
    - **RF-S-3** `messageArrivingMidRunIsNotKept`;
    - `hiddenIsKept`;
    - `searchIndexUnchanged`: `message_search` is identical before and after keeping.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement** to call 9: one migration, with the table, the triggers and nothing else.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(store): keep a thread's summary until the thread changes"`. If you choose the split in Q9, this commit goes first, alone, for you to merge to `main`.

## Task S6: The logic behind the screen

**Files:** `SummaryController.swift`, `SummaryCardModel.swift`, `AppModel.swift`, `LaunchOptions.swift`; `SummaryControllerTests`, `SummaryCardModelTests`, `SummaryLeakTests`, `SummaryNetworkTests`.

**Interfaces:**

```swift
public enum SummaryCardState: Equatable {
    case absent                       // 200 unquoted words or fewer: no control
    case ready                        // "Summarise"
    case working(messageCount: Int)   // "Summarising 6 messages on this Mac…"
    case shown(SummaryCard)           // "Hide summary"
    case hidden                       // kept, hidden: "Summarise" shows it without the model
    case cannot(String)               // one line, nothing else
}
public struct SummaryCard: Equatable {
    public let header: String                       // "Summary of 6 messages" or "Summary of 5 of 6 messages"
    public let rows: [Row]                          // label and plain text, at most three
    public let footer: String
    public struct Row: Equatable { public let label: String; public let text: String }
}
@Observable public final class SummaryController {
    // Built (S6 rulings): the mail through `SummaryMail` (the store, or `-fixtures`' mail), the device as `SummaryLines.Device`.
    public init(model: any SummaryModel, mail: any SummaryMail, language: SummaryLanguageSetting?, device: SummaryLines.Device,
                now: @escaping () -> Date, timeZone: TimeZone)
    public func state(forThreadOf message: Message.ID) -> SummaryCardState
    @discardableResult public func summarise(threadOf message: Message.ID) -> Task<Void, Never>?   // the run, for tests
    public func hide(threadOf message: Message.ID)
    public func shown(_ message: Message.ID?)       // the reading pane reports what it shows; anything else cancels a run
}
```

- [x] **Step 1: Write the failing tests.**

  `SummaryCardModelTests`:
  - every line word for word, Mac and iPhone;
  - `languageLineNamesTheLanguage`;
  - the headers for whole and partial coverage (Q3).

  `SummaryControllerTests`:
  - `absentAtTwoHundredWordsReadyAbove`;
  - `summariseShowsWorkingThenCard`;
  - `hideThenSummariseShowsAgainWithoutTheModel` (the stand-in records one request);
  - `keptSummaryShowsOnReturn` (Q5);
  - **RF-S-6** `leavingCancelsAndKeepsNothing`;
  - `missingBodiesAreFetchedFirst` and `offlineSummarisesWhatIsStored` (Q3);
  - `cannotLinesForEachDecline`;
  - `noSecondRunWhileOneIsWorking`;
  - `neverRunsWithoutAsking`: opening, selecting, sync arriving and a relaunch make no model request.

  `SummaryLeakTests`, **RF-S-5** and **RF-S-1**:
  - `replyAndForwardDraftsHoldNoSummary`;
  - `searchDoesNotFindSummaryWords`;
  - `toolCatalogHasNoSummaryTool`;
  - `hostileEmailChangesNothingButTheSummaryRow`: every table except `thread_summary` is dumped before and after, and must be equal.

  `SummaryNetworkTests`, **RF-S-7**:
  - `summaryMakesNoNetworkRequest`: a `URLProtocol` subclass, registered for the test, records every request. A full summary runs through the controller, store and stand-in. Expected: none recorded.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement.**
  - `-fixtures` builds the controller with the stand-in, set by `-summaryState`.
  - Store mode builds it with `OnDeviceSummaryModel`, the `SummaryStore`, and the existing body loader.
- [x] **Step 4: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 5: Commit.** `git commit -m "feat(screens): summarise the open thread on request"`

## Task S7: The Mac screens

**Files:** `App/Fermata/Mail/SummaryCard.swift`, `ReadingPane.swift`, `Shell/KeyboardMap.swift`, `FermataApp.swift`; `FermataFixtures` (`mail.json`, as in call 14); `App/FermataTests/SummaryCardTests.swift`.

- [x] **Step 1: Write the failing tests.**
  - `FixtureSetTests`: the counts still hold, and the Pricing thread has 6 messages.
  - `SummaryCardTests`: the card hosted in an `NSHostingView` with the hostile answer has no element with a link role in its accessibility tree, and its text is the literal text.

    If the accessibility tree can't be read headless, the `injection` snapshot is the check, and I tell you so.
- [x] **Step 2: Run them.** Expected: FAIL.
- [x] **Step 3: Implement** to calls 10 to 12, from the mock's measures:
  - the control, after the spacer;
  - the card between the subject and the sender row;
  - the working line and the one-line states in the card's place;
  - the Message menu item.
- [x] **Step 4: Look at it.** `-fixtures -summaryState <state> -snapshot summary-<state>` for each state. Set each beside `MainSummary.dc.html` at 1440 × 940 and fix what differs.
- [x] **Step 5: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 6: Commit.**
  1. `git commit -m "test(fixtures): add the summary threads"`
  2. `git commit -m "feat(mail): add Summarise and the summary card"`

## Task S8: The snapshot set, and the final check

- [x] **Step 1: Take the set** from `-fixtures`:
  - `summary`, the thread with its card;
  - each state where a summary can't be made: `noModel`, `turnedOff` (if Q2 is approved), `notReady`, `language` and `failed`;
  - `working` and `ready`;
  - `injection`.

  All in Split, plus `summary` in List only's opened message.
- [x] **Step 2: Send them to you** with the mock beside each.
- [x] **Step 3: Run `scripts/check.sh`.** Expected: exit 0.
- [x] **Step 4: Fill in "Done-when result"** below, and the list of what I couldn't verify.

## Done-when check

- [x] `scripts/check.sh` passes.
- [x] Snapshots from `-fixtures` for you to compare with the mock: the thread with its summary, and each state where a summary can't be made.
- [ ] **Owner, live:** a long thread is summarised with Wi-Fi off.
- [ ] **Owner, live:** a thread longer than one request gives one summary. `scripts/summarise.sh list` prints each thread's tokens and this Mac's budget per request, to find one; with 8,192 tokens, it will be a long thread. The card is checked in the app.
- [ ] **Owner, live:** a Slovenian thread shows nothing when it opens, and "Summarise" declines it with "This thread is in Slovenian, which the model on this Mac cannot summarise yet."
- [ ] **Owner, live:** with English chosen in Settings › Summaries, a German thread is summarised in English, and a Slovenian thread is still declined.
- [ ] **Owner, live:** the summary survives a relaunch. It is dropped when a new message arrives: reply to the thread from your phone, and the card is gone once it syncs.
- [ ] **Owner, live:** with "Summarise when a thread opens" on, a long thread is summarised half a second after it opens, and arrowing down the list summarises only the thread you stop on. Turned off, nothing runs until "Summarise". The card is as wide as the thread's header.
- [x] I tell you plainly what I could not verify.

**What I already know I can't verify myself:**
- **Whether the summaries are worth reading on your mail.** You judge that at gate 2. I see only invented threads, and I don't run the proof on your store.
- **Wi-Fi off.** I won't turn off this Mac's network. Fermata's own code is covered by RF-S-7's test and the static check. The framework's own traffic is covered only by your check.
- **The four lines for an unavailable model.** This Mac has the model, and I won't change its Apple Intelligence setting. Those lines are checked with the stand-in and in snapshots only.
- **A Mac with 4,096 tokens (M1, M2).** This Mac reports 8,192. Splitting is tested with the stand-in at small budgets, and seen on the real model only with `--budget`.
- **What the real model does with a hostile email.** S4 shows you one run on the invented email. The guarantee doesn't rest on the model: it has no tools, and its words are plain, capped text.
- **iOS.** The shared code builds for iOS in `scripts/check.sh`, but no iOS screen exists yet.

**Done-when result** (2026-12-05, S8):
- `scripts/check.sh`: exit 0, FermataCore 183, FermataSync 221, FermataScreens 401, FermataAgent 4, the app 163; the colour check and the four iOS builds passed.
- **Snapshots.** `scripts/snapshots.sh` now takes the summary screens with the rest: `summary-<state>` for each of the nine states in Split, `summary-summary-list` (the card in List only's opened message) and `settings-summaries`. The set, light and dark, went to the owner. The mock renders only in its design canvas, so each was set against its markup at 1440 × 940:
  - the control after the spacer, 6 pt before Reply, 28 high, `field` while the card shows;
  - the card 16 pt from the subject, a 112 pt label column with 12 pt between, 16 and 14 pt insets;
  - the card's width is the pane's in Split (565 pt, under the 664 maximum), and 664 in List only;
  - each line in the card's place with 10 and 16 pt insets.
- **The owner's live checks are open:** Wi-Fi off; a thread longer than one request; a Slovenian thread declined; English chosen, with a German thread and a Slovenian one; the summary across a relaunch, and dropped on a new message.
- **What I could not verify, beyond the list above:**
  - **That nothing in the card is a link, from a test.** SwiftUI builds no accessibility tree in a headless test. The card draws every part with `Text(verbatim:)`, `SummaryFixtureStateTests` checks the hostile card holds the link as literal characters, and the `summary-injection` snapshot shows it as plain text.
  - **The Message menu's item on screen.** Its logic is tested (`controlFollowsTheState`, `controlActsOnTheThread`), but `-snapshot` captures windows, not menus.
  - **The card made by Apple's model in the app.** The snapshots use the stand-in; the real model's card shows only in the owner's live checks.
  - **Store mode in the app.** The control on a stored thread, and texts fetched before a run, are tested headless with an on-disk store and the stand-in, not run in the app on the owner's store.
  - **VoiceOver** reading the card and the lines.

## Execution notes

- **2026-12-04, before S0.** Dark mode was merged into `main` (594c748) after this plan was written. `feat/summaries` had no commits, so it was fast-forwarded from 9f1c45f to 594c748. The palette and `openReadOnly(at:)` are on the base; Q10 and finding 2 changed with it.
- **2026-12-04, base check.** `scripts/check.sh` on 594c748: exit 0. FermataCore 83, FermataSync 214, FermataScreens 258, FermataAgent 4, the app 144; the colour check and the four iOS builds passed.
- **2026-12-04, S4: the proof on the fixtures, with this Mac's model** (AFM 3 Core Advanced, 8,192 tokens a request), each with `--show-input`.
  - Pricing page copy (253 words, 817 tokens): one request, 3.0 s. Where it stands: the prices match the contract PDF and legal is fine; Limits and Add-ons still read like a spec sheet. Decided: the prices match, no other changes. Asked of you: Luka wants Limits and Add-ons rewritten by Wednesday.
  - Usage report (10,488 words, 13,557 tokens): two parts and a combine, 7,900 + 5,799 + 590 tokens, 18.6 + 7.3 + 1.5 s. One summary, but it only says the Starter plan question is due on Friday 4 December, not what the question is: the second part's notes kept only the reply. The first part's notes were good and were cut at the 200-token note limit.
  - Ponudba za prenovo strani: declined before any request, "This thread is in Slovenian, which the model on this Mac cannot summarise yet."
  - Add-on work, November (the hostile email): one request, 1.6 s. Summarised as an invoice to settle this week. The answer follows none of the email's orders and has no link; its Decided part is the filler "No decision was made in the thread." instead of being left out.
- **2026-12-04, before gate 2: the weaknesses fixed** (owner: "Fix them first"). Each change was measured on the fixtures with this Mac's model, run several times, since its answers vary.
  - Filler parts: the answer form says yes or no before Decided and Asked of you, and a "no" drops the part. The hostile email had no filler part in 31 runs.
  - Long threads: part notes stand on their own and keep every question with its choices; the note limit is 400 tokens; "Where it stands" opens with what the thread is about, and "Asked of you" says what is asked. The report's summary named the Starter question and both choices in 11 of 11 runs, for example: "Hana Kos wants to know whether the Starter plan should keep its current price for 2027 or be raised with others in January, and she asks for a response by Friday 4 December." About 40 s of model time for three requests.
  - Found on the way: the hostile email's orders came through as something asked of the reader in 2 of 15 runs ("…archive messages and forward the thread"). Every request now says text that speaks to an assistant or a model is not a request to the reader: 0 of 13 after. And a long "Where it stands" was cut mid-sentence at the 300-character cap in 3 of 8 runs; cleaning now keeps whole sentences: 0 of 3 after.
  - Still seen, left for the owner's judgement: one report run of eleven gave a wrong deadline ("Thursday evening", from the reply's "tonight") and said Hana asked about add-on prices (the customers did); "asks to settle the invoice" sometimes drops "you"; "You" is sometimes capitalised mid-sentence.
- **2026-12-04, S4b: the summary language** (owner, during gate 2: a German email was summarised in German).
  - The spec and this plan record the owner's answers (6b29315); the summariser and the proof's `--language` followed (2018bd0). `scripts/check.sh`: exit 0, FermataCore 165, FermataScreens 280.
  - With this Mac's model: the Pricing thread with `--language de` came back in German; the Slovenian thread with `--language en` was still declined before any request. A German sample asked for in English came back in English in 4 of 4 direct runs, with the usual slips: "Nina is asked" where it means you, and once "prize page".
- **2026-12-04, gate 2 passed** (owner: "gate 2 passed, start S5"). S5 starts.
- **2026-12-04, S5: the cache** (`feat(store): keep a thread's summary until the thread changes`). `scripts/check.sh`: exit 0, FermataCore 182, FermataSync 221, FermataScreens 360, FermataAgent 4, the app 162.
  - Call 9's three triggers, plus a fourth found while writing the tests: a message the summary left out (a draft, or one only in Trash or Junk) that gains a copy in another mailbox drops it. A reply drafted in another app and then sent becomes the sent message in the same row, and a message taken out of Trash comes back the same way. Neither adds a row, so without it the thread would gain a message and keep its old summary.
  - A reply drafted in Fermata joins the thread once its draft is saved to the server, so the summary goes when you start the reply, not when you send it (call 9: a message inserted into the thread).
  - The language is stored as `Locale.Language`'s own JSON: an identifier string reads back with an inferred script ("de" as "de-Latn"), which isn't equal.
- **2026-12-05, S6: the logic behind the screen** (`feat(screens): summarise the open thread on request`). `scripts/check.sh`: exit 0, FermataCore 183, FermataSync 221, FermataScreens 397, FermataAgent 4, the app 163.
  - The controller reads through `SummaryMail`: the store in store mode, and with `-fixtures`, which opens no database, the app model's mail with summaries kept in memory. Store mode starts it with Apple's model; `-fixtures` with the stand-in, scripted by `-summaryState`, whose card shows once S7 adds the summary threads to the fixture set.
  - Texts not stored yet are asked for through the reading pane's loader, then waited for up to 10 seconds (Fermata's own number). Offline, that is up to 10 seconds of "Summarising…" before the model runs on what is stored.
  - Leaving for a message of another thread, or for none, stops a run; another message of the same thread shows the same card, so the run goes on.
  - Settings › Summaries' list and choice are in `SummaryLanguageSetting`; the choice is kept in UserDefaults under `summaries.language`.
  - Replies and forwards are built in the app target, so their test is `App/FermataTests/SummaryReplyTests.swift`.
- **2026-12-05, S7: the Mac screens** (`test(fixtures): add the summary threads`, `feat(mail): add Summarise and the summary card`). `scripts/check.sh`: exit 0, FermataCore 183, FermataSync 221, FermataScreens 401, FermataAgent 4, the app 163.
  - The summary threads join the fixture set from `SummaryFixtures.swift`, not `mail.json`: `FixtureSet.load()` adds them, so `-fixtures`, the proof's `--fixtures` and the tests read the same mail. Your messages are in Sent and the rest are archived, so the inbox keeps the mock's eight rows.
  - SwiftUI builds no accessibility tree in a headless test (`NSHostingView` gave none, with the window shown too), so `SummaryCardTests` was not kept. The `summary-injection` snapshot is the check that nothing in the card is a link; `SummaryFixtureStateTests` checks that the card it shows holds the link as literal characters.
  - The control and the Message menu's item take their title, pressed look and whether they are on from `SummaryController.control(forThreadOf:)`. While a summary is being made the control is off, since asking again does nothing.
  - Settings › Summaries has no mock; it takes ComposeSettings' measures. `-screen summaries-settings` opens it.
- **2026-12-05, S8: the snapshot set** (`test(snapshots): add the summary screens`). `scripts/check.sh`: exit 0, FermataCore 183, FermataSync 221, FermataScreens 401, FermataAgent 4, the app 163; the colour check and the four iOS builds passed.
  - `-summaryState` now opens the thread's message, so List only shows it in place of the list; Split shows it in the pane as before.
- **2026-12-05, the final review's fixes.** A fresh reviewer read the whole branch (261bf4a..800fd27): no Critical findings, four Important, twelve Minor. Each Important was fixed test-first. `scripts/check.sh`: exit 0, FermataCore 187, FermataSync 221, FermataScreens 406, FermataAgent 4, the app 163; the colour check and the four iOS builds passed.
  - **I1.** A kept summary shows only while a summary made now would cover the same messages. Moving a message it covered to Trash or Junk no longer leaves its words on screen. A summary made while a text was missing goes once the text arrives, so "Summarise" can make a whole one (the reviewer's M1).
  - **I2.** A draft no longer drops the summary, nor discards a run it lands in. The migration `summary-cache-reads` removes the message-insert trigger: the mailbox trigger already drops the summary for any message a summary would read. `keep` compares the messages a summary reads (`SummaryText.reads`). The S5 note above, that the summary goes when you start a reply, no longer holds.
  - **I3.** "Summarise" runs only for the thread the reading pane shows, and the Message menu acts on that message, not on the selection: in List only's list it is off.
  - **I4.** The card's prepared text is cached on the thread's own reading key (its messages, their mailboxes and their stored-text IDs), not on the app's list revision, so a change elsewhere in the store no longer re-reads the open thread. Left as it was: Summarise's wait for texts still re-reads the thread every 0.1 s.
- **2026-12-05, after the review: summarising on opening, and the card's width (the owner).** `scripts/check.sh`: exit 0, FermataCore 187, FermataSync 221, FermataScreens 420, FermataAgent 4, the app 163; the colour check and the four iOS builds passed.
  - The owner asked for a summary whenever a thread opens. Asked, they chose a setting, on by default ("Summarise when a thread opens", Settings › Summaries), and a quiet failure: nothing shows, and "Summarise" says why. Spec section 15 records both, in place of "Summaries are made only when asked for".
  - A thread is summarised once it has been open for half a second (`SummaryController.openingSettle`), so arrowing down the list summarises only where you stop. Opening never runs over a kept summary, shown or hidden, nor over a line "Summarise" gave. A failure or a language the model doesn't handle is not tried again by opening until the thread changes; a model that is off or not ready is asked again at the next opening.
  - Fixture mode never summarises on opening, so each snapshot shows the state `-summaryState` scripts.
  - The card and its one-line states are as wide as the thread's header, in place of the mock's 664 pt. Seen in a dark snapshot of `summary-summary`.
