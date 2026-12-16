/**
 * Released under Apache 2.0 license as described in the file LICENSE.
 * Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
 *
 * From the repository root with Node, the playwright package and its Chromium installed, run
 *     node browser-tests/search-availability.cjs
 * For a separate Playwright installation set NODE_PATH to its node_modules directory.
 * To use another Chromium executable set CHROME to its full path. No server or build is needed.
 * The fixture intercepts every request, including navigation under a nested site root.
 */
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");
const { chromium } = require("playwright");
const elasticlunr = require("../vendored-js/elasticlunr/elasticlunr.min.js");

const root = "https://example.invalid/book/";
const names = { demo: { contents: { "Demo.beta": [{ address: "/ch/", id: "Demo.β" }] } } };
const doc = { id: "/ch/#text", header: "Calculus", contents: "Calculus tutorial", context: "" };
const index = elasticlunr(function () {
    this.addField("header");
    this.addField("contents");
});
index.addDoc(doc);
const bucket = Buffer.from(doc.id).reduce((n, b) => (n + b) % 256, 0);
const assets = new Map();
for (const name of [
    "search-init.js", "search-box.js", "search-page.js", "search-index.js", "domain-mappers.js",
    "domain-searchables.js", "fuzzysort.min.js", "unicode-input.min.js", "unicode-input-component.min.js",
]) {
    assets.set("search/" + name, readFileSync(join(__dirname, "../static-web/search", name)));
}
assets.set("elastic.js", readFileSync(require.resolve("../vendored-js/elasticlunr/elasticlunr.min.js")));

function html(fullPage, engine) {
    return `<!doctype html><meta charset="utf-8"><base href="../">
        <header></header><a href="ch/">Chapter</a>
        <script src="search/fuzzysort.min.js"></script>
        ${engine ? '<script src="elastic.js"></script>' : ""}
        <script src="search/search-index.js"></script>
        <script type="module" src="search/search-init.js"></script>
        ${fullPage ? `<div data-search-host class="search-page-host"></div>
          <main id="search-page-results"></main>
          <script type="module" src="search/search-page.js"></script>` : ""}`;
}

async function check(browser, options) {
    try {
        await exercise(browser, options);
    } catch (error) {
        throw new Error(`Search failed with ${JSON.stringify(options)}`, { cause: error });
    }
}

async function exercise(browser, options) {
    const { fullPage, xref, text, engine = true, delay, query = "", badConfig, badVersion } = options;
    const page = await browser.newPage({ offline: true, serviceWorkers: "block" });
    page.setDefaultTimeout(3000);
    const errors = [];
    page.on("pageerror", error => {
        console.error("Page error", error.message);
        errors.push(error.message);
    });
    let release;
    const pending = new Promise(resolve => { release = resolve; });
    let requests = 0;
    await page.route("**/*", async route => {
        const url = route.request().url();
        if (!url.startsWith(root)) return route.abort();
        const path = new URL(url).pathname.slice(new URL(root).pathname.length);
        if (assets.has(path)) {
            return route.fulfill({ contentType: "text/javascript", body: assets.get(path) });
        }
        if (path === "ch/") {
            return route.fulfill({ contentType: "text/html", body: '<p id="Demo.β">β</p><p id="text">Text</p>' });
        }
        if (path === "start/" || path === "find/") {
            return route.fulfill({ contentType: "text/html", body: html(path === "find/", engine) });
        }
        if (path === "search/search-config.json") {
            if (badConfig) return route.fulfill({ json: { domains: null } });
            return route.fulfill({ json: {
                domains: { demo: { displayName: "Documentation", className: "demo", searchables: { kind: "names" } } },
                priorities: {}, customDomains: false, searchPagePath: "/find/",
            } });
        }
        if (path === "xref.json") {
            requests++;
            if (delay) await pending;
            return xref.abort ? route.abort() : route.fulfill(xref);
        }
        if (text && path === "search/searchIndex.json") {
            return route.fulfill({ json: { index: index.toJSON(), version: badVersion ? null : "demo" } });
        }
        if (text && path === `search/searchIndex_${bucket}.demo.json`) {
            return route.fulfill({ json: { [doc.id]: doc } });
        }
        return route.fulfill({ status: 404, body: "missing" });
    });
    const box = page.getByRole("searchbox");
    const status = page.getByRole("status");
    await page.goto(root + (fullPage ? "find/" : "start/") + (query ? "?q=" + query : ""));
    if (delay) {
        await status.getByText("Loading search…").waitFor();
        assert.equal(await box.count(), 0);
        await page.getByRole("link", { name: "Chapter" }).focus();
        release();
    }
    const hasText = text && engine && !badVersion;
    if ((badConfig || xref.status || xref.json !== names) && !hasText) {
        await status.getByText(/Search unavailable/).waitFor();
        assert.equal(await box.count(), 0);
        assert.equal(await page.locator('[contenteditable], .search-result-link').count(), 0);
        await page.getByRole("link", { name: "Chapter" }).press("Enter");
        await page.waitForURL(root + "ch/");
    } else {
        await box.waitFor({ state: "attached" });
        assert.equal(await status.count(), 0);
        if (delay) assert.equal(await page.evaluate(() => document.activeElement.tagName), "A");
        if (fullPage && !delay) {
            assert.equal(await box.evaluate(el => el === document.activeElement), !query);
        }
        if (query) {
            assert.equal(await box.evaluate(el => el.value ?? el.textContent), query);
        } else {
            await box.focus();
            if (!fullPage) {
                assert.equal(await box.getAttribute("placeholder"), hasText ? "Search..." : "Jump to...");
                await page.keyboard.type("\\alpha");
                await page.keyboard.press("Tab");
                assert.equal(await box.textContent(), "α");
                await box.clear();
            }
            await page.keyboard.type(hasText ? "Calculus" : "Demo.beta");
        }
        if (query && !fullPage) await box.focus();
        const link = page.locator(".search-result-link");
        await link.waitFor();
        assert.equal(await link.count(), 1);
        if (fullPage) {
            await link.press("Enter");
        } else {
            await page.keyboard.press("ArrowDown");
            await page.keyboard.press("Enter");
        }
        await page.waitForURL(root + (hasText ? "ch/?terms=Calculus#text" : "ch/#Demo.%CE%B2"));
    }
    assert.deepEqual(errors, []);
    assert.equal(requests, 1);
    await page.close();
}

(async () => {
    const browser = await chromium.launch({
        headless: true, executablePath: process.env.CHROME,
        args: ["--disable-background-networking", "--host-resolver-rules=MAP * ~NOTFOUND"],
    });
    try {
        const missing = { status: 404, body: "missing" };
        for (const fullPage of [false, true]) {
            for (const xref of [
                missing, { abort: true }, { status: 404, json: names }, { body: "{" }, { body: "null" },
                { json: {} }, { json: { demo: { contents: { Broken: [{}] } } } },
            ]) {
                await check(browser, { fullPage, xref });
            }
            await check(browser, { fullPage, xref: missing, text: true, engine: false });
            await check(browser, { fullPage, xref: { json: names }, badConfig: true });
            await check(browser, { fullPage, xref: { json: names }, badConfig: true, text: true });
            await check(browser, { fullPage, xref: { json: names }, text: true, badVersion: true });
            await check(browser, { fullPage, xref: missing, text: true, badVersion: true });
            await check(browser, { fullPage, xref: missing, delay: true });
            await check(browser, { fullPage, xref: missing, text: true, delay: true });
            await check(browser, { fullPage, xref: { body: "{" }, text: true });
            await check(browser, { fullPage, xref: { json: names }, delay: true });
            await check(browser, { fullPage, xref: { json: names }, text: true });
        }
        await check(browser, { fullPage: false, xref: { json: names }, query: "Demo.beta" });
        await check(browser, { fullPage: true, xref: missing, text: true, query: "Calculus" });
        console.log("Search availability checks passed");
    } finally {
        await browser.close();
    }
})();
