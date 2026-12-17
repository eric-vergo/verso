/**
 * Released under Apache 2.0 license as described in the file LICENSE.
 * Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
 *
 * From the repository root with Node, the playwright package and its Chromium and WebKit installed,
 * run
 *     node browser-tests/search-availability.cjs
 * The checks run in both engines, or in those named as arguments (`chromium`, `webkit`).
 * For a separate Playwright installation set NODE_PATH to its node_modules directory.
 * To use another Chromium executable set CHROME to its full path. No server or build is needed.
 * The fixture intercepts every request, including navigation under a nested site root.
 */
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");
const playwright = require("playwright");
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
        const details = options.broad ? { broad: true, fullPage: options.fullPage } : options;
        throw new Error(`Search failed with ${JSON.stringify(details)}`, { cause: error });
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
    let buckets = 0;
    const { fault, action } = options;
    await page.route("**/*", async route => {
        const url = route.request().url();
        if (!url.startsWith(root)) return route.abort();
        const path = new URL(url).pathname.slice(new URL(root).pathname.length);
        if (options.badBox && path.endsWith("unicode-input-component.min.js")) {
            return route.fulfill({ contentType: "text/javascript", body:
                "export class InputAbbreviationRewriter { constructor() { throw new Error('refused'); } }" });
        }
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
                priorities: {}, customDomains: false, searchPagePath: action ? null : "/find/",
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
            if (action) await pending;
            if (++buckets === 1) {
                if (fault === "missing") return route.fulfill({ status: 404 });
                if (fault === "invalid") {
                    return route.fulfill({ json: { [doc.id]: { ...doc, context: null } } });
                }
                if (fault === "unmatched") {
                    const other = { ...doc, header: "Other", contents: "Unrelated" };
                    return route.fulfill({ json: { [doc.id]: other } });
                }
            }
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
    if (options.submit) {
        await box.focus();
        await page.keyboard.insertText("Demo.beta");
        await page.getByRole("option").waitFor();
        await page.keyboard.press("Escape");
        await page.keyboard.press("Enter");
        await page.waitForURL(root + "find/?q=Demo.beta");
        await page.locator(".search-result-link").waitFor();
    } else if (options.broad) {
        await box.focus();
        await page.keyboard.insertText("Group");
        const summary = fullPage ? "225 results" : "Showing 30 from the top 30 matches";
        await page.getByText(summary, { exact: true }).waitFor();
        assert.equal(await page.locator(".search-result-link").count(), fullPage ? 225 : 30);
    } else if (fault || action) {
        await checkBucket(page, options, release);
        assert.ok(buckets > 0);
    } else if (options.badBox || (badConfig || xref.status || xref.json !== names) && !hasText) {
        await status.getByText(/Search unavailable/).waitFor();
        assert.equal(await box.count(), 0);
        assert.equal(await page.locator('[contenteditable], #search-wrapper, .search-result-link').count(), 0);
        await page.getByRole("link", { name: "Chapter" }).press("Enter");
        await page.waitForURL(root + "ch/");
    } else {
        await box.waitFor({ state: "attached" });
        assert.equal(await status.count(), 0);
        if (delay) assert.equal(await page.evaluate(() => document.activeElement.tagName), "A");
        if (fullPage && !delay) {
            assert.equal(await box.evaluate(el => el === document.activeElement), !query);
        }
        if (query && !fullPage && !delay) {
            assert.equal(await page.evaluate(() => document.activeElement.tagName), "BODY");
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
        if (options.pointer) await link.click();
        else if (fullPage) {
            await link.press("Enter");
        } else {
            await page.keyboard.press("ArrowDown");
            await page.keyboard.press("Enter");
        }
        await page.waitForURL(root + (hasText ? "ch/?terms=Calculus#text" : "ch/#Demo.%CE%B2"));
    }
    assert.deepEqual(errors, []);
    assert.equal(requests, options.submit ? 2 : 1);
    await page.close();
}

// Use a single insertion to avoid warming a bucket with a prefix of the query.
async function checkBucket(page, { fullPage, fault, action, retry, xref }, release) {
    const box = page.getByRole("searchbox");
    const rows = page.locator(".search-result-link");
    const status = page.locator(fullPage ? "#search-page-count" : ".more-results");
    const request = page.waitForRequest("**/searchIndex_*.json");
    await box.focus();
    await page.keyboard.insertText("Calculus");
    await request;
    if (action) {
        // A working name must already be selectable while the text request is withheld.
        await rows.waitFor();
        if (action === "clear") await box.clear();
        else if (action === "miss") await page.keyboard.insertText("xyz");
        else if (action === "new") await box.fill("Different");
        else await page.keyboard.press(action);
        if (fullPage) assert.equal(await rows.filter({ hasText: "Calculus" }).count(), 0);
        const response = page.waitForResponse("**/searchIndex_*.json");
        release();
        await (await response).finished();
        await page.evaluate(() => new Promise(done =>
            requestAnimationFrame(() => requestAnimationFrame(done))));
        if (["Tab", "Escape", "Enter"].includes(action)) {
            assert.equal(await box.getAttribute("aria-expanded"), "false");
            assert.equal(await page.locator(".full-text").count(), 0);
            if (action === "Tab") {
                // In WebKit the Tab key leaves the box but passes over links by default.
                const webkit = page.context().browser().browserType().name() === "webkit";
                assert.equal(await page.evaluate(() => document.activeElement.tagName), webkit ? "BODY" : "A");
            }
            return;
        }
        if (action === "new") {
            await rows.getByText("Different", { exact: false }).first().waitFor();
            assert.equal(await rows.count(), 1);
            return;
        }
        if (action === "clear" || action === "miss") {
            if (fullPage) await status.filter({ hasText: /0 results|Type a query/ }).waitFor();
            assert.equal(await rows.count(), 0);
            if (!fullPage) {
                if (action === "clear") assert.equal(await box.getAttribute("aria-expanded"), "false");
                await page.keyboard.press("ArrowDown");
                assert.equal(await box.getAttribute("aria-activedescendant"), "");
                await page.keyboard.press("Enter");
                assert.equal(page.url(), root + "start/");
            }
            return;
        }
        await rows.nth(1).waitFor();
        const active = await box.getAttribute("aria-activedescendant");
        assert.equal(active, await page.locator("li.demo").getAttribute("id"));
        await page.keyboard.press("Enter");
    } else {
        const expected = fault === "unmatched"
            ? (fullPage ? "1 result" : "Showing 1/1 results")
            : xref.status ? "Results unavailable."
            : (fullPage ? "1 result. Some results unavailable." : "Showing 1. Some results unavailable.");
        await status.filter({ hasText: expected }).waitFor();
        assert.equal(await status.textContent(), expected);
        assert.equal(await rows.count(), xref.status ? 0 : 1);
        if (retry) {
            await box.clear();
            await page.keyboard.insertText("Calculus");
            await rows.nth(1).waitFor();
            await status.filter({ hasText: fullPage ? "2 results" : "Showing 2/2 results" }).waitFor();
            if (fullPage) {
                await page.getByLabel("Full-text").uncheck();
                await status.filter({ hasText: "1 of 2 results" }).waitFor();
                assert.equal(await rows.count(), 1);
            }
            return;
        }
        if (xref.status) return;
        if (fullPage) await rows.press("Enter");
        else {
            await page.keyboard.press(fault === "invalid" ? "ArrowUp" : "ArrowDown");
            await page.keyboard.press("Enter");
        }
    }
    await page.waitForURL(root + "ch/#Demo.%CE%B2");
}

async function checkEngine(engine) {
    const browser = await playwright[engine].launch(engine === "chromium" ? {
        headless: true, executablePath: process.env.CHROME,
        args: ["--disable-background-networking", "--host-resolver-rules=MAP * ~NOTFOUND"],
    } : { headless: true });
    try {
        await check(browser, { fullPage: false, xref: { json: names }, submit: true });
        await check(browser, { fullPage: false, xref: { json: names }, pointer: true });
        const missing = { status: 404, body: "missing" };
        for (const fullPage of [false, true]) {
            const contents = Object.fromEntries(Array.from({ length: 225 }, (_, i) =>
                [`Group${i}`, [{ address: "/ch/", id: String(i) }]]));
            await check(browser, { fullPage, broad: true, xref: { json: { demo: { contents } } } });
            const mixed = { fullPage, text: true, xref: { json: { demo: { contents: {
                Calculus: names.demo.contents["Demo.beta"],
                Different: [{ address: "/ch/", id: "other" }],
            } } } } };
            for (const fault of ["missing", "invalid", "unmatched"]) {
                await check(browser, { ...mixed, fault });
                if (fault !== "unmatched") {
                    await check(browser, { ...mixed, fault, xref: missing });
                    await check(browser, { ...mixed, fault, retry: true });
                }
            }
            const actions = ["clear", "miss", "new"];
            if (!fullPage) actions.push("Tab", "Escape", "Enter", "ArrowDown");
            for (const action of actions) await check(browser, { ...mixed, action });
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
        await check(browser, { fullPage: false, xref: { json: names }, query: "Demo.beta", delay: true });
        await check(browser, { fullPage: false, xref: { json: names }, text: true, badBox: true });
        await check(browser, { fullPage: true, xref: missing, text: true, query: "Calculus" });
        console.log(`Search availability checks passed in ${engine}`);
    } finally {
        await browser.close();
    }
}

(async () => {
    const engines = process.argv.slice(2);
    for (const engine of engines.length ? engines : ["chromium", "webkit"]) await checkEngine(engine);
})();
