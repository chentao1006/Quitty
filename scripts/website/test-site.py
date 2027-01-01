# -*- coding: utf-8 -*-
"""Regression tests for the public static Quitty website."""
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlparse, unquote, urljoin
import json, xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[2]
SITE='https://quitty.ct106.com'
ROUTES=['en','zh','zh-hant','ja','ko','de','fr','es','pt-br']
class Doc(HTMLParser):
    def __init__(self):
        super().__init__();self.h1s=0;self.titles=0;self.desc=[];self.canonical=[];self.links=[];self.ids=set();self.alt={};self.og={};self.json=[];self.ld=False
    def handle_starttag(self,t,attrs):
        a=dict(attrs)
        if t=='h1':self.h1s+=1
        if t=='title':self.titles+=1
        if a.get('id'):self.ids.add(a['id'])
        if t=='meta':
            if a.get('name')=='description':self.desc.append(a.get('content'))
            if a.get('property','').startswith('og:'):self.og[a['property']]=a.get('content')
        if t=='link':
            if a.get('rel')=='canonical':self.canonical.append(a.get('href'))
            if a.get('rel')=='alternate' and a.get('hreflang'):self.alt[a['hreflang']]=a.get('href')
        if t in ['a','link','img'] and (a.get('href') or a.get('src')):self.links.append(a.get('href') or a.get('src'))
        if t=='script' and a.get('type')=='application/ld+json':self.ld=True
    def handle_data(self,v):
        if self.ld:self.json.append(json.loads(v))
    def handle_endtag(self,t):
        if t=='script':self.ld=False
def local(url):
    u=urlparse(url)
    if u.hostname!=urlparse(SITE).hostname:return None
    path=ROOT/unquote(u.path).lstrip('/')
    if path.is_dir():path/= 'index.html'
    return path
def parse(path):
    d=Doc();d.feed(path.read_text());return d
pages=[ROOT/'index.html']+[ROOT/route/'index.html' for route in ROUTES]+[ROOT/route/k/'index.html' for route in ROUTES for k in ['guides','quit-on-last-window','keep-apps-running']]+list(ROOT.glob('blog/**/index.html'))
assert len(pages)==37+len(list(ROOT.glob('blog/**/index.html')))
docs={p:parse(p) for p in pages}
sitemap=ET.parse(ROOT/'sitemap.xml')
urls=[x.text for x in sitemap.findall('.//{http://www.sitemaps.org/schemas/sitemap/0.9}loc')]
assert len(set(urls))==len(urls)
for p,d in docs.items():
    s=p.read_text()
    assert d.h1s==1 and d.titles==1 and len(d.desc)==1 and d.desc[0] and len(d.canonical)==1,p
    assert d.canonical[0] in urls,p
    assert d.og['og:url']==d.canonical[0] and d.og['og:title'] and d.og['og:description'] and local(d.og['og:image']).is_file(),p
    assert d.og['og:image']==SITE+'/share-app-icon.png' and d.og['og:image:width']==d.og['og:image:height']=='512',p
    assert 'data-i18n="' not in s and '<!-- HOME_' not in s,p
    for l in d.links:
        target=local(urljoin(d.canonical[0],l))
        if target is not None:
            assert target.is_file(),(p,l,target)
    for alt_url in d.alt.values():
        target=local(alt_url);assert target in docs,(p,alt_url)
        assert d.canonical[0] in docs[target].alt.values(),(p,alt_url)
    if p.parent==ROOT or p.parent.parent==ROOT and p.parent.name in ROUTES and p.name=='index.html':
        assert '<svg class="language-globe"' in s and '/website-language.js?v=20261231-manual-v2' in s,p
        assert 'brew install --cask chentao1006/tap/quitty' in s and 'data-copy-command' in s and 'data-copy-success=' in s and 'data-copy-failure=' in s,p
        assert '▾</summary>' not in s and '▼</summary>' not in s,p
        assert len(d.alt)==10 and len(d.json)==1 and d.json[0]['@type']=='SoftwareApplication',p
        assert d.json[0]['url']==d.canonical[0] and d.json[0]['offers']['price']=='0'
        assert '#download' in d.links and 'download' in d.ids and len(d.ids)==len(set(d.ids))
        assert 'https://github.com/chentao1006/Quitty/releases/latest/download/Quitty.dmg' in d.links
for url in urls:
    assert local(url).is_file(),url
# Canonical paths must remain stable for crawlers with any browser locale.
root=ROOT/'index.html'
js=(ROOT/'website-language.js').read_text()
assert 'quitty-language-manual-v2' in js and 'navigator.languages' in js and 'dismissLanguageMenu' in js
assert 'localStorage.getItem("lang")' not in js and 'navigator.clipboard.writeText(value)' in js
assert 'navigator.language' not in root.read_text() and 'localStorage.getItem("lang")' not in root.read_text()
assert '<html lang="zh-Hans">' in root.read_text() and '关闭最后一个窗口' in root.read_text(), 'static root must remain Chinese'
assert docs[root].canonical==[SITE+'/'] and docs[ROOT/'en/index.html'].canonical==[SITE+'/en/']
assert 'href="/zh/"' not in ''.join(p.read_text() for p in pages)
assert SITE+'/zh/' not in urls
print(f'PASS: {len(pages)} pages, {len(urls)} sitemap URLs, all local links, OG, canonicals, reciprocal language alternates, 10 structured-data homepages')

# Every blog listing has a substantial localized summary and every article has both install routes.
import re, html
for lang in ('zh','en'):
    listing=(ROOT/'blog'/lang/'index.html').read_text()
    summaries=re.findall(r'<p class="story-summary">(.*?)</p>',listing,re.S)
    articles=list((ROOT/'blog'/lang).glob('*/index.html'))
    assert len(summaries)==len(articles),(lang,len(summaries),len(articles))
    for summary in summaries:
        assert (len(re.findall(r'[\u4e00-\u9fff]',summary))>=200 if lang=='zh' else len(summary.split())>=150),(lang,summary)
    for article in articles:
        body=article.read_text()
        cta=body.split('<section class="story-download">')[1].split('</section>',1)[0]
        assert 'Quitty.dmg' in cta and 'brew install --cask chentao1006/tap/quitty' in cta and 'data-copy-command' in cta
        assert '</section></article></main>' in body
print("PASS: localized blog summaries and download CTA")
