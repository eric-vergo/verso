;(async () => {
    // Don't show hovers inside of closed tactic states
    function blockedByTactic(elem) {
        let parent = elem.parentNode;
        while (parent && "classList" in parent) {
            if (parent.classList.contains("tactic")) {
                const toggle = parent.querySelector(":scope > input.tactic-toggle");
                if (toggle) {
                    return !toggle.checked;
                }
            }
            parent = parent.parentNode;
        }
        return false;
    }

    // The innermost element under the pointer, used to show only the most specific hover
    let hoverTarget = null;
    document.addEventListener(
        "mouseover",
        (e) => {
            hoverTarget = e.target;
        },
        true,
    );

    // Visible tippy references; a tooltip is blocked while an unrelated one is visible
    const visibleTippies = new Set();
    function blockedByTippy(elem) {
        for (const ref of visibleTippies) {
            if (!ref.contains(elem) && !elem.contains(ref)) return true;
        }
        return false;
    }

    // Whether the element's tooltip would have content to show. Content nested in a
    // collapsed tactic region is covered by the region's proof-state tooltip, whether or
    // not a tippy instance is currently attached to it.
    function showsContent(el) {
        if (!el._tippy) return false;
        if (el.classList.contains("tactic")) {
            const toggle = el.querySelector(":scope > input.tactic-toggle");
            return !!toggle && !toggle.checked;
        }
        return (
            (!!el.querySelector(".hover-info") || "versoHover" in el.dataset) &&
            !blockedByTactic(el)
        );
    }

    // The nearest enclosing element whose tooltip has content
    function innermostShowable(el) {
        while (el && el.nodeType === Node.ELEMENT_NODE) {
            if (showsContent(el)) return el;
            el = el.parentElement;
        }
        return null;
    }

    const tokenSelector =
        ".hl.lean .const.token, .hl.lean .keyword.token, .hl.lean .literal.token, .hl.lean .option.token, .hl.lean .var.token, .hl.lean .typed.token, .hl.lean .has-info, .hl.lean .tactic, .hl.lean .level-var, .hl.lean .level-const, .hl.lean .level-op, .hl.lean .sort";

    // Tippy attaches its triggers only after the documentation arrives. Remember the
    // latest trigger while waiting, respecting Escape even within a multi-part token.
    const pending = new AbortController();
    const options = { capture: true, signal: pending.signal };
    let trigger = null;
    document.addEventListener("mouseover", (event) => {
        const token = event.target.closest(tokenSelector);
        if (!token) trigger = null;
        else if (!token.contains(event.relatedTarget)) trigger = "hover";
    }, options);
    document.addEventListener("focusin", (event) => {
        trigger = event.target.matches(tokenSelector) ? "focus" : null;
    }, options);
    // Escape also cancels the show delay, including on enclosing tokens. Leave
    // the key available to the rest of the page and the focused control.
    const dismissible = new Set();
    function dismissHovers(event) {
        if (event.key !== "Escape" || event.isComposing) return;
        trigger = null;
        for (const tip of dismissible) {
            tip.clearDelayTimeouts();
            tip.hide();
        }
        dismissible.clear();
    }
    document.addEventListener("keydown", dismissHovers, true);

    // A reader can reach code while other page assets are still loading.
    await new Promise(resolve => window.addEventListener("load", resolve, { once: true }));

    // Binding highlights via event delegation with cached lookups
    const bindingCache = new Map(); // context+binding -> [token elements]
    let highlightedTokens = [];
    function getBindingTokens(context, binding) {
        const key = context + "\0" + binding;
        let tokens = bindingCache.get(key);
        if (!tokens) {
            tokens = [];
            for (const example of document.querySelectorAll(".hl.lean")) {
                if (example.dataset.leanContext == context) {
                    for (const tok of example.querySelectorAll(
                        '.token[data-binding="' + CSS.escape(binding) + '"]',
                    )) {
                        tokens.push(tok);
                    }
                }
            }
            bindingCache.set(key, tokens);
        }
        return tokens;
    }
    for (const container of document.querySelectorAll(".hl.lean")) {
        container.addEventListener("mouseover", (event) => {
            const c = event.target.closest(".token");
            if (!c || !c.dataset.binding || c.dataset.binding === "" || !container.contains(c))
                return;
            if (blockedByTactic(c)) return;
            const tokens = getBindingTokens(container.dataset.leanContext, c.dataset.binding);
            for (const tok of tokens) {
                tok.classList.add("binding-hl");
            }
            highlightedTokens = tokens;
        });
        container.addEventListener("mouseout", (event) => {
            const c = event.target.closest(".token");
            if (!c || !container.contains(c)) return;
            for (const tok of highlightedTokens) {
                tok.classList.remove("binding-hl");
            }
            highlightedTokens = [];
        });
    }
    // Add hovers
    // Pages may provide their own source of hover content as `window.versoLoadDocData`. Leaving
    // the page while the hover data loads aborts the fetch.
    const loadedDocData = await (
        window.versoLoadDocData
            ? window.versoLoadDocData()
            : fetch("-verso-docs.json").then((resp) => resp.json())
    ).catch((error) => {
        console.error("Failed to load hover data:", error);
        return null;
    });
    pending.abort();
    if (!loadedDocData) {
        document.removeEventListener("keydown", dismissHovers, true);
        return;
    }
    const versoDocData = loadedDocData;

    function hideParentTooltips(element) {
        let parent = element.parentElement;
        while (parent) {
            const tippyInstance = parent._tippy;
            if (tippyInstance) {
                tippyInstance.hide();
            }
            parent = parent.parentElement;
        }
    }

    function hideDescendantTooltips(element) {
        for (const ref of visibleTippies) {
            if (ref !== element && element.contains(ref)) {
                ref._tippy.hide();
            }
        }
    }

    // Renders the documentation for a hover ID from the doc table
    function docHoverContent(hoverId) {
        const info = document.createElement("span");
        info.className = "hover-info";
        info.style.display = "block";
        const data = versoDocData[hoverId];
        if (data) {
            /* Verso generated the HTML from the Markdown at site build time. */
            const parsed = new DOMParser().parseFromString(data, "text/html");
            info.append(...parsed.body.childNodes);
            if (typeof versoRenderMath === "function") versoRenderMath(info);
        } else {
            info.textContent = "Failed to load doc ID: " + hoverId;
        }
        return info;
    }

    let resumed = null;
    const defaultTippyProps = {
        /* DEBUG -- remove the space: * /
      onHide(any) { return false; },
      trigger: "click",
      // */
        /* theme: "lean", */
        maxWidth: "none",
        appendTo: () => document.body,
        interactive: true,
        delay: [100, null],
        /* ignoreAttributes: true, */
        followCursor: "initial",
        onTrigger(inst) {
            dismissible.add(inst);
        },
        onUntrigger(inst) {
            if (!inst.state.isVisible) dismissible.delete(inst);
        },
        onShow(inst) {
            dismissible.delete(inst);
            const ref = inst.reference;
            if (ref.className == "tactic") {
                const toggle = ref.querySelector(":scope > input.tactic-toggle");
                if (toggle && toggle.checked) {
                    return false;
                }
            } else if (ref.querySelector(".hover-info") || "versoHover" in ref.dataset) {
                if (blockedByTactic(ref)) {
                    return false;
                }
            } else {
                // Nothing to show here!
                return false;
            }
            // Show only the most specific hover under the pointer
            if (
                hoverTarget &&
                ref.contains(hoverTarget) &&
                innermostShowable(hoverTarget) !== ref
            ) {
                return false;
            }
            hideParentTooltips(ref);
            hideDescendantTooltips(ref);
            if (blockedByTippy(ref)) {
                return false;
            }
            dismissible.add(inst);
        },
        onHide(inst) {
            dismissible.delete(inst);
        },
        onDestroy(inst) {
            dismissible.delete(inst);
            if (resumed === inst) resumed = null;
        },
        onShown(inst) {
            visibleTippies.add(inst.reference);
        },
        onHidden(inst) {
            visibleTippies.delete(inst.reference);
            if (resumed === inst) {
                resumed = null;
                inst.setProps({ followCursor: defaultTippyProps.followCursor });
            }
        },
        content(tgt) {
            const content = document.createElement("span");
            if (tgt.className == "tactic") {
                const state = tgt.querySelector(":scope > .tactic-state").cloneNode(true);
                state.style.display = "block";
                content.appendChild(state);
                content.style.display = "block";
                content.className = "hl lean popup";
            } else {
                content.className = "hl lean";
                content.style.display = "block";
                content.style.maxHeight = "300px";
                content.style.overflowY = "auto";
                content.style.overflowX = "hidden";
                // Messages come from the inline hover-info; documentation comes from the doc
                // table. An element with both (a message span sharing a documented token's
                // extent) shows both in one tooltip.
                const hoverId = tgt.dataset.versoHover;
                const hoverInfo = tgt.querySelector(".hover-info");
                if (hoverInfo) {
                    content.appendChild(hoverInfo.cloneNode(true));
                }
                if (hoverId) {
                    // TODO stop doing an implicit conversion from string to number here
                    content.appendChild(docHoverContent(hoverId));
                }
                if (hoverInfo && hoverId) {
                    content.classList.add("mixed");
                }
                const extraLinks =
                    tgt.dataset["versoLinks"] || tgt.parentElement.dataset["versoLinks"];
                if (extraLinks) {
                    try {
                        const extras = JSON.parse(extraLinks);
                        const links = document.createElement("ul");
                        links.className = "extra-doc-links";
                        extras.forEach((l) => {
                            const li = document.createElement("li");
                            const a = document.createElement("a");
                            a.href = l["href"];
                            a.title = l.long;
                            a.textContent = l.short;
                            li.appendChild(a);
                            links.appendChild(li);
                        });
                        content.appendChild(links);
                    } catch (error) {
                        console.error(error);
                    }
                }
            }
            return content;
        },
    };

    document
        .querySelectorAll(
            ".hl.lean .const.token, .hl.lean .keyword.token, .hl.lean .literal.token, .hl.lean .option.token, .hl.lean .var.token, .hl.lean .typed.token, .hl.lean .level-var, .hl.lean .level-const, .hl.lean .level-op, .hl.lean .sort",
        )
        .forEach((element) => {
            element.setAttribute("data-tippy-theme", "lean");
        });
    document.querySelectorAll(".hl.lean .has-info.warning").forEach((element) => {
        element.setAttribute("data-tippy-theme", "warning message");
    });
    document.querySelectorAll(".hl.lean .has-info.information").forEach((element) => {
        element.setAttribute("data-tippy-theme", "info message");
    });
    document.querySelectorAll(".hl.lean .has-info.error").forEach((element) => {
        element.setAttribute("data-tippy-theme", "error message");
    });
    document.querySelectorAll(".hl.lean .tactic").forEach((element) => {
        element.setAttribute("data-tippy-theme", "tactic");
    });
    // Skip tokens inside closed tactics — they interfere with tactic tippys
    const closedTactics = new Set();
    document.querySelectorAll(".hl.lean .tactic").forEach((tactic) => {
        const toggle = tactic.querySelector(":scope > input.tactic-toggle");
        if (toggle && !toggle.checked) closedTactics.add(tactic);
    });
    function isInsideClosedTactic(el) {
        const tactic = el.closest(".tactic");
        return tactic && tactic !== el && closedTactics.has(tactic);
    }

    tippy(
        Array.from(document.querySelectorAll(tokenSelector)).filter(
            (el) => !isInsideClosedTactic(el),
        ),
        defaultTippyProps,
    );

    let active;
    if (trigger === "hover" && hoverTarget?.matches(":hover")) {
        active = innermostShowable(hoverTarget);
    } else if (trigger === "focus" && document.activeElement?.matches(tokenSelector)) {
        active = document.activeElement;
    }
    if (active && showsContent(active)) {
        // Without a trigger event Tippy has no cursor coordinates. Anchor this
        // show to the token, then resume normal cursor positioning on hide.
        resumed = active._tippy;
        resumed.setProps({ followCursor: false });
        resumed.show();
    }

    // Create/destroy token tippys when tactic checkbox toggles
    const tacticTippySelector =
        ".const.token, .keyword.token, .literal.token, .option.token, .var.token, .typed.token, .has-info, .level-var, .level-const, .level-op, .sort";
    document.querySelectorAll(".hl.lean .tactic").forEach((tactic) => {
        const toggle = tactic.querySelector(":scope > input.tactic-toggle");
        if (toggle)
            toggle.addEventListener("change", () => {
                if (toggle.checked) {
                    closedTactics.delete(tactic);
                    tactic.querySelectorAll(tacticTippySelector).forEach((el) => {
                        if (!el._tippy) {
                            tippy(el, defaultTippyProps);
                        }
                    });
                } else {
                    closedTactics.add(tactic);
                    tactic.querySelectorAll(tacticTippySelector).forEach((el) => {
                        if (el._tippy) el._tippy.destroy();
                    });
                }
                // The toggle changes which element's tooltip belongs to the pointer's position,
                // but the pointer stays put, so no hover event announces the change. Show the
                // right tooltip once the click that flipped the toggle has hidden the old one.
                setTimeout(() => {
                    if (hoverTarget && hoverTarget.isConnected) {
                        const showable = innermostShowable(hoverTarget);
                        if (showable && showable._tippy) showable._tippy.show();
                    }
                }, 0);
            });
    });
})();
