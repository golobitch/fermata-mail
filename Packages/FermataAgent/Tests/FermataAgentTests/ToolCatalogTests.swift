import FermataAgent
import Testing

/// The tool names in spec section 8. Phase 7's registry registers exactly these.
struct ToolCatalogTests {
    @Test func readToolsAreTheSpecs() {
        #expect(ToolCatalog.read == [
            "search_mail", "read_thread", "read_attachment", "list_events",
            "find_free_slots", "list_suggestions", "list_subscriptions",
        ])
    }

    @Test func queueToolsAreTheSpecs() {
        #expect(ToolCatalog.queue == [
            "create_draft", "propose_event", "respond_to_invite", "archive_messages", "propose_unsubscribe_sweep",
        ])
    }

    @Test func noToolIsInBothTiers() {
        #expect(Set(ToolCatalog.read).isDisjoint(with: ToolCatalog.queue))
    }

    /// There is no send tool and no permanent delete (spec section 8, Rules).
    @Test func noToolSendsOrDeletes() {
        for name in ToolCatalog.read + ToolCatalog.queue {
            #expect(!name.contains("send"), "\(name)")
            #expect(!name.contains("delete"), "\(name)")
        }
    }
}
