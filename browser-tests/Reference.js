// Released under Apache 2.0 license as described in the file LICENSE.
// Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)

// The widths of the contents and of the page can change independently.
(mode) => {
    const assert = (ok, message) => {
        if (!ok) throw Error(mode + ": " + message);
    };
    const css = element => getComputedStyle(element);
    const root = document.documentElement;
    const main = document.querySelector("main");
    const list = main.querySelector("section > dl");
    const panel = main.querySelector("section > pre:not([class])");
    const [term, definition, next] = [...list.children].map(el => el.getBoundingClientRect());
    const dark = mode === "dark" || mode === "narrow";
    const ink = dark ? "rgb(243, 246, 255)" : "rgb(21, 46, 66)";
    const accent = dark ? "rgb(141, 193, 255)" : "rgb(20, 79, 176)";
    const paper = dark ? "rgb(19, 29, 42)" : "rgb(255, 255, 255)";
    assert(css(root).backgroundColor === paper, "page background");
    assert(css(list.querySelector("dd")).color === ink, "definition text");
    assert(css(list.querySelector("dt")).color === accent, "term color");
    assert(css(panel).borderInlineStartWidth === "3px", "instruction panel");
    assert(root.scrollWidth <= innerWidth, "page overflow");
    if (mode === "print" || mode === "narrow") {
        assert(term.bottom <= definition.top && definition.bottom <= next.top, "stacked terms");
    } else {
        assert(term.right < definition.left && term.top === definition.top, "paired terms");
        assert(next.top >= definition.bottom, "row order");
        // A second definition must not shift the remaining terms into the definition column.
        const extra = list.querySelector("dd").cloneNode(true);
        list.children[1].after(extra);
        assert(css(list).display === "block", "multiple definitions");
        extra.remove();
        root.style.setProperty("--verso-toc-user-width", "780px");
        assert(css(list).display === "block", "resized contents");
        root.style.removeProperty("--verso-toc-user-width");
        assert(css(list).display === "grid", "restored contents");
    }
    if (mode === "print") {
        assert(css(root).colorScheme === "light", "print color scheme");
        assert(main.getBoundingClientRect().left === 0, "printed contents gap");
        assert(css(document.querySelector("#toc")).display === "none", "printed contents");
        assert(css(panel).whiteSpace === "pre-wrap", "printed code");
    }
    return true;
}
