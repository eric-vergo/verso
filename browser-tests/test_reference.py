# Released under Apache 2.0 license as described in the file LICENSE.
# Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
"""Check the Reference stylesheet on a rendered manual."""

from pathlib import Path
import subprocess

import pytest
from playwright.sync_api import expect

from hover_media import require_hover_media


def mode_check(name):
    return "mode => (" + Path(__file__).with_name(name).read_text() + ")(mode)"


@pytest.fixture(scope="module")
def manual_url(tmp_path_factory):
    tmp_path = tmp_path_factory.mktemp("reference")
    source = Path(__file__).with_name("Reference.lean")
    subprocess.run(
        [
            "lake", "env", "lean", "--run", str(source), "--output", str(tmp_path),
            "--with-html-single", "--without-html-multi", "--without-tex",
        ],
        cwd=source.parent.parent,
        check=True,
    )
    return (tmp_path / "html-single" / "index.html").as_uri()


@pytest.fixture
def reference(page, manual_url):
    page.context.set_offline(True)
    page.goto(manual_url)
    return page


def test_reference(reference):
    page = reference
    check = mode_check("Reference.js")
    page.set_viewport_size({"width": 1280, "height": 820})
    page.emulate_media(color_scheme="light")
    assert page.evaluate(check, "light") is True
    page.emulate_media(color_scheme="dark")
    assert page.evaluate(check, "dark") is True

    themes = page.get_by_role("radiogroup", name="Color theme")
    themes.get_by_role("radio", name="Light").click()
    assert page.evaluate(check, "light") is True
    page.emulate_media(color_scheme="light")
    themes.get_by_role("radio", name="Dark").click()
    assert page.evaluate(check, "dark") is True

    link = page.locator("main p a").first
    link.focus()
    page.keyboard.press("Shift+Tab")
    page.keyboard.press("Tab")
    expect(link).to_be_focused()
    expect(link).to_have_css("outline-style", "solid")

    page.set_viewport_size({"width": 320, "height": 820})
    assert page.evaluate(check, "narrow") is True
    blocks = page.locator("main section > code.hl.lean.block")
    original = blocks.all_inner_texts()
    assert any("#eval" in text and len(text) > 90 for text in original)
    page.set_viewport_size({"width": 780, "height": 820})
    page.emulate_media(media="print", color_scheme="dark")
    assert page.evaluate(check, "print") is True
    assert page.evaluate(mode_check("ReferenceCode.js"), "print") == original


def test_reference_hover(reference):
    page = reference
    require_hover_media(page)
    page.set_viewport_size({"width": 1280, "height": 820})
    themes = page.get_by_role("radiogroup", name="Color theme")
    keyword = page.locator(".hl.lean .has-info.information > .keyword").filter(has_text="#eval")
    choices = [("dark", "Light"), ("light", "Dark"), ("light", "Auto"), ("dark", "Auto")]
    for system, choice in choices:
        page.emulate_media(color_scheme=system)
        themes.get_by_role("radio", name=choice).click()
        keyword.hover()
        ratio = page.evaluate(mode_check("ReferenceCode.js"), "hover")
        assert ratio >= 4.5, (system, choice, ratio)
