import Foundation
import Logging
import SpikeB
import SpikeShared

// The owner's live run (task 1.3, step 5): swift run --package-path Spikes/IMAPSpike/B imap-spike-b --address <address>
// SwiftMail logs through swift-log; silence it so nothing it logs (commands included) reaches the terminal.
LoggingSystem.bootstrap { _ in SwiftLogNoOpLogHandler() }
let code = await LiveRun.main(candidate: "B") { host, port in try await IMAPSessionB.connect(host: host, port: port) }
exit(code)
