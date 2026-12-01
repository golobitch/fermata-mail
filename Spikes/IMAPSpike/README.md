# IMAP library spike (task 1.3)

Throwaway code for the decision in [`docs/plans/phase-1-store-icloud.md`](../../docs/plans/phase-1-store-icloud.md), task 1.3. It is deleted in the commit that records the decision.

- `Shared/`:
  - the protocol both candidates implement;
  - the live-run script and its redacted report;
  - the synthetic replay transcript and server.
- `A/`: swift-nio-imap 0.5.0's parser and client handler, with our own session, over swift-nio-transport-services (Network.framework TLS).
- `B/`: SwiftMail 1.18.0.

The replay tests touch no network: run `swift test --package-path Spikes/IMAPSpike/A`, and the same for `B` and `Shared`.

## The live run (owner only)

1. **Make an app-specific password** on account.apple.com (Sign-In and Security, App-Specific Passwords), named "Fermata spike".
2. **Store it in your Keychain.** The command asks for the password, so it never lands in your shell history:

   ```bash
   security add-generic-password -s com.fermata-mail.imap-spike -a <your iCloud address> -w
   ```

3. **Run both candidates from the repository root.** Running them at the same time in two terminal tabs halves the wait.

   ```bash
   swift run --package-path Spikes/IMAPSpike/A imap-spike-a --address <your iCloud address>
   ```

   ```bash
   swift run --package-path Spikes/IMAPSpike/B imap-spike-b --address <your iCloud address>
   ```

4. **Each run asks two things of you:**
   - On your phone, flag or unflag a message in the inbox, wait ten seconds, then press Return.
   - When IDLE starts, send yourself a mail, and press Return the moment you send it.

   Then it idles for up to 31 minutes, to see whether and when iCloud ends an idle connection.

   It signs in with your full address first, then with the part before the @. Each failed attempt counts as a failed sign-in at Apple.
5. **Read the reports:** `build/spike/A.md` and `build/spike/B.md` (`build/` is not in git). They hold capabilities, counts and timings only, with no address, subject, body or password. Read them before sharing them.
6. **Clean up:** remove the Keychain item, and revoke the app-specific password on account.apple.com.

   ```bash
   security delete-generic-password -s com.fermata-mail.imap-spike
   ```
