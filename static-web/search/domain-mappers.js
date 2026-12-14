/**
 * Copyright (c) 2026 Lean FRO LLC. All rights reserved.
 * Released under Apache 2.0 license as described in the file LICENSE.
 * Authors: Eric Vergo, Claude (Anthropic)
 */

// Enable typescript
// @ts-check

// The search box's configuration: how each documentation domain's entries in `xref.json` become
// searchable items, the priorities of the results, and the path of the full-page search view. Verso
// writes it as data, `search-config.json` next to this module, and this module turns it into the
// domain mappers that the search box uses. Mappers that a site gives as JavaScript code come from
// `custom-domain-mappers.js`, which Verso generates only for them.

import { renderSuggestion, searchablesOf } from "./domain-searchables.js";

/**
 * @typedef {import("./search-box.js").DomainMappers} DomainMappers
 * @typedef {import("./search-box.js").SearchPrioritiesInput} SearchPrioritiesInput
 * @typedef {import("./domain-searchables.js").Searchables} Searchables
 * @typedef {{displayName: string, className: string, searchables: Searchables}} DomainConfig
 * @typedef {{
 *   searchPagePath: string | null,
 *   priorities: SearchPrioritiesInput,
 *   domains: Record<string, DomainConfig>,
 *   customDomains: boolean,
 * }} SiteSearchConfig
 */

const configUrl = new URL("search-config.json", import.meta.url);

/** @type {SiteSearchConfig} */
const config = await fetch(configUrl).then((response) => {
    if (!response.ok) {
        throw new Error(
            `Failed to load ${configUrl.href}: ${response.status} ${response.statusText}`,
        );
    }
    return response.json();
});

/** @type {DomainMappers} */
const customMappers = config.customDomains
    ? (await import(new URL("custom-domain-mappers.js", import.meta.url).href)).domainMappers
    : {};

/**
 * The domain mappers of the site, by domain name.
 * @type {DomainMappers}
 */
export const domainMappers = {
    ...Object.fromEntries(
        Object.entries(config.domains).map(([domainId, domain]) => [
            domainId,
            {
                dataToSearchables: searchablesOf(domainId, domain.searchables),
                displayName: domain.displayName,
                className: domain.className,
                ...(domain.searchables.kind === "suggestions"
                    ? { customRender: renderSuggestion }
                    : {}),
            },
        ]),
    ),
    ...customMappers,
};

/**
 * The priorities of the site's search results.
 * @type {SearchPrioritiesInput}
 */
export const searchPriorities = config.priorities;

/**
 * The site-root-relative path of the full-page search results view, if the site has one.
 * @type {string | null}
 */
export const searchPagePath = config.searchPagePath ?? null;
