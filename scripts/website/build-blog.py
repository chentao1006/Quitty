#!/usr/bin/env python3
"""Add data-driven editorial pages; retain the established layout and first article."""
from pathlib import Path
from html import escape
from blog_schema import add_blog_schema
import re,json
ROOT=Path(__file__).resolve().parents[2]
HOST='https://quitty.ct106.com'
POSTS=json.loads(Path(__file__).with_name('blog-posts.json').read_text())
LEGACY=json.loads(Path(__file__).with_name('blog-legacy-summaries.json').read_text())
def download_cta(lang):
    home=(ROOT/lang/'index.html').read_text()
    command=re.search(r'<div class="brew-command">.*?<p class="copy-status"[^>]*>.*?</p>',home,re.S)[0]
    strings={'zh':('下载静隐','在 Mac 上免费使用静隐，可直接下载安装包，或复制下方 Homebrew 命令安装。','下载 DMG'),
             'en':('Get Quitty','Use Quitty for free on your Mac. Download the disk image or copy the Homebrew installation command below.','Download DMG')}
    title,desc,label=strings[lang]
    return f'<section class="story-download"><h2>{title}</h2><p>{desc}</p><a class="story-download-button" href="https://github.com/chentao1006/Quitty/releases/latest/download/Quitty.dmg">{label}</a><h3>Homebrew</h3>{command}</section>'

for lang in ('en','zh'):
    folder=ROOT/'blog'/lang
    old=(folder/'close-or-keep/index.html').read_text()
    listing=folder/'index.html'; text=listing.read_text()
    cards=[]
    for post in sorted(POSTS,key=lambda p:p['date'],reverse=True):
        c=post['locales'].get(lang)
        if not c:continue
        slug=post['slug']; date=post['date']; path=f'/blog/{lang}/{slug}/'; title=escape(c['title'],quote=True); desc=escape(c['summary'],quote=True)
        blog_title='博客' if lang=='zh' else 'Blog'; brand='静隐' if lang=='zh' else 'Quitty'
        heading=f'{brand} · {blog_title}'
        long=escape(c['list_summary'])
        cards.append(f'<section class="story-card"><time datetime="{date}">{date}</time><h2><a href="{path}">{title}</a></h2><p class="story-summary">{long}</p></section>')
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
        body+=f'</div><div class="story-more"><a href="/{lang}/quit-on-last-window/">{escape(c["more"])}</a><a href="/blog/{lang}/">{blog_title}</a></div>{download_cta(lang)}</article></main>'
        template=re.sub(r'<main class="story-content(?: story-detail)?">.*?</main>',lambda _:body,template,count=1,flags=re.S)
        f=folder/slug/'index.html';f.parent.mkdir(parents=True,exist_ok=True);f.write_text(template)
    cards='<!-- BLOG-POSTS-START -->\n'+'\n'.join(cards)+'\n<!-- BLOG-POSTS-END -->\n'
    if '<!-- BLOG-POSTS-START -->' in text:text=re.sub(r'<!-- BLOG-POSTS-START -->.*?<!-- BLOG-POSTS-END -->\s*',lambda _:cards,text,count=1,flags=re.S)
    else:text=text.replace('<section class="story-card">',cards+'<section class="story-card">',1)
    text=re.sub(r'(<section class="story-card">(?:<time[^>]*>[^<]*</time>)?<h2><a href="/blog/'+lang+r'/close-or-keep/">.*?</a></h2>)<p[^>]*>.*?</p>',lambda m:m[1]+'<p class="story-summary">'+escape(LEGACY[lang])+'</p>',text,count=1,flags=re.S)
    listing.write_text(text)
    old=re.sub(r'<section class="story-download">.*?</section>', '', old,flags=re.S)
    old=old.replace('</article></main>',download_cta(lang)+'</article></main>')
    (folder/'close-or-keep/index.html').write_text(old)
sitemap=ROOT/'sitemap.xml';xml=sitemap.read_text()
for post in POSTS:
    date=post['date']
    for lang in post['locales']:
        url=f'{HOST}/blog/{lang}/{post["slug"]}/'
        if f'<loc>{url}</loc>' not in xml:xml=xml.replace('</urlset>',f'  <url><loc>{url}</loc><lastmod>{date}</lastmod></url>\n</urlset>')
        loc=f'{HOST}/blog/{lang}/';xml=re.sub(r'(<loc>'+re.escape(loc)+r'</loc><lastmod>)([^<]+)(</lastmod>)',lambda m:m[1]+max(m[2],date)+m[3],xml)
sitemap.write_text(xml)

# Normalize the navigation and layout of both legacy and generated pages.
# Use the homepage language selector's exact globe and language label, limited
# to actual blog translations. No invalid translation routes or arrow glyphs.
for lang in ('zh','en'):
    folder=ROOT/'blog'/lang
    home=(ROOT/lang/'index.html').read_text()
    brand='静隐' if lang=='zh' else 'Quitty'
    blog_title='博客' if lang=='zh' else 'Blog'
    route='/' if lang=='zh' else '/en/'
    labels=('特性','原理','使用指南') if lang=='zh' else ('Features','How it works','Guides')
    summary=re.search(r'<details class="language-menu">(<summary.*?</summary>)',home,re.S)[1]
    for file in [folder/'index.html',*sorted(folder.glob('*/index.html'))]:
        listing=file.parent==folder
        slug='' if listing else file.parent.name+'/'
        languages=[]
        for peer,tag,label in [('en','en','English'),('zh','zh-Hans','简体中文')]:
            target=ROOT/'blog'/peer/slug/'index.html'
            if target.is_file():
                selected=' aria-current="page"' if peer==lang else ''
                languages.append(f'<a href="/blog/{peer}/{slug}" lang="{tag}" hreflang="{tag}"{selected}>{label}</a>')
        menu=f'<details class="language-menu">{summary}<div class="story-languages">{"".join(languages)}</div></details>'
        header=f'<header class="story-nav"><div class="story-shell"><a class="story-brand" href="{route}"><img src="/icon_1024.png" alt="" width="36" height="36">{brand}</a><nav class="story-links"><a href="{route}#features">{labels[0]}</a><a href="{route}#how-it-works">{labels[1]}</a><a href="/{lang}/guides/">{labels[2]}</a><a aria-current="page" href="/blog/{lang}/">{blog_title}</a>{menu}</nav></div></header>'
        html=file.read_text()
        html=re.sub(r'<header class="story-nav">.*?</header>',lambda _:header,html,flags=re.S,count=1)
        html=re.sub(r'href="/blog/site.css(?:\?[^"]*)?"','href="/blog/site.css?v=20270101-layout4"',html)
        html=re.sub(r'<main class="story-content(?: story-listing| story-detail)?">','<main class="story-content '+('story-listing' if listing else 'story-detail')+'">',html)
        # Remove the redundant inline language picker; the same links are now in the top navigation.
        html=re.sub(r'<p class="story-language">.*?</p>','',html,flags=re.S)
        html=html.replace('Quitty · 文章','静隐 · 博客').replace('Quitty · Stories','Quitty · Blog').replace('静隐 · 文章','静隐 · 博客').replace('>文章<','>博客<').replace('>Stories<','>Blog<')
        html=html.replace('静隐 – 文章','静隐 – 博客').replace('Quitty – Stories','Quitty – Blog').replace('<title>文章 | Quitty','<title>博客 | 静隐').replace('<title>Stories | Quitty','<title>Blog | Quitty')
        html=html.replace('Quitty · 首页','静隐 · 首页')
        if lang=='zh': html=re.sub(r'<title>(.*?) \| Quitty</title>',r'<title>\1 | 静隐</title>',html)
        if listing:
            html=re.sub(r'<p class="story-kicker">.*?</p>\s*<h1>', '<h1>',html,count=1,flags=re.S)
            html=re.sub(r'<section class="story-card"><h2>(<a href="/blog/'+lang+r'/close-or-keep/")',r'<section class="story-card"><time datetime="2026-12-24">2026-12-24</time><h2>\1',html,count=1)
        else:
            if slug=='close-or-keep/' and 'datetime="2026-12-24"' not in html:
                html=html.replace(' · 博客</a></p>',' · 博客</a> · <time datetime="2026-12-24">2026-12-24</time></p>').replace(' · Blog</a></p>',' · Blog</a> · <time datetime="2026-12-24">2026-12-24</time></p>')
            html=re.sub(r'(<div class="story-more">.*?)<a href="https://github.com/chentao1006/quitty/releases/latest">.*?</a>(</div>)',r'\1\2',html,count=1,flags=re.S)
        if listing:
            desc = ('了解如何用静隐管理 macOS 应用的自动退出、关闭窗口后的延迟和后台任务例外。' if lang == 'zh' else 'Practical guides to quitting Mac apps with Quitty, choosing exit delays, and keeping important background processes running.')
            for attr in ('name="description"', 'property="og:description"', 'name="twitter:description"'):
                html=re.sub(r'(<meta '+attr+r' content=")[^"]*(")',lambda m:m[1]+escape(desc,quote=True)+m[2],html,count=1)
        html=add_blog_schema(html, brand, HOST+route, f'{HOST}/blog/{lang}/', '首页' if lang=='zh' else 'Home', blog_title)
        file.write_text(html)
