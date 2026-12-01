import Foundation

/// Keeps the owner's mail out of spike reports: what survives is shape, never content.
public enum Redact {
    /// Quoted strings and literals become their lengths; addresses and long tokens (base64
    /// credentials among them) are dropped; the result is cut to `limit` characters.
    public static func text(_ input: String, limit: Int = 300) -> String {
        var text = input
        text = text.replacing(/"(?:[^"\\]|\\.)*"/) { match in "\"<\(match.output.count - 2) chars>\"" }
        text = text.replacing(/\{\d+\+?\}[\s\S]*/) { _ in "{literal, redacted}" }
        text = text.replacing(/[^\s<>"()]+@[^\s<>"()]+/) { _ in "<address>" }
        // Long tokens with a lower-case letter, digit, + or / (base64 credentials); IMAP response
        // codes such as AUTHENTICATIONFAILED are all upper case and stay readable.
        text = text.replacing(/(?=[A-Za-z0-9+\/=]*[a-z0-9+\/])[A-Za-z0-9+\/=]{16,}/) { _ in "<token>" }
        if text.count > limit { text = String(text.prefix(limit)) + "…" }
        return text
    }

    /// An error as the report shows it: its type and a redacted description.
    public static func error(_ error: any Error) -> String {
        "\(type(of: error)): \(text(String(describing: error)))"
    }
}
