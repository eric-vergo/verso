# Released under Apache 2.0 license as described in the file LICENSE.
# Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
"""Check the Reference stylesheet on a rendered manual."""

from pathlib import Path
import subprocess

from playwright.sync_api import expect


def test_reference(tmp_path, page):
    source = Path(__file__).with_name("Reference.lean")
    subprocess.run(
        [
            "lake", "env", "lean", "--run", str(source), "--output", str(tmp_path),
            "--with-html-single", "--without-html-multi", "--without-tex",
        ],
        cwd=source.parent.parent,
        check=True,
    )
    page.context.set_offline(True)
    page.goto((tmp_path / "html-single" / "index.html").as_uri())
    check = "mode => (" + source.with_suffix(".js").read_text() + ")(mode)"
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
    page.set_viewport_size({"width": 780, "height": 820})
    page.emulate_media(media="print", color_scheme="dark")
    assert page.evaluate(check, "print") is True
