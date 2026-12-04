/// Colours that are data, not palette entries (spec section 13; dark mode plan, call 9): an
/// account's or a calendar's colour is chosen once and stored with it, and a calendar's can come
/// from its provider in any colour. The colour check leaves this file alone, as it does the palette.
public nonisolated enum AccountColours {
    /// Colours for new accounts, in the order they are handed out: the mock's three, then three
    /// more that stay apart from them and from the accent.
    public static let forNewAccounts = ["#3B6FE0", "#F09A1A", "#5B2A86", "#2E8B57", "#C2410C", "#B03A78"]

    /// Shown for an account or a calendar the app doesn't know, and for the built-in calendar's row.
    public static let unknown = "#5E5E63"

    /// A colour as stored, "#RRGGBB" (or "#RGB"). One that doesn't read shows as `unknown`.
    public static func stored(_ hex: String) -> RGBA {
        RGBA(css: hex) ?? RGBA(css: unknown)!
    }
}
