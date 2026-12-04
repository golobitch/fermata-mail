import FermataCore
import FermataFixtures
import Foundation
@testable import FermataScreens

/// A fresh app model on the fixture set, as every test needs one.
/// Without `preferences` it keeps them in memory, so no test reads or writes the real defaults.
func fixtureModel(syntheticMessageCount: Int = 0, preferences: AppPreferences? = nil) throws -> AppModel {
    try AppModel(fixtures: FixtureSet.load(), syntheticMessageCount: syntheticMessageCount, preferences: preferences)
}

/// Fixture IDs follow TTTTTTTT-0000-0000-0000-NNNNNNNNNNNN (plan, task 0.2).
nonisolated func fixtureID(_ type: Int, _ number: Int) -> UUID {
    UUID(uuidString: String(format: "%08x-0000-0000-0000-%012d", type, number))!
}

nonisolated enum FixtureIDs {
    static let work = fixtureID(1, 1)
    static let personal = fixtureID(1, 2)
    static let sideProject = fixtureID(1, 3)
    static let anaMessage = fixtureID(4, 1)
    static let lukaMessage = fixtureID(4, 2)
    /// Contract draft v3: no body in the fixture set (Luka's has one, for the summary threads).
    static let contractMessage = fixtureID(4, 3)
}

extension AppModel {
    /// An instant in the fixture zone, written as "2026-11-30 09:47".
    func at(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }
}
