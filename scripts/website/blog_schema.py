"""Add source-backed blog JSON-LD without changing the visible page."""
from html import unescape
from html.parser import HTMLParser
import json
import re

class _BlogHead(HTMLParser):
    def __init__(self, page):
        super().__init__()
        self.lang = ''
        self.meta = {}
        self.canonical = ''
        self.feed(page)
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == 'html':
            self.lang = a.get('lang', '')
        elif tag == 'meta':
            self.meta[a.get('name', a.get('property', ''))] = a.get('content', '')
        elif tag == 'link' and a.get('rel') == 'canonical':
            self.canonical = a.get('href', '')

def add_blog_schema(page, brand, home, blog, home_label, blog_label):
    page = re.sub(r'\s*<script type="application/ld\+json" id="blog-schema">.*?</script>', '', page, flags=re.S)
    page = re.sub(r'\s*<meta property="article:published_time"[^>]*>', '', page)
    head = _BlogHead(page)
    url = head.canonical
    match = re.search(r'<h1(?:\s[^>]*)?>(.*?)</h1>', page, re.S)
    assert match and url and head.lang and head.meta.get('description') and head.meta.get('og:image')
    headline = unescape(re.sub(r'<[^>]+>', '', match[1])).strip()
    listing = url == blog
    breadcrumbs = [(home_label, home), (blog_label, blog)]
    publisher = {'@type': 'Organization', 'name': brand, 'url': home}
    base = {'@id': url + '#content', 'url': url, 'inLanguage': head.lang,
            'description': head.meta['description'], 'publisher': publisher}
    if listing:
        data = {'@type': 'Blog', 'name': f'{brand} · {headline}', **base}
    else:
        date = re.search(r'<time\b[^>]*\bdatetime="(\d{4}-\d{2}-\d{2})"', page)
        assert date, url
        breadcrumbs.append((headline, url))
        data = {'@type': 'BlogPosting', 'headline': headline, 'datePublished': date[1],
                'mainEntityOfPage': {'@type': 'WebPage', '@id': url},
                'isPartOf': {'@type': 'Blog', '@id': blog + '#content'},
                'image': [head.meta['og:image']], **base}
        page = page.replace('</head>', f'<meta property="article:published_time" content="{date[1]}">\n</head>', 1)
    crumb = {'@type': 'BreadcrumbList', '@id': url + '#breadcrumbs', 'itemListElement': [
        {'@type': 'ListItem', 'position': i, 'name': name, 'item': loc}
        for i, (name, loc) in enumerate(breadcrumbs, 1)]}
    payload = json.dumps({'@context': 'https://schema.org', '@graph': [data, crumb]}, ensure_ascii=False, separators=(',', ':')).replace('<', '\\u003c')
    return page.replace('</head>', f'<script type="application/ld+json" id="blog-schema">{payload}</script>\n</head>', 1)
