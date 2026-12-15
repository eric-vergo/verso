# Released under Apache 2.0 license as described in the file LICENSE.
# Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
"""Exercise the generated links without a server or external network access."""

import json
from pathlib import Path
import subprocess
from urllib.parse import parse_qs, urlencode, urlsplit

import pytest
from playwright.sync_api import expect

ORIGIN = "http://localhost"
SECTION = "Verso.Genre.Manual.section"


@pytest.fixture(scope="session")
def manual(tmp_path_factory):
    destination = tmp_path_factory.mktemp("manual")
    source = Path(__file__).with_name("SectionLinks.lean")
    subprocess.run(
        [
            "lake", "env", "lean", "--run", str(source), "--output", str(destination),
            "--with-html-single", "--with-html-multi", "--without-tex",
        ],
        cwd=source.parent.parent,
        check=True,
    )
    return destination


@pytest.fixture(params=["html-single", "html-multi"])
def sections(request, manual, page):
    root = manual / request.param

    def serve(route):
        url = urlsplit(route.request.url)
        path = (root / url.path.lstrip("/")).resolve()
        if url.netloc != "localhost" or not path.is_relative_to(root.resolve()):
            return route.abort()
        if path.is_dir():
            path /= "index.html"
        if path.is_file():
            return route.fulfill(path=path)
        route.fulfill(status=404, body="")

    page.route("**/*", serve)
    return json.loads((root / "xref.json").read_text())[SECTION]["contents"]


def target(sections, name):
    entry, = sections[name]
    return ORIGIN + entry["address"] + "#" + entry["id"]


def find(page, name):
    page.goto(ORIGIN + "/find/?" + urlencode({"domain": SECTION, "name": name}))


def test_generated_links(page, sections):
    examples = {
        "α": "Alpha", "β": "Beta", "___": "Literal", "a ?&+#/%": "Reserved",
        "Mixed é": "Accent", "Mixed ê": "Other", "Mixed e\u0301": "Combining",
        "section-945": "Fixed", "one γ": "Solo",
    }
    assert len({sections[key][0]["id"] for key in examples}) == len(examples)
    page.goto(ORIGIN)
    for name, text in examples.items():
        url = target(sections, name)
        if name in ("α", "β"):
            link = page.get_by_role("link", name=text, exact=True)
            assert link.evaluate("a => a.href") == url
            link.click()
        else:
            page.goto(url)
        expect(page).to_have_url(url)
        heading = page.locator(":target")
        expect(heading.locator("..")).to_contain_text(text + " text.")
        permalink = heading.locator('a[title="Permalink"]').evaluate("a => a.href")
        params = parse_qs(urlsplit(permalink).query)
        assert params["name"] == [name]
        assert params["canonical"] == ["1"]
        page.goto(permalink)
        expect(page).to_have_url(url)
        page.goto(ORIGIN)


def test_old_links(page, sections):
    for spelling, name in [("α", "α"), ("one-___", "one γ"), ("Mixed e\u0301", "Mixed e\u0301")]:
        find(page, spelling)
        expect(page).to_have_url(target(sections, name))
    find(page, "one δ")
    expect(page).to_have_title("Not found: 'one δ'")
    for slug, names in [("___", ["α", "β", "___"]), ("Mixed-___", ["Mixed é", "Mixed ê"])]:
        find(page, slug)
        expect(page).to_have_title(f"Ambiguous: '{slug}'")
        links = page.locator("#message").get_by_role("link")
        expect(links).to_have_count(len(names))
        for name in names:
            link = links.filter(has=page.get_by_text(name, exact=True))
            expect(link).to_have_attribute("href", target(sections, name))
        if slug == "___":
            expect(links.filter(has_text="Topic —")).to_have_count(1)
        links.first.focus()
        destination = links.first.get_attribute("href")
        page.keyboard.press("Enter")
        expect(page).to_have_url(destination)
