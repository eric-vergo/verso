# Released under Apache 2.0 license as described in the file LICENSE.
# Authors: Eric Vergo and GPT-6.3 Astra (OpenAI)

import pytest
from playwright.sync_api import Browser, Page, expect


def test_drawer_keyboard(page: Page, server: str):
    page.set_viewport_size({"width": 390, "height": 844})
    page.goto(f"{server}/")
    toggle = page.get_by_role("button", name="Table of contents", exact=True)
    toc = page.locator("#toc")
    search = page.get_by_role("searchbox", name="Search").first
    search.focus()
    page.keyboard.press("Tab")
    expect(toggle).to_be_focused()
    expect(toggle).to_have_attribute("aria-expanded", "false")
    expect(toc.get_by_role("link")).to_have_count(0)
    page.keyboard.press("Tab")
    expect(toc.locator(":focus")).to_have_count(0)

    for key in ("Enter", "Space"):
        toggle.press(key)
        expect(toggle).to_have_attribute("aria-expanded", "true")
        expect(toc.get_by_role("link").first).to_be_visible()
        expect(page.locator("main")).to_have_attribute("inert", "")
        page.keyboard.press("Tab")
        expect(toc.locator(":focus")).to_have_count(1)
        expect(toc.locator("input.toggle-split-toc").first).to_have_accessible_name(
            "Table of Contents"
        )
        page.keyboard.press("Escape")
        expect(toggle).to_be_focused()
        expect(toggle).to_have_attribute("aria-expanded", "false")
        expect(toc).to_be_hidden()
        expect(page.locator("main[inert]")).to_have_count(0)

    toggle.click()
    page.set_viewport_size({"width": 701, "height": 844})
    expect(toc).to_be_focused()
    expect(toggle).to_have_count(0)
    expect(page.locator("main[inert]")).to_have_count(0)
    toc.get_by_role("link").first.focus()
    page.set_viewport_size({"width": 700, "height": 844})
    expect(toc).to_be_hidden()
    expect(toggle).to_be_focused()


def test_drawer_without_scripts(browser: Browser, server: str):
    page = browser.new_page(java_script_enabled=False, viewport={"width": 390, "height": 844})
    try:
        page.goto(f"{server}/")
        toggle = page.get_by_role("checkbox", name="Table of contents", exact=True)
        toc = page.locator("#toc")
        expect(toc).to_be_hidden()
        toggle.press("Space")
        expect(toc.get_by_role("link").first).to_be_visible()
        page.keyboard.press("Tab")
        section = toc.locator("input.toggle-split-toc").first
        expect(section).to_be_focused()
        expect(section).to_have_accessible_name("Table of Contents")
        expect(page.locator("main").get_by_role("link")).to_have_count(0)
        expect(page.locator("header").get_by_role("link")).to_have_count(0)
        page.keyboard.press("Shift+Tab")
        expect(toggle).to_be_focused()
        page.keyboard.press("Space")
        expect(toc).to_be_hidden()
        expect(page.locator("main").get_by_role("link").first).to_be_visible()
    finally:
        page.close()


@pytest.mark.parametrize("scripts", [True, False])
def test_nested_drawer_traversal(browser: Browser, server: str, scripts: bool):
    page = browser.new_page(java_script_enabled=scripts, viewport={"width": 390, "height": 844})
    try:
        page.goto(f"{server}/Building-Documents/Elaboration/")
        toggle = page.get_by_role(
            "button" if scripts else "checkbox", name="Table of contents", exact=True
        )
        toggle.press("Space")
        toc = page.locator("#toc")
        sections = toc.get_by_role("checkbox")
        titles = ["Table of Contents", "Building Documents", "Elaboration"]
        expect(sections).to_have_count(len(titles))
        for i, title in enumerate(titles):
            expect(sections.nth(i)).to_have_accessible_name(title)

        # Expand the book so the traversal includes every level.
        page.keyboard.press("Tab")
        expect(sections.first).to_be_focused()
        expect(sections.first).not_to_be_checked()
        page.keyboard.press("Space")
        expect(sections.first).to_be_checked()
        page.keyboard.press("Shift+Tab")
        expect(toggle).to_be_focused()

        # Include extra stops such as the theme picker, but bound the walk
        # so that a focus loop fails instead of hanging the test.
        stops = toc.locator("a[href]:visible, input.toggle-split-toc")
        visited = []
        for _ in range(toc.locator("*").count() + 1):
            page.keyboard.press("Tab")
            if page.evaluate("document.activeElement === document.body"):
                break
            assert toc.locator(":focus").count(), "Focus moved behind the open drawer"
            index = stops.evaluate_all("els => els.indexOf(document.activeElement)")
            if index >= 0:
                visited.append(index)
        else:
            pytest.fail("Tab did not leave the drawer")
        assert visited == list(range(stops.count()))

        # Return from browser chrome to the disclosure, then reach page content.
        page.keyboard.press("Tab")
        expect(toggle).to_be_focused()
        page.keyboard.press("Space")
        expect(toc).to_be_hidden()
        page.keyboard.press("Tab")
        expect(page.locator("main :focus")).to_have_count(1)
    finally:
        page.close()


@pytest.mark.parametrize("scripts", [True, False])
@pytest.mark.parametrize("width", [390, 1200])
def test_collapsed_section_navigation(browser: Browser, server: str, scripts: bool, width: int):
    page = browser.new_page(java_script_enabled=scripts, viewport={"width": width, "height": 240})
    try:
        page.goto(f"{server}/Building-Documents/Elaboration/")
        toc = page.locator("#toc")
        book = toc.get_by_role("checkbox", name="Table of Contents", exact=True)
        chapter = toc.get_by_role("checkbox", name="Building Documents", exact=True)
        contents = toc.locator(".split-toc.book table")
        links = contents.get_by_role("link")
        if width == 390:
            page.get_by_role(
                "button" if scripts else "checkbox", name="Table of contents", exact=True
            ).press("Space")
            page.keyboard.press("Tab")
        else:
            book.focus()
        expect(book).to_be_focused()
        expect(links).to_have_count(0)
        page.keyboard.press("Tab")
        expect(chapter).to_be_focused()

        page.keyboard.press("Shift+Tab")
        page.keyboard.press("Space")
        expect(book).to_be_checked()
        page.keyboard.press("Tab")
        expect(links.first).to_be_focused()

        # After scrolling away from the focused link, Tab must bring the next
        # disclosure's visible label into view, even in a short window.
        links.last.focus()
        toc.evaluate("nav => nav.scrollTop = 0")
        page.keyboard.press("Tab")
        expect(chapter).to_be_focused()
        expect(chapter.locator("..")).to_be_in_viewport()
        assert toc.evaluate("nav => nav.scrollTop > 0")

        page.keyboard.press("Shift+Tab")
        expect(links.last).to_be_focused()
        if scripts:
            # Activate without first moving focus off the link.
            book.evaluate("input => input.click()")
        else:
            book.press("Space")
        expect(book).to_be_focused()
        expect(links).to_have_count(0)
        page.keyboard.press("Tab")
        expect(chapter).to_be_focused()
    finally:
        page.close()
