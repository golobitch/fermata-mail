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

    // MARK: Raw-text elements (task 2.0d)

    /// A browser ends these at their first end tag, whatever comes before it, so a "tag" that
    /// seems to hide the end tag in an attribute is really text, and what follows is live.
    @Test(arguments: ["style", "textarea", "title", "xmp", "script", "iframe", "noembed", "noframes"])
    func rawTextEndsAtItsEndTag(_ element: String) {
        let result = clean("<\(element)><a title=\"</\(element)><img src=x onerror=alert(1)>\">")
        #expect(!result.lowercased().contains("onerror"))
        #expect(!result.contains("alert("))
    }

    /// In SVG and MathML a style element holds markup, so its text keeps no "<" for a browser to read.
    @Test func keptStyleTextHasNoMarkup() {
        let result = clean("<svg><style><img src=x onerror=alert(1)></style></svg><style>p{color:red}</style>")
        for kept in result.ranges(of: /<style>(.*?)<\/style>/.dotMatchesNewlines()) {
            #expect(!result[kept].dropFirst("<style>".count).dropLast("</style>".count).contains("<"))
        }
        #expect(!result.lowercased().contains("<img"))
        #expect(result.contains("<style>p{color:red}</style>"))
    }

    @Test func endTagMatchIsCaseInsensitive() {
        #expect(!clean("<STYLE>x</sTyLe><img onerror=y>").lowercased().contains("onerror"))
    }

    @Test func endTagNeedsADelimiter() {
        let result = clean("<style>a</stylex><img src=x onerror=y></style>")
        #expect(!result.lowercased().contains("<img"), "</stylex> does not end the style, so the img is text")
    }

    @Test func plaintextRunsToTheEnd() {
        let result = clean("<p>a</p><plaintext><img src=x onerror=y></p>")
        #expect(!result.lowercased().contains("<img"))
        #expect(result.hasPrefix("<p>a</p>"))
    }

    /// Whether noscript holds markup depends on the browser's scripting flag, so its tags go and
    /// its content is sanitised as markup, which is safe either way.
    @Test func noscriptContentIsSanitisedAsMarkup() {
        let result = clean("<noscript><img src=x onerror=alert(1)></noscript><noscript><a title=\"</noscript><img onerror=y>\">x</a>")
        #expect(!result.lowercased().contains("<noscript"))
        #expect(!result.contains("alert("))
        #expect(result.contains("<img src=\"x\">"))
    }

    /// Task 2.7a: an image from the message's own parts keeps its cid: source for the viewer.
    @Test func keepsCidSources() {
        #expect(clean("<img src=\"cid:logo@example.test\" width=\"80\">").contains("src=\"cid:logo@example.test\""))
    }
}
