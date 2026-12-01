import Foundation
import SpikeA
import SpikeShared

// The owner's live run (task 1.3, step 5): swift run --package-path Spikes/IMAPSpike/A imap-spike-a --address <address>
let code = await LiveRun.main(candidate: "A") { host, port in try await IMAPSessionA.connect(host: host, port: port) }
exit(code)
