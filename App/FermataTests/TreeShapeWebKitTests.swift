import AppKit
import Foundation
import Testing
import WebKit
@testable import Fermata
@testable import FermataScreens

/// The final review's stray end tag (RF-DM-4): the darkening walk reads which elements an email's
/// tags open as WebKit's own parser does, on the page Fermata shows a body on (quirks mode, the
/// head open), in the web view the app shows it in. Each element with an id the walk reports sits
/// in the same elements in both. The root, the head and the body are left out of WebKit's, since
/// it always opens them. The markup is `HTMLTreeShapeTests`' and a few more.
@MainActor
struct TreeShapeWebKitTests {
    static let markup = [
        ##"<p>a<div id="b">b</div>"##,
        ##"<p>a<p id="b">b"##,
        ##"<blockquote><p>a<blockquote id="x">b"##,
        ##"<center><p>a<hr id="h">b<span id="x">c</span>"##,
        ##"<p><div><span id="s" style="background-color:rgb(255,255,0)">see</p><div id="f">Friday</div></span></div>"##,
        ##"<div>a</p><span id="x">b</span></div>"##,
        ##"<p><span>a</p><i id="x">b</i>"##,
        ##"<ul><li>a<li id="b">b<ul><li>c<li id="d">d</ul><li id="e">e</ul>"##,
        ##"<dl><dt>a<dd id="b">b<dt id="c">c</dl>"##,
        ##"<li>a<div><li id="x">b"##,
        ##"<ol><li>a<p>b</li><li id="x">c</ol>"##,
        ##"<h1>a<h2 id="x">b</h2>"##,
        ##"<h1>a</h2><p id="x">b</p>"##,
        ##"<div><span>a</div><i id="x">b</i>"##,
        ##"<span><div>a</span><i id="x">b</i></div>"##,
        ##"<span>a<p id="x">b</span>c<i id="y">d</i>"##,
        ##"<i>a<span>b</i><u id="x">c</u>"##,
        ##"<b>a<p>b</p></b><i id="x">c</i>"##,
        ##"<p><font color="#cc0000">a</font></p><p id="x">b</p>"##,
        ##"<a href="#1">a<a id="x" href="#2">b</a>"##,
        ##"<ruby>a<rt>b<rt id="x">c</ruby>"##,
        ##"<div>a</body></html><p id="x">footer</p>"##,
        ##"<html><head><style>p{margin:0}</style></head><body><div id="x">a</div></body></html>"##,
        ##"<table><tr><td>a<td id="b">b<tr id="r"><td id="c">c</table>"##,
        ##"<table><td id="c">x</td></table>"##,
        ##"<table><col id="k"><tr><td id="c">x</table>"##,
        ##"<table><caption id="c">t</caption><tr><td id="d">x</table>"##,
        ##"<table><tbody><tr><td>a</tbody><tr><td id="x">b</table>"##,
        ##"<table><tr><td>a<th id="x">b</table>"##,
        ##"<table><tr><td><b>a</td><td id="x">b</td></tr></table>"##,
        ##"<div><table><tr><td>a</div><b id="x">b</b></td></tr></table></div>"##,
        ##"<p>a<table><tr><td id="c">x</td></tr></table>"##,
        // Held to WebKit alone.
        ##"<dl><dd>a<div><dt id="x">b</div></dl>"##,
        ##"<p>a<ul><li id="x">b</ul>"##,
        ##"<span>a<h1 id="x">b</h1>c</span><i id="y">d</i>"##,
        ##"<table><thead><tr><th>a<tbody><tr><td id="x">b</table>"##,
        ##"<div><ruby>a<rb>b<rt id="x">c<rtc id="y">d</ruby></div>"##,
        ##"<table><colgroup><col><col></colgroup><tr><td id="x">a</table>"##,
        ##"<table><colgroup><col id="k"><tbody><tr><td id="x">a</table>"##,
        ##"<a href="#1"><span>a<a id="x" href="#2">b</a></span>"##,
        ##"<marquee><p>a</marquee><p id="x">b"##,
        ##"<blockquote><div>a</blockquote><p id="x">b"##,
        ##"<table><tr><td>a</table><p id="x">b"##,
        ##"<ul><li>a<table><tr><td>b<li id="x">c</td></tr></table></ul>"##,
        ##"<table><tr><hr id="h"><td id="c">x</table>"##,
        ##"<nobr>a<nobr id="x">b</nobr>"##,
        ##"<b><b><b><b><b id="x">a</b></b></b></b></b><i id="y">c</i>"##,
        ##"<table><tr><td><marquee>a</marquee><b id="x">b</b></td></tr></table>"##,
        ##"<p>a<search id="x">b</search>"##,
        ##"<div><keygen id="k"><span id="x">a</span></div>"##,
        ##"<ruby>a<rp>(</rp><rt id="x">b<rp id="y">)</rp></ruby>"##,
        ##"<div><template><p>a</p></template><span id="x">b</span></div>"##,
        String(repeating: "<div>", count: 490) + ##"<span id="s">a<i id="x">b</i></span>"##,
    ]

    @Test func elementsOpenAsWebKitOpensThem() async throws {
        for html in Self.markup {
            let walk = try #require(BodyDarkening.openElements(ofElementsWithIDsIn: html), "\(html)")
            let webKit = try await Self.ancestorsInWebKit(BodyPolicy.document(for: html))
            // An element HTML moves in front of a table isn't reported by the walk.
            #expect(Set(walk.keys).isSubset(of: webKit.keys), "\(html)")
            #expect(webKit.filter { walk[$0.key] != nil } == walk.mapValues { $0.filter { !Self.alwaysOpen.contains($0) } },
                    "\(html)")
        }
    }

    private static let alwaysOpen: Set<String> = ["html", "head", "body"]

    /// Each element with an id in `page` as WebKit parses it, with the elements it sits in,
    /// outermost first, read from the app's own script world.
    private static func ancestorsInWebKit(_ page: String) async throws -> [String: [String]] {
        let webView = BodyWebKit.makeWebView()
        webView.loadHTMLString(page, baseURL: nil)
        let script = """
            (() => {
              if (document.readyState !== 'complete' || !document.querySelector('meta[http-equiv]')) { return null; }
              const out = {};
              for (const element of document.querySelectorAll('[id]')) {
                const chain = [];
                for (let node = element.parentElement; node; node = node.parentElement) {
                  if (!['html', 'head', 'body'].includes(node.localName)) { chain.unshift(node.localName); }
                }
                out[element.id] = chain;
              }
              return JSON.stringify(out);
            })()
            """
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if let json = try? await webView.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient) as? String {
                return try JSONDecoder().decode([String: [String]].self, from: Data(json.utf8))
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("the page never loaded")
        return [:]
    }
}
