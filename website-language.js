/* Only an intentional language control selection is saved. Old auto-written keys are ignored. */
(() => {
    const routes = {"zh": "/", "en": "/en/", "ja": "/ja/", "ko": "/ko/", "de": "/de/", "fr": "/fr/", "es": "/es/", "zh-hant": "/zh-hant/", "pt-br": "/pt-br/"};
    const key = "quitty-language-manual-v2";
    const normalize = value => {
        const tag = String(value || "").trim().toLowerCase().replace(/_/g, "-");
        if (/^zh-(hant|tw|hk|mo)(-|$)/.test(tag)) return "zh-hant";
        if (tag === "pt" || tag.startsWith("pt-")) return "pt-br";
        const primary = tag.split("-")[0];
        return Object.hasOwn(routes, primary) ? primary : null;
    };
    document.addEventListener("click", event => {
        if (!event.isTrusted || event.defaultPrevented || event.metaKey || event.ctrlKey ||
            event.altKey || event.shiftKey || event.button !== 0) return;
        const link = event.target.closest?.('details.language-menu a[hreflang], nav.guide-languages a[hreflang], .story-language a[hreflang]');
        if (!link) return;
        const chosen = normalize(link.getAttribute("hreflang") || link.getAttribute("lang"));
        if (chosen) try { localStorage.setItem(key, chosen); } catch {}
    });
    const dismissLanguageMenu = event => {
        document.querySelectorAll('details.language-menu[open]').forEach(menu => {
            if (!menu.contains(event.target)) menu.open = false;
        });
    };
    document.addEventListener("pointerdown", dismissLanguageMenu, true);
    document.addEventListener("click", dismissLanguageMenu, true);
    document.addEventListener("keydown", event => {
        if (event.key !== "Escape") return;
        document.querySelectorAll('details.language-menu[open]').forEach(menu => {
            menu.open = false;
            menu.querySelector("summary")?.focus();
        });
    });
    const copy = document.querySelector("[data-copy-command]");
    const command = document.getElementById("brew-command");
    const status = document.querySelector(".copy-status");
    if (copy && command && status) {
        copy.hidden = false;
        const original = copy.textContent;
        let reset;
        copy.addEventListener("click", async () => {
            const value = command.textContent.trim();
            let ok = false;
            try {
                if (navigator.clipboard && window.isSecureContext) {
                    await navigator.clipboard.writeText(value);
                    ok = true;
                }
            } catch {}
            if (!ok) {
                const selection = window.getSelection();
                const previous = selection?.rangeCount ? selection.getRangeAt(0).cloneRange() : null;
                try {
                    const range = document.createRange();
                    range.selectNodeContents(command);
                    selection.removeAllRanges();
                    selection.addRange(range);
                    ok = document.execCommand("copy");
                } catch {}
                if (ok && selection) {
                    selection.removeAllRanges();
                    if (previous) selection.addRange(previous);
                }
            }
            clearTimeout(reset);
            copy.textContent = ok ? copy.dataset.copySuccess : original;
            status.classList.toggle("is-success", ok);
            status.textContent = ok ? copy.dataset.copySuccess : copy.dataset.copyFailure;
            reset = setTimeout(() => { copy.textContent = original; status.textContent = ""; status.classList.remove("is-success"); }, 3500);
        });
    }

    // Explicit localized URLs are fixed documents. Root static content, canonical
    // links and hreflang remain independent of browser language.
    if (location.pathname !== "/" && location.pathname !== "/index.html") return;
    const url = new URL(location.href);
    const explicit = normalize(url.searchParams.get("lang"));
    let manual = null;
    try { manual = normalize(localStorage.getItem(key)); } catch {}
    const system = [...(navigator.languages || []), navigator.language].map(normalize).find(Boolean);
    const chosen = explicit || manual || system || "zh";
    // A query is a one-time override, not a remembered user choice.
    url.pathname = routes[chosen];
    if (explicit) url.searchParams.delete("lang");
    if (url.pathname !== location.pathname || url.search !== location.search) location.replace(url.href);
})();
