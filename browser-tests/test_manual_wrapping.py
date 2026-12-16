# Released under Apache 2.0 license as described in the file LICENSE.
# Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
"""Exercise long manual labels in the rendered site's content column."""

from pathlib import Path

import pytest
from playwright.sync_api import Page, expect


@pytest.mark.parametrize("reference", [False, True])
def test_manual_wrapping(page: Page, server: str, reference: bool):
    page.set_viewport_size({"width": 320, "height": 820})
    page.goto(f"{server}/")
    if reference:
        page.add_style_tag(path=Path(__file__).parents[1] / "static-web" / "reference.css")

    # Keep the site's stylesheet, fonts and layout. Use labels long enough to
    # overflow at phone width and short enough for one line on a wide screen.
    name = "DocumentationForTheInternationalCharacterDatabase"
    url = f"https://example.org/{name}"
    column = page.locator("main .content-wrapper")
    column.evaluate(
        "(el, markup) => el.innerHTML = markup",
        f"""
        <section>
          <ol class="section-toc"><li><a href="#license">{name}</a></li></ol>
          <section class="license-info" id="license"><a class="link" href="{url}">{url}</a></section>
          <nav class="prev-next-buttons">
            <a class="local-button" rel="next" href="#license">
              <span class="where">{name}</span><span class="arrow">→</span>
            </a>
          </nav>
        </section>
        """,
    )
    for width, scheme in [(320, "light"), (320, "dark"), (1280, "light")]:
        page.set_viewport_size({"width": width, "height": 820})
        page.emulate_media(color_scheme=scheme)
        page.evaluate("document.fonts.ready")
        for selector in [".section-toc a", ".license-info a", ".where"]:
            label = column.locator(selector)
            expect(label).to_be_visible()
            expect(label).to_have_text(url if selector == ".license-info a" else name)
            boxes = label.evaluate(
                """el => {
                    const range = document.createRange();
                    range.selectNodeContents(el);
                    const bounds = el.closest('section').getBoundingClientRect();
                    return [...range.getClientRects()].map(r =>
                        [r.left - bounds.left, bounds.right - r.right]);
                }"""
            )
            if width == 320:
                assert len(boxes) > 1, (selector, boxes)
            else:
                assert len(boxes) == 1, (selector, boxes)
            assert all(min(box) >= -1 for box in boxes), (selector, boxes)
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        if width == 320 and scheme == "light":
            column.locator(".section-toc a").click()
            expect(column.locator(".license-info:target")).to_be_visible()

    expect(column.locator(".license-info a")).to_have_attribute("href", url)


@pytest.mark.parametrize("reference", [False, True])
def test_mobile_header(page: Page, server: str, reference: bool):
    page.set_viewport_size({"width": 320, "height": 820})
    page.goto(f"{server}/")
    if reference:
        page.add_style_tag(path=Path(__file__).parents[1] / "static-web" / "reference.css")

    link = page.locator("header .header-title")
    heading = link.locator("h1")
    search = page.get_by_role("searchbox", name="Search").first
    expect(search).to_be_visible()
    heading.evaluate("el => el.textContent = 'Manuals'")
    page.evaluate("document.fonts.ready")
    assert link.evaluate("""link => {
        const title = document.createRange();
        title.selectNodeContents(link.querySelector('h1'));
        const text = title.getBoundingClientRect();
        const burger = document.querySelector('#toggle-toc-click').getBoundingClientRect();
        const search = document.querySelector('#search-wrapper').getBoundingClientRect();
        return burger.right <= text.left && text.right <= search.left &&
            link.scrollWidth <= link.clientWidth;
    }""")

    menu = page.locator("#toggle-toc-click")
    menu.click()
    expect(page.locator("#toggle-toc")).to_be_checked()
    menu.click()
    expect(page.locator("#toggle-toc")).not_to_be_checked()

    check_header_keyboard(page)


@pytest.mark.parametrize("width", [701, 1024, 1500])
def test_header_beside_resizable_contents(page: Page, server: str, width: int):
    page.set_viewport_size({"width": width, "height": 820})
    page.goto(f"{server}/")
    link = page.locator("header .header-title")
    heading = link.locator("h1")
    search = page.get_by_role("searchbox", name="Search").first
    expect(search).to_be_visible()
    handle = page.locator(".toc-resize-handle")
    heading.evaluate("el => el.textContent = 'Manuals'")
    page.evaluate("document.fonts.ready")
    for key in [None, "Home", "End"]:
        if key:
            handle.press(key)
        assert link.evaluate("""link => {
            const title = link.getBoundingClientRect();
            const search = document.querySelector('#search-wrapper').getBoundingClientRect();
            return title.right <= search.left && link.scrollWidth <= link.clientWidth;
        }""")

    check_header_keyboard(page)


def check_header_keyboard(page: Page):
    link = page.locator("header .header-title")
    heading = link.locator("h1")
    search = page.get_by_role("searchbox", name="Search").first
    title = "A longer title for a manual with multiple chapters"
    heading.evaluate("(el, title) => el.textContent = title", title)
    expect(link).to_have_accessible_name(title)
    assert link.evaluate("""link =>
        link.getBoundingClientRect().right <=
        document.querySelector('#search-wrapper').getBoundingClientRect().left
    """)
    link.focus()
    link.press("ArrowRight")
    page.wait_for_function("document.querySelector('header .header-title').scrollLeft > 0")
    page.keyboard.press("Tab")
    expect(search).to_be_focused()
    page.keyboard.insert_text("a freely chosen long search query " * 8)
    assert search.evaluate("""el => {
        const field = el.getBoundingClientRect();
        const header = el.closest('header').getBoundingClientRect();
        const caret = getSelection().getRangeAt(0).getBoundingClientRect();
        return field.top >= header.top && field.bottom <= header.bottom &&
            el.scrollLeft > 0 && caret.left >= field.left && caret.right <= field.right;
    }""")


def check_inline_wrapping(page: Page):
    name = "Highlighted.WebAssets.tippy.border.css"
    label = page.locator("p code.hl.lean.inline").filter(has_text=name)
    for width in [700, 701, 710, 720, 721, 740, 760, 800, 850, 900]:
        page.set_viewport_size({"width": width, "height": 844})
        assert label.inner_text() == name
        assert label.evaluate("""code => {
            const p = code.closest("p").getBoundingClientRect();
            return [...code.getClientRects()].every(r =>
                r.left >= p.left - 1 && r.right <= p.right + 1);
        }"""), width
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), width
        if width == 701:
            # Long signatures keep their own horizontal scroll area.
            assert page.locator("pre.name-and-type").evaluate_all("""blocks => blocks.some(b => {
                b.scrollLeft = 20;
                const moved = b.scrollLeft > 0;
                b.scrollLeft = 0;
                return moved && ["auto", "scroll"].includes(getComputedStyle(b).overflowX);
            })""")


def test_output_formats_wrapping(browser, server: str):
    for scripts in [False, True]:
        page = browser.new_page(java_script_enabled=scripts, viewport={"width": 360, "height": 844})
        try:
            page.goto(f"{server}/Output-Formats/")
            heading = page.locator("h1#outputs")
            link = heading.get_by_role("link", name="🔗", exact=True)
            assert link.get_attribute("title") == "Permalink"
            page.evaluate("document.fonts.ready")
            check_inline_wrapping(page)
            for title in [None, "Documentation" * 8]:
                if title:
                    heading.evaluate("(h, text) => h.firstChild.data = text", title)
                for width in [360, 320, 350, 359, 361, 364, 375, 699, 700, 701, 1280]:
                    page.set_viewport_size({"width": width, "height": 844})
                    assert link.evaluate("""a => {
                        const h = a.closest('h1');
                        const text = h.firstChild;
                        const last = document.createRange();
                        last.setStart(text, text.length - 1);
                        last.setEnd(text, text.length);
                        const word = last.getBoundingClientRect();
                        const icon = a.getBoundingClientRect();
                        const bounds = h.getBoundingClientRect();
                        return icon.left >= word.right - 1 && icon.right <= bounds.right + 1 &&
                            icon.top < word.bottom && icon.bottom > word.top &&
                            document.documentElement.scrollWidth <= innerWidth;
                    }"""), (scripts, width, title)
                page.set_viewport_size({"width": 360, "height": 844})
                page.mouse.move(1, 1)
                before = heading.bounding_box()
                page.locator("main .prev-next-buttons").first.locator("a").last.focus()
                # WebKit uses Option-Tab to include native links on macOS.
                tab = "Alt+Tab" if page.context.browser.browser_type.name == "webkit" else "Tab"
                page.keyboard.press(tab)
                assert link.evaluate("a => a === document.activeElement")
                assert link.evaluate("a => getComputedStyle(a.parentElement).opacity === '1'")
                assert heading.bounding_box() == before
                page.keyboard.press(tab)
                link.hover()
                assert link.evaluate("a => getComputedStyle(a.parentElement).opacity === '1'")
                assert link.evaluate("a => a.matches(':hover')")
        finally:
            page.close()


@pytest.mark.parametrize("path, selector, word", [
    ("releases", "p code", "Verso.Genre.Manual.Markdown.HeaderMapping"),
    ("Development-Server", "p code", "follow_symlinks_outside_root"),
    ("Dependencies", ".license-info p", "combobox-autocomplete-both/"),
])
def test_long_words_in_prose(browser, server: str, path: str, selector: str, word: str):
    for scripts in [False, True]:
        page = browser.new_page(java_script_enabled=scripts, viewport={"width": 360, "height": 844})
        try:
            page.goto(f"{server}/{path}/")
            page.evaluate("document.fonts.ready")
            label = page.locator("main").locator(selector).filter(has_text=word)
            original = label.text_content()
            assert word in original
            for width in [360, 320, 375, 390, 449, 450, 570, 700, 701, 720, 745, 746, 800, 850, 900]:
                page.set_viewport_size({"width": width, "height": 844})
                assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), width
                assert label.evaluate("""element => {
                    const column = element.closest("p").getBoundingClientRect();
                    const range = document.createRange();
                    range.selectNodeContents(element);
                    return [...range.getClientRects()].every(r =>
                        r.left >= column.left - 1 && r.right <= column.right + 1);
                }"""), width
            assert label.text_content() == original
        finally:
            page.close()


def test_custom_code_wrapping(page: Page, server: str):
    """A manual can include emergency breaks in a table's minimum column widths."""
    page.set_viewport_size({"width": 320, "height": 844})
    page.goto(f"{server}/")
    page.add_style_tag(content="p code { overflow-wrap: anywhere; }")
    column = page.locator("main .content-wrapper")
    column.evaluate("""el => {
        el.innerHTML = `<table><tbody><tr>
            <td><p><code>Configuration</code></p></td>
            <td><p><code>DefaultValue</code></p></td>
            <td><p><code>Documentation</code></p></td>
        </tr></tbody></table>`;
    }""")
    page.evaluate("document.fonts.ready")
    table = column.locator("table")
    assert table.evaluate("""table => {
        const cells = [...table.querySelectorAll("code")];
        return cells.every(code => getComputedStyle(code).overflowWrap === "anywhere") &&
            cells.some(code => code.getClientRects().length > 1) &&
            table.getBoundingClientRect().right <= innerWidth;
    }""")
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
