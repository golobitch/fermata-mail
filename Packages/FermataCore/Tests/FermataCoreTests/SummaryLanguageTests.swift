import FermataCore
import Foundation
import Testing

/// The thread's main language, worked out on the device (spec section 15, "Language").
struct SummaryLanguageTests {
    typealias Mail = SummaryTestMail

    @Test func englishThread() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", Mail.firstMessage),
            Mail.mail(Mail.reader, "2026-11-27T16:40:00+01:00", in: [Mail.sent], Mail.reply),
        ])
        #expect(SummaryLanguage.main(of: text)?.languageCode == "en")
    }

    @Test func slovenianThread() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", """
                Živjo Nina,

                pregledala sem drugi osnutek strani s cenami. Dva razdelka se še vedno bereta kot tehnični list: Omejitve in Dodatki.

                Ju lahko prepišeš do srede? Potem objavimo v četrtek.

                Hana
                """),
            Mail.mail(Mail.reader, "2026-11-27T16:40:00+01:00", in: [Mail.sent], "Hvala, Hana. Oba razdelka pošljem v sredo zjutraj."),
        ])
        #expect(SummaryLanguage.main(of: text)?.languageCode == "sl")
    }

    /// NaturalLanguage has no Slovenian on macOS 27 and reads it as Croatian (checked 2026-12-04),
    /// so Fermata tells the two apart itself. Croatian must stay Croatian.
    @Test func croatianThreadStaysCroatian() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", """
                Bok Nina,

                pregledala sam drugi nacrt stranice s cijenama. Dva odjeljka se i dalje čitaju kao tehnički list: Ograničenja i Dodaci.

                Možeš li ih prepisati do srijede? Onda objavljujemo u četvrtak.
                """),
            Mail.mail(Mail.reader, "2026-11-27T16:40:00+01:00", in: [Mail.sent], "Hvala, Hana. Oba odjeljka šaljem u srijedu ujutro, a također ću poslati i cijene."),
        ])
        #expect(SummaryLanguage.main(of: text)?.languageCode == "hr")
    }

    @Test func shortSlovenianReplyIsSlovenian() {
        let text = Mail.prepare([Mail.mail(Mail.reader, "2026-11-27T16:40:00+01:00", in: [Mail.sent], "Hvala, Hana. Oba razdelka pošljem v sredo zjutraj, cene pa tudi.")])
        #expect(SummaryLanguage.main(of: text)?.languageCode == "sl")
    }

    @Test func mixedThreadTakesTheMainLanguage() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", """
                Hallo Nina,

                ich habe den zweiten Entwurf der Preisseite gelesen. Zwei Abschnitte lesen sich noch wie ein Datenblatt: Limits und Zusatzleistungen.

                Kannst du die beiden bis Mittwoch neu schreiben? Dann veröffentlichen wir am Donnerstag.
                """),
            Mail.mail(Mail.luka, "2026-11-27T15:00:00+01:00", "Sounds good to me."),
            Mail.mail(Mail.reader, "2026-11-27T16:40:00+01:00", in: [Mail.sent], "Danke, Hana. Ich schicke beide Abschnitte am Mittwochmorgen."),
        ])
        #expect(SummaryLanguage.main(of: text)?.languageCode == "de")
    }

    @Test func noLanguageIsNil() {
        let text = Mail.prepare([
            Mail.mail(Mail.hana, "2026-11-27T14:02:00+01:00", "https://example.test/pricing/v2\n\n14:02 27.11.2026 +386 1 555 0100\n\nhana@example.test"),
        ])
        #expect(SummaryLanguage.main(of: text) == nil)
    }

    @Test func slovenianIsNamedSlovenian() {
        #expect(SummaryLanguage.englishName(of: Locale.Language(identifier: "sl")) == "Slovenian")
        #expect(SummaryLanguage.englishName(of: Locale.Language(identifier: "de")) == "German")
    }
}
