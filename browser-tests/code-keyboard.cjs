/**
 * Released under Apache 2.0 license as described in the file LICENSE.
 * Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
 *
 * With playwright-core installed, run node browser-tests/code-keyboard.cjs chromium webkit.
 * Set CHROME to select a local Chromium executable. All requests are intercepted.
 */
const assert = require("node:assert/strict");
const { join } = require("node:path");
const { chromium, webkit } = require("playwright-core");

const root = "https://example.invalid/";
const assets = [
    "vendored-js/tippy/tippy.css",
    "static-web/highlighted-code.css",
    "vendored-js/popper/popper.min.js",
    "vendored-js/tippy/tippy.umd.min.js",
    "static-web/highlighted-code.js",
];
const token = (name, id) =>
    `<span class="token const" data-verso-hover="${id}">${name}</span>`;
const inline = (name, id) => `<code class="hl lean inline">${token(name, id)}</code>`;
const html = `<!doctype html><meta charset="utf-8">
${assets.map(a => a.endsWith(".css")
    ? `<link rel="stylesheet" href="${a}">` : `<script src="${a}"></script>`).join("\n")}
<style>
body { margin-top: 160px }
code.block { white-space: pre; width: 220px; overflow: auto }
.narrow { display:none }
@media(max-width:500px) { .wide {display:none} .narrow {display:inline} }
</style>
<button id="start">Start</button>
<code id="sample" class="hl lean block">${token("alpha", 0)} <a href="#end" id="native">${token("beta",1)}</a> ${" ".repeat(80)}${token("alpha",0)}</code>
<pre class="hl lean">${token("unknown", 99)}</pre>
<pre class="hl lean"><span style="display:none">${token("hidden",0)}</span></pre>
<code class="hl lean inline">${token("inline", 0)}</code>
<pre id="sig" class="hl lean signature block"><span class="wide">${token("wide",0)}</span><span class="narrow">${token("narrow",0)}</span> ${token("last",1)}</pre>
<pre id="field" class="hl lean name-and-type">${token("field",1)}</pre>
<pre id="mixed" class="hl lean lean-output"><span class="has-info information" data-verso-hover="0"><span class="hover-container" hidden><span class="hover-info messages">Message ${token("copy",1)}</span></span>#eval</span></pre>
<p id="prose">Compare <strong>${inline("alpha",0)}</strong> and ${inline("unknown",99)}
<span aria-hidden="true">${inline("alternate",0)}</span>
<a id="reference" href="#end">${inline("beta",1)}</a>.</p>
<p>Undocumented ${inline("unknown",99)}</p>
<p><span style="display:none">${inline("hidden",0)}</span></p>
<p aria-hidden="true">${inline("alternate",0)}</p>
<p class="hover-info">${inline("copy",0)}</p>
<p tabindex="-1">${inline("managed",0)}</p>
<p hidden>${inline("hidden",0)}</p>
<p><span contenteditable="true" tabindex="-1">${inline("editor",0)}</span></p>
<p aria-readonly="true">${inline("readonly",0)}</p>
<p><span tabindex="-1">${inline("managed",0)}</span></p>
<button id="end">End</button>
<p id="responsive"><span class="narrow">${inline("compact",0)}</span></p>
<dialog><pre id="modal" class="hl lean">${token("modal",1)}</pre></dialog>`;
const docs = ["alpha : Nat", 'beta : Bool <a href="#more">More</a>'];

async function check(browser, mode) {
    const page = await browser.newPage({ offline: true, javaScriptEnabled: mode !== "off" });
    const errors = [];
    page.on("pageerror", e => errors.push(e.message));
    await page.route("**/*", route => {
        const url = route.request().url();
        if (url === root) return route.fulfill({ contentType: "text/html", body: html });
        if (url === root + "-verso-docs.json") return route.fulfill({ json: mode === "empty" ? {} : docs });
        const asset = assets.find(a => root + a === url);
        if (asset) return route.fulfill({ path: join(__dirname, "..", asset) });
        errors.push(url);
        return route.abort();
    });
    try {
        await page.goto(root);
        if (mode !== "off") await page.waitForFunction(() => !!document.querySelector(".token")._tippy);
        const press = key => page.keyboard.press(
            key.endsWith("Tab") && browser.browserType() === webkit ? "Alt+" + key : key);
        const focus = () => page.evaluate(() => document.activeElement.id);
        const source = () => page.locator("#sample").innerText();
        const text = await source();
        const prose = page.locator("#prose");
        const original = await prose.textContent();
        // Select a real token without using the clipboard or changing browser permissions.
        const selectToken = async () => {
            await page.locator("#sample").evaluate(block => block.scrollLeft = 0);
            await page.locator("#sample .token").first().dblclick({ timeout: 3000 });
            return page.locator("body").evaluate(e => e.ownerDocument.getSelection().toString());
        };
        await press("Tab");
        assert.equal(await focus(), "start");
        if (mode === "on") {
            await page.hover("#field .token");
            await page.locator('.tippy-box[data-state="visible"]').waitFor({ timeout: 2000 });
        }
        await press("Tab");
        if (mode !== "on") {
            assert.equal(await focus(), "native");
            await press("Tab");
            // Inline messages need no entry in the documentation table.
            if (mode === "empty") {
                assert.equal(await focus(), "mixed");
                await press("Tab");
            }
            assert.equal(await focus(), "reference");
            await press("Tab");
            assert.equal(await focus(), "end");
            return [text, await selectToken(), original];
        }
        assert.equal(await focus(), "sample");
        assert.equal(await page.locator("#responsive").getAttribute("tabindex"), null);
        const tip = page.locator('.tippy-box[data-state="visible"]');
        const current = page.locator(".verso-doc-current");
        const checkTerm = async (name, detail) => {
            await tip.waitFor({ timeout: 2000 });
            assert.equal(await current.innerText(), name);
            assert.ok((await tip.innerText()).includes(detail));
            assert.ok((await tip.innerText()).includes("←"));
            const description = await page.evaluate(() => {
                const id = document.activeElement.getAttribute("aria-describedby");
                return document.getElementById(id)?.textContent;
            });
            assert.ok(description?.includes(detail));
            const box = await tip.boundingBox();
            assert.ok(box.x >= 0 && box.x + box.width <= page.viewportSize().width);
        };
        await checkTerm("alpha", "alpha : Nat");
        await press("Shift+ArrowRight");
        await checkTerm("alpha", "alpha : Nat");
        await page.evaluate(() => getSelection().removeAllRanges());
        await press("ArrowRight");
        await checkTerm("beta", "beta : Bool");
        await press("Enter");
        assert.equal(await page.evaluate(() => document.activeElement.getAttribute("href")), "#more");
        await press("Escape");
        assert.equal(await focus(), "sample");
        assert.equal(await tip.count(), 0);
        await press("ArrowRight");
        await checkTerm("alpha", "alpha : Nat");
        assert.ok(await page.locator("#sample").evaluate(e => e.scrollLeft > 0));
        await press("ArrowLeft");
        await checkTerm("beta", "beta : Bool");
        assert.equal(await source(), text);
        await press("Enter");
        await press("Shift+Tab");
        assert.equal(await focus(), "sample");
        await press("ArrowLeft");
        await press("ArrowRight");
        await press("Enter");
        await press("Tab");
        assert.equal(await focus(), "native");
        assert.equal(await tip.count(), 0);
        await press("Tab");
        assert.equal(await focus(), "sig");
        await checkTerm("wide", "alpha : Nat");
        await page.setViewportSize({ width: 340, height: 600 });
        await page.waitForFunction(() => document.querySelector(".verso-doc-current")?.innerText === "narrow");
        await checkTerm("narrow", "alpha : Nat");
        await press("ArrowRight");
        await checkTerm("last", "beta : Bool");
        await press("Tab");
        assert.equal(await focus(), "field");
        await checkTerm("field", "beta : Bool");
        await press("Escape");
        await press("Escape");
        assert.equal(await tip.count(), 0);
        await press("Tab");
        assert.equal(await focus(), "mixed");
        await checkTerm("#eval", "Message");
        assert.ok((await tip.innerText()).includes("alpha : Nat"));
        assert.ok((await tip.innerText()).includes("1 of 1"));
        await press("Tab");
        assert.equal(await focus(), "prose");
        assert.equal(await page.locator("p[tabindex='0']").count(), 2);
        assert.equal(await page.locator("code.inline[tabindex]").count(), 0);
        await checkTerm("alpha", "alpha : Nat");
        assert.ok((await tip.innerText()).includes("1 of 2"));
        await prose.evaluate(p => getSelection().selectAllChildren(p.querySelector("strong")));
        await press("ArrowRight");
        await checkTerm("alpha", "alpha : Nat");
        await page.evaluate(() => getSelection().removeAllRanges());
        await press("ArrowLeft");
        await checkTerm("beta", "beta : Bool");
        await press("Enter");
        assert.equal(await page.evaluate(() => document.activeElement.getAttribute("href")), "#more");
        await press("Escape");
        assert.equal(await focus(), "prose");
        // The stationary pointer may be over the field behind the closed tooltip.
        await page.waitForTimeout(300);
        assert.equal(await tip.count(), 0);
        await press("ArrowRight");
        await checkTerm("alpha", "alpha : Nat");
        await press("Tab");
        assert.equal(await focus(), "reference");
        assert.equal(await tip.count(), 0);
        assert.equal(await page.locator("#reference").getAttribute("href"), "#end");
        assert.equal(await prose.textContent(), original);
        await press("Tab");
        assert.equal(await focus(), "end");
        assert.equal(page.url(), root);
        assert.equal(await current.count(), 0);
        await press("Tab");
        assert.equal(await focus(), "responsive");
        await checkTerm("compact", "alpha : Nat");
        await press("Escape");
        await page.mouse.move(5, 5);
        await page.hover("#field .token");
        await tip.waitFor({ timeout: 2000 });
        assert.ok((await tip.innerText()).includes("beta : Bool"));
        await press("Escape");
        await page.mouse.move(5, 5);
        assert.equal(await page.locator("#native").getAttribute("href"), "#end");
        assert.equal(await page.locator(".token[tabindex]").count(), 0);
        const selected = await selectToken();
        await page.evaluate(() => {
            getSelection().removeAllRanges();
            document.querySelector("dialog").showModal();
        });
        assert.equal(await focus(), "modal");
        await press("ArrowRight");
        await checkTerm("modal", "beta : Bool");
        await press("Enter");
        await press("Escape");
        assert.equal(await focus(), "modal");
        assert.equal(await page.locator("dialog[open]").count(), 1);
        assert.equal(await current.count(), 0);
        return [text, selected, original];
    } finally {
        await page.close();
        assert.deepEqual(errors, []);
    }
}

(async () => {
    const engines = process.argv.slice(2);
    for (const name of engines.length ? engines : ["chromium", "webkit"]) {
        const browser = await ({ chromium, webkit })[name].launch({
            executablePath: name === "chromium" ? process.env.CHROME : undefined,
        });
        try {
            const original = await check(browser, "off");
            assert.equal(original[1], "alpha");
            assert.deepEqual(await check(browser, "empty"), original);
            assert.deepEqual(await check(browser, "on"), original);
            console.log(name, "passed");
        } finally {
            await browser.close();
        }
    }
})().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
