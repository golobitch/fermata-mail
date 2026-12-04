import Testing
@testable import FermataScreens

/// The final review's stray end tag (RF-DM-4): the walk reads which elements are open as HTML's
/// tree builder does (`HTMLTreeShape`), in quirks mode with the head open, and has no answer where
/// HTML moves an element or opens one again. Each case gives, for each element with an id, the
/// elements HTML opens it in, outermost first. The app's `TreeShapeWebKitTests` hold the same
/// markup to WebKit.
struct HTMLTreeShapeTests {
    static let followed: [(html: String, ancestors: [String: [String]])] = [
        // A block closes an open paragraph; another paragraph does too.
        (##"<p>a<div id="b">b</div>"##, ["b": []]),
        (##"<p>a<p id="b">b"##, ["b": []]),
        (##"<blockquote><p>a<blockquote id="x">b"##, ["x": ["blockquote"]]),
        (##"<center><p>a<hr id="h">b<span id="x">c</span>"##, ["h": ["center"], "x": ["center"]]),
        // The final review's case: `</p>` with no paragraph open closes nothing.
        (##"<p><div><span id="s" style="background-color:rgb(255,255,0)">see</p><div id="f">Friday</div></span></div>"##,
         ["s": ["div"], "f": ["div", "span"]]),
        (##"<div>a</p><span id="x">b</span></div>"##, ["x": ["div"]]),
        // `</p>` closes what is open inside the paragraph.
        (##"<p><span>a</p><i id="x">b</i>"##, ["x": []]),
        // A list item, a term or a description closes the one before it, past a div.
        (##"<ul><li>a<li id="b">b<ul><li>c<li id="d">d</ul><li id="e">e</ul>"##, ["b": ["ul"], "d": ["ul", "li", "ul"], "e": ["ul"]]),
        (##"<dl><dt>a<dd id="b">b<dt id="c">c</dl>"##, ["b": ["dl"], "c": ["dl"]]),
        (##"<li>a<div><li id="x">b"##, ["x": []]),
        (##"<ol><li>a<p>b</li><li id="x">c</ol>"##, ["x": ["ol"]]),
        // A heading closes the heading open, and any heading's end tag closes it.
        (##"<h1>a<h2 id="x">b</h2>"##, ["x": []]),
        (##"<h1>a</h2><p id="x">b</p>"##, ["x": []]),
        // The end tag of a block closes what is open inside it; the end tag of an inline closes
        // nothing past a block, and an inline inside it.
        (##"<div><span>a</div><i id="x">b</i>"##, ["x": []]),
        (##"<span><div>a</span><i id="x">b</i></div>"##, ["x": ["span", "div"]]),
        (##"<span>a<p id="x">b</span>c<i id="y">d</i>"##, ["x": ["span"], "y": ["span", "p"]]),
        (##"<i>a<span>b</i><u id="x">c</u>"##, ["x": []]),
        (##"<b>a<p>b</p></b><i id="x">c</i>"##, ["x": []]),
        (##"<p><font color="#cc0000">a</font></p><p id="x">b</p>"##, ["x": []]),
        // An `a` closes the `a` open, when nothing lies between.
        (##"<a href="#1">a<a id="x" href="#2">b</a>"##, ["x": []]),
        (##"<ruby>a<rt>b<rt id="x">c</ruby>"##, ["x": ["ruby"]]),
        // `</body>` and `</html>` close nothing.
        (##"<div>a</body></html><p id="x">footer</p>"##, ["x": ["div"]]),
        (##"<html><head><style>p{margin:0}</style></head><body><div id="x">a</div></body></html>"##, ["x": ["html", "body"]]),
        // Tables: the body and row HTML opens where none is written, a cell or row closing the one
        // before it, a formatting element closing with its cell, and an end tag that closes nothing
        // past a cell. In quirks mode a table opens inside a paragraph.
        (##"<table><tr><td>a<td id="b">b<tr id="r"><td id="c">c</table>"##,
         ["b": ["table", "tbody", "tr"], "r": ["table", "tbody"], "c": ["table", "tbody", "tr"]]),
        (##"<table><td id="c">x</td></table>"##, ["c": ["table", "tbody", "tr"]]),
        (##"<table><col id="k"><tr><td id="c">x</table>"##, ["k": ["table", "colgroup"], "c": ["table", "tbody", "tr"]]),
        (##"<table><caption id="c">t</caption><tr><td id="d">x</table>"##, ["c": ["table"], "d": ["table", "tbody", "tr"]]),
        (##"<table><tbody><tr><td>a</tbody><tr><td id="x">b</table>"##, ["x": ["table", "tbody", "tr"]]),
        (##"<table><tr><td>a<th id="x">b</table>"##, ["x": ["table", "tbody", "tr"]]),
        (##"<table><tr><td><b>a</td><td id="x">b</td></tr></table>"##, ["x": ["table", "tbody", "tr"]]),
        (##"<div><table><tr><td>a</div><b id="x">b</b></td></tr></table></div>"##, ["x": ["div", "table", "tbody", "tr", "td"]]),
        (##"<p>a<table><tr><td id="c">x</td></tr></table>"##, ["c": ["p", "table", "tbody", "tr"]]),
        // An element with no content in a row goes in front of the table, and isn't reported.
        (##"<table><tr><hr id="h"><td id="c">x</table>"##, ["c": ["table", "tbody", "tr"]]),
    ]

    /// Markup HTML rebuilds, which the walk doesn't follow.
    static let notFollowed = [
        // A formatting element closed by another element's end tag, or by a block's start tag, is
        // opened again round what follows.
        ##"<p><b>a</p>b"##,
        ##"<div><b>a</div>b"##,
        ##"<p><i>a<div>b"##,
        ##"<ul><li><b>a<li>b</ul>"##,
        // The adoption agency moves a block out of a formatting element.
        ##"<b>a<div>b</b>c</div>"##,
        ##"<a href="#1">a<div><a href="#2">b</a></div>"##,
        // An element in a table outside its cells moves out in front of the table; a table part
        // outside a table is dropped; a table where a row goes closes the table; a row in a caption
        // closes the caption.
        ##"<table><tr><span>x</span></tr></table>"##,
        ##"<td>x</td>"##,
        ##"<table><tr><table>"##,
        ##"<table><caption>a<tr><td>b</table>"##,
        // A body's attributes once the body has started go to the body already open.
        ##"<div>a</div><body bgcolor="#ffff00">b"##,
        ##"<image src="x">"##,
        // Text closes a column group, so a template after it may be in the table.
        ##"<table><colgroup>x<template></template><col></table>"##,
        // WebKit stops nesting at 512 open elements (review of this fix, I1).
        String(repeating: "<div>", count: 509)
            + ##"<span style="background-color:#ffff00">Due <span style="color:#000000">Friday</span></span>"##,
    ]

    @Test func elementsOpenAsHTMLOpensThem() {
        for (html, ancestors) in Self.followed {
            #expect(BodyDarkening.openElements(ofElementsWithIDsIn: html) == ancestors, "\(html)")
        }
    }

    @Test func markupHTMLRebuildsIsNotFollowed() {
        for html in Self.notFollowed {
            #expect(BodyDarkening.openElements(ofElementsWithIDsIn: html) == nil, "\(html)")
        }
    }

    /// An end tag names an element by code point: `</xe\u{301}>` doesn't close `<x\u{E9}>`, and an
    /// inline's end tag stops at a block.
    @Test func namesAreComparedByCodePoint() {
        #expect(HTMLTreeShape.kept(afterEndTag: "xe\u{301}", open: ["div", "x\u{E9}"]) == 2)
        #expect(HTMLTreeShape.kept(afterEndTag: "x\u{E9}", open: ["div", "x\u{E9}"]) == 1)
        #expect(HTMLTreeShape.kept(afterEndTag: "x\u{E9}", open: ["x\u{E9}", "div"]) == 2)
    }
}
