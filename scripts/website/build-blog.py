#!/usr/bin/env python3
"""Add data-driven editorial pages; retain the established layout and first article."""
from pathlib import Path
from html import escape
import re,json
ROOT=Path(__file__).resolve().parents[2]
HOST='https://quitty.ct106.com'
POSTS=json.loads(Path(__file__).with_name('blog-posts.json').read_text())
for lang in ('en','zh'):
    folder=ROOT/'blog'/lang
    old=(folder/'close-or-keep/index.html').read_text()
    listing=folder/'index.html'; text=listing.read_text()
    cards=[]
    for post in sorted(POSTS,key=lambda p:p['date'],reverse=True):
        c=post['locales'].get(lang)
        if not c:continue
        slug=post['slug']; date=post['date']; path=f'/blog/{lang}/{slug}/'; title=escape(c['title'],quote=True); desc=escape(c['summary'],quote=True)
        blog_title='文章' if lang=='zh' else 'Stories'; brand='静隐' if lang=='zh' else 'Quitty'
        heading=f'{brand} · {blog_title}'
        cards.append(f'<section class="story-card"><time datetime="{date}">{date}</time><h2><a href="{path}">{title}</a></h2><p>{desc}</p></section>')
        template=old.replace('/close-or-keep/','/'+slug+'/')
        template=re.sub(r'<title>.*?</title>',f'<title>{title} | Quitty</title>',template,count=1)
        for tag,val in [('name="description"',desc),('property="og:title"',f'{brand} – {title}'),('property="og:description"',desc),('name="twitter:title"',f'{brand} – {title}'),('name="twitter:description"',desc)]:
            template=re.sub(f'(<meta {tag} content=")[^"]*(")',lambda m:m[1]+val+m[2],template,count=1)
        template=template.replace('<meta property="og:type" content="article">','<meta property="og:type" content="article">\n<meta property="article:published_time" content="'+date+'T00:00:00+08:00">')
        body=f'<main class="story-content"><article><p class="story-kicker"><a class="story-eyebrow" href="/blog/{lang}/">{heading}</a> · <time datetime="{date}">{date}</time></p><h1>{title}</h1><p class="story-deck">{desc}</p>'
        peer='en' if lang=='zh' else 'zh';peer_tag='en' if peer=='en' else 'zh-Hans';peer_name='English' if peer=='en' else '简体中文'
        if peer in post['locales']: body+=f'<p class="story-language"><a href="/blog/{peer}/{slug}/" hreflang="{peer_tag}" lang="{peer_tag}">{peer_name}</a></p>'
        body+='<div class="story-prose">'
        for i,(h,p) in enumerate(c['sections']):
            body+=f'<section><h2>{escape(h)}</h2><p>{escape(p)}</p></section>'
            if i==1: body+='<figure class="story-figure" style="--steps:3"><ul>'+''.join(f'<li><small>{j+1:02}</small>{escape(step)}</li>' for j,step in enumerate(c['steps']))+'</ul><figcaption>'+escape(c['caption'])+'</figcaption></figure>'
        body+=f'</div><div class="story-more"><a href="/{lang}/quit-on-last-window/">{escape(c["more"])}</a><a href="/blog/{lang}/">{blog_title}</a></div></article></main>'
        template=re.sub(r'<main class="story-content">.*?</main>',lambda _:body,template,count=1,flags=re.S)
        f=folder/slug/'index.html';f.parent.mkdir(parents=True,exist_ok=True);f.write_text(template)
    cards='<!-- BLOG-POSTS-START -->\n'+'\n'.join(cards)+'\n<!-- BLOG-POSTS-END -->\n'
    if '<!-- BLOG-POSTS-START -->' in text:text=re.sub(r'<!-- BLOG-POSTS-START -->.*?<!-- BLOG-POSTS-END -->\s*',lambda _:cards,text,count=1,flags=re.S)
    else:text=text.replace('<section class="story-card">',cards+'<section class="story-card">',1)
    listing.write_text(text)
sitemap=ROOT/'sitemap.xml';xml=sitemap.read_text()
for post in POSTS:
    date=post['date']
    for lang in post['locales']:
        url=f'{HOST}/blog/{lang}/{post["slug"]}/'
        if f'<loc>{url}</loc>' not in xml:xml=xml.replace('</urlset>',f'  <url><loc>{url}</loc><lastmod>{date}</lastmod></url>\n</urlset>')
        loc=f'{HOST}/blog/{lang}/';xml=re.sub(r'(<loc>'+re.escape(loc)+r'</loc><lastmod>)([^<]+)(</lastmod>)',lambda m:m[1]+max(m[2],date)+m[3],xml)
sitemap.write_text(xml)
