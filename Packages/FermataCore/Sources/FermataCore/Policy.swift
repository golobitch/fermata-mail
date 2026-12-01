import Foundation

/// The spec's exact values, kept in one place. Every label that shows one reads it from here.
public enum Policy {
    /// Spec section 2, Compose: send with a 10 second undo.
    public static let undoSendWindow: Duration = .seconds(10)
    /// Spec section 7, Follow-through: a sender is watched for 10 days after a request.
    public static let unsubscribeWatchDays = 10
}
