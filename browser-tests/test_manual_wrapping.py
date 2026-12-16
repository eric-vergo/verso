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
          <table class="tabular">
            <thead><tr><th>Constant</th><th>Type</th></tr></thead>
            <tbody><tr><td><p><code class="hl lean inline">{name}</code></p></td>
              <td><p>String</p></td></tr>
              <tr><td><p class="plain">{name}</p></td><td><p>String</p></td></tr>
            </tbody>
          </table>
        </section>
        """,
    )
    for width, scheme in [(320, "light"), (320, "dark"), (1280, "light")]:
        page.set_viewport_size({"width": width, "height": 820})
        page.emulate_media(color_scheme=scheme)
        page.evaluate("document.fonts.ready")
        for selector in [".section-toc a", ".license-info a", ".where", "code", ".plain"]:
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

    expect(column.get_by_role("table")).to_be_visible()
    expect(column.locator(".license-info a")).to_have_attribute("href", url)
