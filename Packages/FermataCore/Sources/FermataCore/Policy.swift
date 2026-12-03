import Foundation

/// The spec's exact values, kept in one place. Every label that shows one reads it from here.
public enum Policy {
    /// Spec section 14: the send delay's choices, in seconds. 0 is Off.
    public static let sendDelayChoices: [Int] = [0, 10, 30, 60, 120]
    /// Spec section 14: the send delay until the user chooses another.
    public static let defaultSendDelay = 10
    /// Spec section 7, Follow-through: a sender is watched for 10 days after a request.
    public static let unsubscribeWatchDays = 10
}
