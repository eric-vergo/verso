/**
 * Copyright (c) 2024 Lean FRO LLC. All rights reserved.
 * Released under Apache 2.0 license as described in the file LICENSE.
 * Author: David Thrane Christiansen
 */

// @ts-check

import { domainMappers, searchPagePath, searchPriorities } from "./domain-mappers.js";
import { loadSearchIndex, registerSearch } from "./search-box.js";

/** Whether the page loads a full-text search index (`search-index.js`); see also below. */
const hasSearchIndex = "versoSearchIndex" in window;

// TODO: add the search box to the template
/**
 * Builds the search box itself.
 *
 * The `autocorrect` attribute is Safari-only. It is required to prevent autocorrect on iOS.
 * The `verso-search-results` class is shared with the full-page search results view so
 * domain-specific styling (written to `domain-display.css`) applies in both places.
 * @returns {HTMLDivElement}
 */
const buildSearchBox = () => {
    const input = document.createElement("div");
    input.id = "cb1-input";
    input.className = "cb_edit";
    input.setAttribute("contenteditable", "true");
    input.setAttribute("role", "searchbox");
    input.setAttribute("placeholder", hasSearchIndex ? "Search..." : "Jump to...");
    input.setAttribute("aria-autocomplete", "list");
    input.setAttribute("aria-expanded", "false");
    input.setAttribute("aria-controls", "cb1-listbox");
    input.setAttribute("aria-haspopup", "listbox");
    input.setAttribute("aria-label", "Search");
    input.setAttribute("spellcheck", "false");
    input.setAttribute("autocorrect", "false");
    input.setAttribute("autocapitalize", "none");
    input.setAttribute("inputmode", "search");

    const group = document.createElement("div");
    group.className = "group";
    group.append(input);

    const listbox = document.createElement("ul");
    listbox.id = "cb1-listbox";
    listbox.setAttribute("role", "listbox");
    listbox.setAttribute("aria-label", "Results");

    const combobox = document.createElement("div");
    combobox.className = "combobox combobox-list";
    combobox.append(group, listbox);

    const wrapper = document.createElement("div");
    wrapper.id = "search-wrapper";
    wrapper.className = "verso-search-results";
    wrapper.append(combobox);
    return wrapper;
};

// Initialize search box
const data = fetch("xref.json").then((data) => data.json());
// Leaving the page before `load` aborts the fetch. The rejection is handled here because the
// handler that reports failures is attached only on `load`.
data.catch(() => {});
const docPrioritiesPromise = loadSearchIndex();
/**
 * Runs `f` once the page has loaded. The configuration that this module imports is fetched, so the
 * page may have finished loading before the module runs.
 * @param {() => void} f
 */
const whenLoaded = (f) => {
    if (document.readyState === "complete") f();
    else window.addEventListener("load", f);
};
whenLoaded(() => {
    // Pages that render their own search UI (e.g. the full-page search results view,
    // which has a plain input next to live-updating results) opt out of the header
    // combobox entirely by declaring a `[data-search-host]` element. Those pages still
    // get access to the index data: they import `search-box.js`'s pure helpers
    // directly.
    if (document.querySelector("[data-search-host]")) return;
    const mount = document.querySelector("header");
    if (!mount) return;
    mount.append(buildSearchBox());
    // The placeholder offers full-text search while the page loads the index; if the index cannot
    // be loaded, only names can be found, and the placeholder says so.
    /** @type {Promise<unknown> | undefined} */
    const indexPromise = /** @type {any} */ (window).versoSearchIndex;
    indexPromise?.then((loaded) => {
        if (!loaded)
            document.getElementById("cb1-input")?.setAttribute("placeholder", "Jump to...");
    });
    const searchWrapper = document.querySelector(".combobox-list");
    if (!(searchWrapper instanceof HTMLElement)) return;
    Promise.all([data, docPrioritiesPromise]).then(([data, docPriorities]) => {
        // `searchPagePath` is set in `search-config.json` (written by `emitSearchBox`) when the
        // genre provides a full-page search results view. Absent → Enter-without-selection stays
        // a no-op.
        registerSearch({
            searchWrapper,
            data,
            domainMappers,
            searchPriorities,
            docPriorities,
            searchPagePath,
        });
    });
});
