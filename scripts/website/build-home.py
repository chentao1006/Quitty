#!/usr/bin/env python3
"""Render Quitty's nine localized homepages and stable Simplified Chinese alias.

Edit home.html.in and home-copy.json, then run:
    python3 scripts/website/build-home.py
Commit the generated pages: GitHub Pages publishes this branch directly.
"""
from argparse import ArgumentParser
from html import escape
from pathlib import Path
from urllib.parse import quote
import json
import re

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SITE = "https://quitty.ct106.com"
# Locale tag, native menu label, localized accessible menu name.
LANGUAGES = {
    "en": ("en", "English", "Language"),
    "zh": ("zh-Hans", "简体中文", "语言"),
    "zh-hant": ("zh-Hant", "繁體中文", "語言"),
    "ja": ("ja", "日本語", "言語"),
    "ko": ("ko", "한국어", "언어"),
    "de": ("de", "Deutsch", "Sprache"),
    "fr": ("fr", "Français", "Langue"),
    "es": ("es", "Español", "Idioma"),
    "pt-br": ("pt-BR", "Português (Brasil)", "Idioma"),
}
CANONICAL = {route: SITE + ("/" if route == "zh" else f"/{route}/") for route in LANGUAGES}

# The root uses one localized static fallback for crawlers and no-JS browsers.
# Use query -> previous explicit click -> first supported system locale -> zh.
ROOT_ROUTING = """<script>
        (() => {
            const url = new URL(location.href);
            const supported = new Set(@ROUTES@);
            const normalize = (locale) => {
                const tag = (locale ?? "").trim().toLowerCase().replace(/_/g, "-");
                if (/^zh-(hant|tw|hk|mo)(-|$)/.test(tag)) return "zh-hant";
                const primary = tag.split("-")[0];
                if (primary === "pt") return "pt-br";
                return supported.has(primary) ? primary : null;
            };
            const query = normalize(url.searchParams.get("lang"));
            let manual;
            try { manual = normalize(localStorage.getItem("lang")); } catch {}
            const system = (navigator.languages?.length ? navigator.languages : [navigator.language])
                .map(normalize).find(Boolean);
            const choice = query ?? manual ?? system ?? "zh";
            if (choice === "zh" && query !== "zh") return;
            url.pathname = "/" + choice + "/";
            if (query) url.searchParams.delete("lang");
            location.replace(url.href);
        })();
    </script>"""

def render(route, root_fallback=False):
    source = (HERE / "home.html.in").read_text()
    lang, name, menu = LANGUAGES[route]
    copy = json.loads((HERE / "home-copy.json").read_text())["zh" if route == "zh" else lang]
    canonical = CANONICAL[route]
    metadata = [
        f"<title>{escape(copy['page_title'])}</title>",
        f'<meta name="description" content="{escape(copy["page_description"])}">',
        f'<link rel="canonical" href="{canonical}">',
        *(f'<link rel="alternate" hreflang="{tag}" href="{CANONICAL[path]}">'
          for path, (tag, _, _) in LANGUAGES.items()),
        f'<link rel="alternate" hreflang="x-default" href="{CANONICAL["zh"]}">',
        f'<meta property="og:url" content="{canonical}">',
        f'<meta property="og:title" content="{escape(copy["page_title"])}">',
        f'<meta property="og:description" content="{escape(copy["page_description"])}">',
    ]
    entries = []
    for path, (tag, label, _) in LANGUAGES.items():
        current = ' aria-current="page"' if path == route else ""
        entries.append(f'<a href="/{path}/" lang="{tag}" hreflang="{tag}" data-choice="{path}"{current}>{label}</a>')
    short = {"zh": "简体", "zh-hant": "繁體", "ja": "日本語", "ko": "한국어"}.get(route, lang.upper())
    switch = (f'<details class="language-menu"><summary class="btn-lang" aria-label="{menu}: {name}">{short}</summary>'
              f'<nav aria-label="{menu}">{"".join(entries)}</nav></details>')
    source = source.replace('<html lang="zh-CN">', f'<html lang="{lang}">', 1)
    source = source.replace('<!-- HOME_METADATA -->', "\n    ".join(metadata))
    source = source.replace('<!-- HOME_LANGUAGE_LINK -->', switch)
    story_label={'en':'Stories','zh':'文章','zh-hans':'文章','zh-hant':'文章','de':'Artikel','es':'Artículos','fr':'Articles','it':'Articoli','ja':'読みもの','ko':'스토리','pt-br':'Artigos'}[route]
    story_lang='zh' if route=='zh' else 'en'
    story_tag='zh-Hans' if route=='zh' else 'en'
    story_link=f'<a class="nav-guides" href="/blog/{story_lang}/" hreflang="{story_tag}">{story_label}</a>'
    source = source.replace(switch,story_link+switch,1)
    if root_fallback:
        source = source.replace('<!-- HOME_LEGACY_ROUTING -->', ROOT_ROUTING.replace("@ROUTES@", json.dumps(list(LANGUAGES))))
    else:
        source = source.replace('    <!-- HOME_LEGACY_ROUTING -->\n', '')
    source = source.replace('href="/zh/guides/" data-i18n="nav_guides"', f'href="/{route}/guides/" data-i18n="nav_guides"')
    source = source.replace('alt="Quitty Logo"', f'alt="{escape(copy["nav_logo_text"])}"')
    source = source.replace('alt="Quitty App Icon"', f'alt="{escape(copy["nav_logo_text"])}"')
    source = source.replace('badge/静隐-最新版本-blue', f'badge/{quote(copy["nav_logo_text"])}-{quote(copy["release_label"])}-blue')
    source = source.replace('alt="下载 静隐"', f'alt="{escape(copy["nav_download"])} · {escape(copy["release_label"])}"')
    note = (f'<p><strong>{escape(copy["note_label"])}</strong> {escape(copy["note_text"])} '
            f'<a href="https://github.com/chentao1006/quitty/issues">{escape(copy["note_link"])}</a></p>')
    source = source.replace('<!-- HOME_NOTE -->', note)
    # Some checked-in translations use deliberate <br> and &copy; HTML.
    def translate(match):
        before, tag, after, key, closing = match.groups()
        return before + f"<{tag}{after}>" + copy[key] + closing
    source = re.sub(r'''(\s*)<([a-z][\w-]*)([^<>]*?)\sdata-i18n="(\w+)">.*?(</\2>)''',
                    translate, source, flags=re.S)
    assert "data-i18n=" not in source
    return source.replace("</head>", "</head>\n<!-- Generated by scripts/website/build-home.py. -->", 1)

def main():
    parser = ArgumentParser()
    parser.add_argument("--check", action="store_true")
    check = parser.parse_args().check
    output = {f"{route}/index.html": render(route) for route in LANGUAGES}
    output["index.html"] = render("zh", root_fallback=True)
    for path, html in output.items():
        target = ROOT / path
        if check:
            if not target.exists() or target.read_text() != html:
                raise SystemExit(f"{path} is out of date")
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(html)
if __name__ == "__main__":
    main()
