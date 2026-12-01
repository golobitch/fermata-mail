import Testing
@testable import FermataSync

/// Task 1.4: active content leaves the HTML; the viewer (1.8) blocks loads on top of this.
struct HTMLSanitizerTests {
    private func clean(_ html: String) -> String { HTMLSanitizer.sanitize(html) }

    @Test func removesScriptsAndTheirContent() {
        let result = clean("<p>a</p><script>alert(1)</script><p>b</p>")
        #expect(result == "<p>a</p><p>b</p>")
    }

    @Test func removesEventAttributes() {
        let result = clean("<img src=\"pixel.png\" onload=\"evil()\" OnClick='more()'>")
        #expect(!result.lowercased().contains("onload"))
        #expect(!result.lowercased().contains("onclick"))
        #expect(result.contains("src=\"pixel.png\""))
    }

    @Test func removesJavascriptURLs() {
        #expect(!clean("<a href=\"javascript:alert(1)\">x</a>").lowercased().contains("javascript"))
        #expect(!clean("<a href=\" JaVaScRiPt:alert(1)\">x</a>").lowercased().contains("javascript"))
        #expect(!clean("<a href='vbscript:msgbox'>x</a>").lowercased().contains("vbscript"))
        #expect(clean("<a href=\"https://example.test\">x</a>").contains("href=\"https://example.test\""))
    }

    @Test func removesMetaRefreshAndBase() {
        let result = clean("<meta http-equiv=\"refresh\" content=\"0;url=x\"><base href=\"https://evil.test/\"><p>Hi</p>")
        #expect(!result.lowercased().contains("refresh"))
        #expect(!result.lowercased().contains("<base"))
        #expect(result.contains("<p>Hi</p>"))
    }

    @Test func removesFramesObjectsEmbedsAndLinks() {
        let result = clean("<iframe src=\"x\">inner</iframe><object data=\"x\"></object><embed src=\"x\"><link rel=\"stylesheet\" href=\"x\"><p>Kept</p>")
        for tag in ["iframe", "object", "embed", "link", "inner"] {
            #expect(!result.lowercased().contains(tag), "\(tag)")
        }
        #expect(result.contains("<p>Kept</p>"))
    }

    @Test func dropsFormsButKeepsTheirText() {
        let result = clean("<form action=\"https://evil.test/\" method=\"post\"><p>Inside</p></form>")
        #expect(!result.lowercased().contains("<form"))
        #expect(result.contains("<p>Inside</p>"))
    }

    @Test func keepsInlineStylesAndRemoteImages() {
        let result = clean("<p style=\"color: red\">x</p><img src=\"https://example.test/i.png\">")
        #expect(result.contains("style=\"color: red\""))
        #expect(result.contains("src=\"https://example.test/i.png\""))
    }

    @Test func survivesUnclosedTagsAndComments() {
        let result = clean("<p>a<!-- <script>x</script> --><b>bold<script>evil()")
        #expect(!result.contains("evil"))
        #expect(!result.contains("<!--"))
        #expect(result.contains("<b>bold"))
    }
}
