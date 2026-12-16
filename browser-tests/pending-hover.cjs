/**
 * Released under Apache 2.0 license as described in the file LICENSE.
 * Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
 *
 * With playwright-core and its browsers installed, run
 *     node browser-tests/pending-hover.cjs chromium webkit
 * Set CHROME to select a local Chromium executable.
 * All requests are intercepted. No site build or server is needed.
 */
const assert = require("node:assert/strict");
const { join } = require("node:path");
const { chromium, webkit } = require("playwright-core");

const root = "https://example.invalid/";
const html = `<!doctype html><meta charset="utf-8">
<link rel="stylesheet" href="vendored-js/tippy/tippy.css">
<script src="vendored-js/popper/popper.min.js"></script>
<script src="vendored-js/tippy/tippy.umd.min.js"></script>
<script src="static-web/highlighted-code.js"></script>
<style>body { margin: 120px; font-size: 24px } #beta { margin-left: 120px }</style>
<code class="hl lean">
  <span class="typed token" data-verso-hover="0">outer
    <span class="const token" tabindex="0" id="alpha" data-verso-hover="1"><b>al</b><i>pha</i></span>
  </span>
  <span class="const token" tabindex="0" id="beta" data-verso-hover="2">beta</span>
</code><input id="after"><img src="picture.svg" alt="">`;
const docs = ["outer", "alpha : Nat", "beta : Bool"];

async function check(browser, actions, expected, mode = "docs") {
    const page = await browser.newPage({ offline: true });
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    page.on("console", msg => {
        if (msg.type() === "error") errors.push(msg.text());
    });
    const response = Promise.withResolvers();
    const picture = Promise.withResolvers();
    const requested = page.waitForRequest(root + "-verso-docs.json", { timeout: 5000 });
    const assets = [
        "vendored-js/tippy/tippy.css",
        "vendored-js/popper/popper.min.js",
        "vendored-js/tippy/tippy.umd.min.js",
        "static-web/highlighted-code.js",
    ];
    await page.route("**/*", async route => {
        const url = route.request().url();
        if (url === root) return route.fulfill({ contentType: "text/html", body: html });
        if (url === root + "-verso-docs.json") return route.fulfill(await response.promise);
        if (url === root + "picture.svg") {
            await picture.promise;
            return route.fulfill({
                contentType: "image/svg+xml",
                body: '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>',
            });
        }
        const asset = url.slice(root.length);
        if (url.startsWith(root) && assets.includes(asset)) {
            return route.fulfill({ path: join(__dirname, "..", asset) });
        }
        errors.push(url);
        return route.abort();
    });
    try {
        await page.goto(root, { waitUntil: "domcontentloaded" });
        if (mode !== "early") {
            picture.resolve();
            await requested;
        }
        for (const action of actions) {
            if (action === "Tab" || action === "Escape") await page.keyboard.press(action);
            else if (action === "leave") await page.mouse.move(5, 5);
            else await page.hover(action);
        }
        const focus = () => page.evaluate(() => document.activeElement.id);
        const before = await focus();
        assert.equal(await page.evaluate(() => !!document.querySelector("#alpha")._tippy), false);
        if (mode === "early") {
            assert.equal(await page.evaluate(() => document.readyState), "interactive");
            picture.resolve();
            await requested;
        }
        if (mode === "failure") {
            const logged = page.waitForEvent("console", msg =>
                msg.text().startsWith("Failed to load hover data:"));
            response.resolve({ contentType: "application/json", body: "{" });
            await logged;
            assert.equal(errors.length, 1);
            return;
        }
        response.resolve({ json: docs });
        await page.waitForFunction(() => !!document.querySelector("#alpha")._tippy);
        const tips = page.locator('.tippy-box[data-state="visible"]');
        async function verify(text) {
            if (text) await tips.first().waitFor({ timeout: 2500 });
            else await page.waitForTimeout(450); // Allow the normal show delay and transition.
            assert.deepEqual(await tips.allTextContents(), text ? [text] : []);
        }
        await verify(expected);
        assert.equal(await focus(), before);
        if (expected) {
            const token = await page.locator(expected === docs[1] ? "#alpha" : "#beta").boundingBox();
            const tip = await tips.boundingBox();
            assert.ok(tip.x < token.x + token.width && tip.x + tip.width > token.x);
            assert.ok(Math.abs(tip.y + tip.height - token.y) < 20);
            if (mode === "early") {
                await page.keyboard.press("Escape");
                assert.equal(await focus(), before);
            }
        }
        if (before === "beta") await page.keyboard.press("Tab");
        if (before === "alpha" && mode !== "early") await page.focus("#after");
        if (mode !== "early") await page.mouse.move(5, 5);
        await verify(null);
        await page.mouse.move(5, 5);
        await page.hover("#alpha b");
        await verify(docs[1]);
        const current = await focus();
        await page.evaluate(() => {
            window.addEventListener("keydown", event => {
                if (event.key === "Escape") window.escapeReceived = !event.defaultPrevented;
            });
        });
        await page.keyboard.press("Escape");
        await verify(null);
        assert.equal(await focus(), current);
        assert.equal(await page.evaluate(() => window.escapeReceived), true);
        if (!actions.length) {
            await page.mouse.move(5, 5);
            await page.keyboard.press("Tab");
            await verify(docs[1]);
            await page.keyboard.press("Escape");
            await verify(null);
            assert.equal(await focus(), "alpha");

            // Hold Tippy's show delay while the pointer enters both nested triggers.
            await page.focus("#after");
            const point = await page.locator("#alpha b").boundingBox();
            const start = new Date("2025-01-01T00:00:00Z");
            await page.clock.install({ time: start });
            await page.clock.pauseAt(new Date(start.getTime() + 1000));
            await page.mouse.move(point.x + 2, point.y + 2);
            assert.equal(await tips.count(), 0);
            await page.keyboard.press("Escape");
            await page.clock.runFor(500);
            assert.deepEqual(await tips.allTextContents(), []);
            await page.mouse.move(5, 5);
            await page.clock.runFor(500);
            await page.mouse.move(point.x + 2, point.y + 2);
            await page.clock.runFor(500);
            await verify(docs[1]);
        }
        assert.deepEqual(errors, []);
    } finally {
        await page.close();
    }
}

(async () => {
    const engines = process.argv.slice(2);
    for (const name of engines.length ? engines : ["chromium", "webkit"]) {
        const browser = await ({ chromium, webkit })[name].launch({
            executablePath: name === "chromium" ? process.env.CHROME : undefined,
        });
        try {
            for (const args of [
                [[], null],
                [["#alpha b"], docs[1]],
                [["Tab"], docs[1]],
                [["#alpha b", "#alpha i"], docs[1]],
                [["#alpha b", "#beta"], docs[2]],
                [["#alpha b", "leave"], null],
                [["Tab", "Tab"], docs[2]],
                [["Tab", "Tab", "Tab"], null],
                [["#alpha b", "Escape", "#alpha i"], null],
                [["Tab", "Escape"], null],
                [["#alpha b"], null, "failure"],
                [["#alpha b"], docs[1], "early"],
                [["Tab"], docs[1], "early"],
                [["#alpha b", "Escape"], null, "early"],
                [["Tab", "Escape"], null, "early"],
            ]) {
                console.log(name, ...args);
                await check(browser, ...args);
            }
        } finally {
            await browser.close();
        }
    }
})().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
