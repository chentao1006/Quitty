#!/usr/bin/env python3
"""Render Quitty's nine localized homepages and stable Simplified Chinese alias.

Edit home.html.in and home-copy.json, then run:
    python3 scripts/website/build-home.py
Commit the generated pages: GitHub Pages publishes this branch directly.
"""
from argparse import ArgumentParser
from html import escape
from pathlib import Path
import json
import re

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SITE = "https://quitty.ct106.com"

# Concise localized share copy, separate from search titles and descriptions.
SHARE_COPY={'en': ('Quitty – Automatically quit Mac apps', 'Free and open-source macOS utility. Quit selected apps when their last window closes, with exceptions and a configurable delay.'), 'zh': ('静隐 - Mac 应用自动退出', '免费开源的菜单栏工具，关闭指定应用的最后一个窗口后自动退出，支持例外规则、自定义延迟和 iCloud 同步。'), 'zh-hant': ('靜隱 - Mac App 自動結束', '免費開放原始碼的選單列工具，關閉指定 App 最後一個視窗後自動結束，支援例外規則、自訂延遲與 iCloud 同步。'), 'ja': ('Quitty – Mac アプリを自動終了', '指定アプリの最後のウインドウを閉じると自動終了。無料・オープンソースで、例外や待機時間を設定できます。'), 'ko': ('Quitty – Mac 앱 자동 종료', '마지막 창을 닫은 선택 앱을 자동 종료하는 무료 오픈 소스 도구입니다. 예외 및 종료 지연을 설정할 수 있습니다.'), 'de': ('Quitty – Mac-Apps automatisch beenden', 'Kostenloses Open-Source-Tool: Beendet ausgewählte Mac-Apps nach dem letzten Fenster, mit Ausnahmen und Verzögerung.'), 'fr': ('Quitty – Quitter automatiquement les apps Mac', 'Utilitaire gratuit et open source : quittez certaines apps Mac après leur dernière fenêtre, avec exceptions et délai.'), 'es': ('Quitty – Cierra apps de Mac automáticamente', 'Utilidad gratuita y de código abierto: cierra las apps seleccionadas tras su última ventana, con excepciones y demora.'), 'pt-br': ('Quitty – Encerre apps do Mac automaticamente', 'Utilitário gratuito e de código aberto: encerra apps selecionados após a última janela, com exceções e atraso.')}
SHARE_ALT={'en': '{brand} app icon', 'zh': '{brand} 应用图标', 'zh-hant': '{brand} App 圖示', 'ja': '{brand} のアプリアイコン', 'ko': '{brand} 앱 아이콘', 'de': '{brand} App-Symbol', 'es': 'Icono de la app {brand}', 'fr': 'Icône de l’application {brand}', 'pt-br': 'Ícone do app {brand}'}
OG_LOCALE={'en': 'en_US', 'zh': 'zh_CN', 'zh-hant': 'zh_TW', 'ja': 'ja_JP', 'ko': 'ko_KR', 'de': 'de_DE', 'fr': 'fr_FR', 'es': 'es_ES', 'pt-br': 'pt_BR'}
SHARE_BRAND=('Quitty', '静隐', '靜隱')

def share_icon_alt(loc):
    brand=SHARE_BRAND[1 if loc=="zh" else 2 if loc=="zh-hant" else 0]
    return SHARE_ALT[loc].format(brand=brand)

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

# The root is the canonical Simplified Chinese homepage. Never redirect it
# based on navigator language or stored preferences: Google must render the
# same Chinese content as users at this URL. Explicit old ?lang links remain
# supported, and visitors choose another language using normal links.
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
            if (!query) return;
            url.pathname = query === "zh" ? "/" : "/" + query + "/";
            url.searchParams.delete("lang");
            location.replace(url.href);
        })();
    </script>"""

def render(route, root_fallback=False):
    source = (HERE / "home.html.in").read_text()
    lang, name, menu = LANGUAGES[route]
    copy = json.loads((HERE / "home-copy.json").read_text())["zh" if route == "zh" else lang]
    canonical = CANONICAL[route]
    share_title, share_description = SHARE_COPY[route]
    share_alt = share_icon_alt(route)
    metadata = [
        f"<title>{escape(copy['page_title'])}</title>",
        f'<meta name="description" content="{escape(copy["page_description"])}">',
        f'<link rel="canonical" href="{canonical}">',
        *(f'<link rel="alternate" hreflang="{tag}" href="{CANONICAL[path]}">'
          for path, (tag, _, _) in LANGUAGES.items()),
        f'<link rel="alternate" hreflang="x-default" href="{CANONICAL["zh"]}">',
        f'<meta property="og:url" content="{canonical}">',
        f'<meta property="og:title" content="{escape(share_title)}">',
        f'<meta property="og:description" content="{escape(share_description)}">',
        '<meta property="og:type" content="website">',
        '<meta property="og:site_name" content="Quitty">',
        f'<meta property="og:image" content="{SITE}/share-app-icon.png">',
        f'<meta property="og:image:secure_url" content="{SITE}/share-app-icon.png">',
        '<meta property="og:image:type" content="image/png">',
        '<meta property="og:image:width" content="512">',
        '<meta property="og:image:height" content="512">',
        f'<meta property="og:image:alt" content="{escape(share_alt)}">',
        f'<meta property="og:locale" content="{OG_LOCALE[route]}">',
        '<meta name="twitter:card" content="summary">',
        f'<meta name="twitter:title" content="{escape(share_title)}">',
        f'<meta name="twitter:description" content="{escape(share_description)}">',
        f'<meta name="twitter:image" content="{SITE}/share-app-icon.png">',
        f'<meta name="twitter:image:alt" content="{escape(share_alt)}">',
        f'<link rel="image_src" href="{SITE}/share-app-icon.png">',
        '<meta name="robots" content="index, follow, max-image-preview:large">',
        '<script type="application/ld+json">' + json.dumps({
            "@context": "https://schema.org", "@type": "SoftwareApplication",
            "name": "Quitty", "alternateName": "静隐", "description": copy["page_description"],
            "url": canonical, "inLanguage": lang, "operatingSystem": "macOS",
            "applicationCategory": "UtilitiesApplication", "isAccessibleForFree": True,
            "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
            "downloadUrl": "https://github.com/chentao1006/Quitty/releases/latest/download/Quitty.dmg",
            "image": SITE + "/share-app-icon.png", "license": "https://github.com/chentao1006/Quitty/blob/main/LICENSE"
        }, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c") + '</script>',
    ]
    entries = []
    for path, (tag, label, _) in LANGUAGES.items():
        current = ' aria-current="page"' if path == route else ""
        target = "/" if path == "zh" else f"/{path}/"
        entries.append(f'<a href="{target}" lang="{tag}" hreflang="{tag}" data-choice="{path}"{current}>{label}</a>')
    switch = (f'<details class="language-menu"><summary class="btn-lang" aria-label="{menu}: {name}"><svg class="language-globe" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" aria-hidden="true" focusable="false"><circle cx="12" cy="12" r="9"/><ellipse cx="12" cy="12" rx="4" ry="9"/><path d="M3 12h18"/></svg>{name}</summary>'
              f'<nav aria-label="{menu}">{"".join(entries)}</nav></details>')
    source = source.replace('<html lang="zh-CN">', f'<html lang="{lang}">', 1)
    source = source.replace('<!-- HOME_METADATA -->', "\n    ".join(metadata))
    source = source.replace('<!-- HOME_LANGUAGE_LINK -->', switch)
    story_label={'en':'Stories','zh':'文章','zh-hans':'文章','zh-hant':'文章','de':'Artikel','es':'Artículos','fr':'Articles','it':'Articoli','ja':'読みもの','ko':'스토리','pt-br':'Artigos'}[route]
    story_lang='zh' if route in ('zh','zh-hant') else 'en'
    story_tag='zh-Hans' if route in ('zh','zh-hant') else 'en'
    story_link=f'<a class="nav-guides" href="/blog/{story_lang}/" hreflang="{story_tag}">{story_label}</a>'
    source = source.replace(switch,story_link+switch,1)
    source = source.replace('<!-- HOME_STORY_LINK -->', story_link)
    source = source.replace('<!-- HOME_ROOT -->', '/' if route == 'zh' else f'/{route}/')
    source = source.replace('<!-- HOME_GUIDES -->', f'/{route}/guides/')
    source = source.replace('<!-- HOME_QUIT_GUIDE -->', f'/{route}/quit-on-last-window/')
    source = source.replace('<!-- HOME_KEEP_GUIDE -->', f'/{route}/keep-apps-running/')
    if root_fallback:
        source = source.replace('<!-- HOME_LEGACY_ROUTING -->', ROOT_ROUTING.replace("@ROUTES@", json.dumps(list(LANGUAGES))))
    else:
        source = source.replace('    <!-- HOME_LEGACY_ROUTING -->\n', '')
    source = source.replace('href="/zh/guides/" data-i18n="nav_guides"', f'href="/{route}/guides/" data-i18n="nav_guides"')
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
