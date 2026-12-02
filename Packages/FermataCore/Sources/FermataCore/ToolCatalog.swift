/// The MCP tools the server offers, by tier (spec section 8). Phase 7's ToolRegistry
/// registers exactly these names; Agents settings lists them and the approval queue marks queue
/// calls. It lives here, beside Policy, so those screens build for iOS; FermataAgent re-exports it.
public enum ToolCatalog {
    /// Runs without asking, only in accounts with agent read access on.
    public static let read = [
        "search_mail", "read_thread", "read_attachment", "list_events",
        "find_free_slots", "list_suggestions", "list_subscriptions",
    ]

    /// Writes an outbox row that waits for approval, only in accounts with agent queue access on.
    public static let queue = [
        "create_draft", "propose_event", "respond_to_invite", "archive_messages", "propose_unsubscribe_sweep",
    ]

    /// Shown to the user as what no tool can do. No tool exists for these.
    public static let notOffered = ["send", "delete forever", "change settings", "add accounts"]
}
