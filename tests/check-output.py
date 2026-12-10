"""Development-only static artifact validator; Python is not used by the site."""
import json
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlparse, unquote
import xml.etree.ElementTree as ET

root = Path(sys.argv[1] if len(sys.argv) > 1 else 'public').resolve()
site = json.loads((root.parent / 'config/site.json').read_text(encoding='utf-8'))
languages = site['languages']
errors = []
class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.links=[]; self.canonical=[]; self.alternates={}; self.ids=[]; self.lang=''; self.title=''; self.intitle=False; self.description=[]
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag=='html': self.lang=a.get('lang')
        if a.get('id'): self.ids.append(a['id'])
        if tag=='title': self.intitle=True
        if tag=='meta' and a.get('name')=='description': self.description.append(a.get('content',''))
        if tag=='link' and a.get('rel')=='canonical': self.canonical.append(a['href'])
        if tag=='link' and a.get('rel')=='alternate': self.alternates[a['hreflang']]=a['href']
        if tag in ('a','link','script','img'):
            v=a.get('href') or a.get('src')
            if v: self.links.append(v)
        if tag=='img' and not a.get('alt'): errors.append('Missing alt')
        if tag=='form' and a.get('method','get').lower()!='get': errors.append('Non-GET form')
    def handle_endtag(self, tag):
        if tag=='title': self.intitle=False
    def handle_data(self, data):
        if self.intitle: self.title+=data

titles=set()
for path in root.rglob('*.html'):
    parser=Page(); parser.feed(path.read_text(encoding='utf-8'))
    if parser.lang not in languages: errors.append(f'{path}: wrong language')
    if len(parser.canonical)!=1 or not parser.description or not parser.title: errors.append(f'{path}: missing SEO')
    if not all(url.startswith(site['origin']+'/') for url in parser.canonical+list(parser.alternates.values())): errors.append(f'{path}: wrong canonical/hreflang origin')
    if set(parser.alternates)!=set(languages+['x-default']): errors.append(f'{path}: hreflang')
    if len(parser.ids)!=len(set(parser.ids)): errors.append(f'{path}: duplicate IDs')
    relative=path.relative_to(root).as_posix()
    if relative not in ('index.html','404.html'):
        key=(parser.lang,parser.title)
        if key in titles: errors.append(f'{path}: duplicate title within language')
        titles.add(key)
    for link in parser.links+list(parser.alternates.values()):
        parsed=urlparse(link)
        if parsed.netloc and f'{parsed.scheme}://{parsed.netloc}'!=site['origin']: continue
        if not parsed.path: continue
        target=root / unquote(parsed.path).lstrip('/')
        if target.is_dir(): target=target/'index.html'
        if not target.is_file(): errors.append(f'{relative}: missing {link}')

ns={'s':'http://www.sitemaps.org/schemas/sitemap/0.9','i':'http://www.google.com/schemas/sitemap-image/1.1'}
urls=set()
for path in root.glob('sitemap*.xml'):
    tree=ET.parse(path)
    local_urls=set()
    for loc in tree.findall('.//s:loc',ns)+tree.findall('.//i:loc',ns):
        url=loc.text
        if not url.startswith(site['origin']+'/'): errors.append(f'Wrong sitemap origin: {url}')
        if url in local_urls: errors.append(f'Duplicate sitemap location within file: {url}')
        local_urls.add(url)
        urls.add(url)
        target=root / urlparse(url).path.lstrip('/')
        if target.is_dir(): target=target/'index.html'
        if not target.is_file(): errors.append(f'Missing sitemap URL: {url}')
manifest=json.loads((root/'data/wallpapers.json').read_text(encoding='utf-8'))
items=[]
for shard in manifest['pages']:
    items+=json.loads((root/shard.lstrip('/')).read_text(encoding='utf-8'))
if len(items)!=manifest['total']: errors.append('Manifest total mismatch')
for w in items:
    if len(w['id'])!=16 or not w['id'].isascii() or not w['id'].isalnum(): errors.append('Bad ID')
    for field in ('original','thumbnail','thumbnailSmall'):
        if Path(w[field]).stem!=w['id']: errors.append('Image filename must use the exact 16-character ID')
    import hashlib
    if hashlib.sha256((root/w['original'].lstrip('/')).read_bytes()).hexdigest()!=w['sha256']: errors.append('Original SHA mismatch')
print(f'Validated {len(list(root.rglob("*.html")))} HTML pages, {len(urls)} sitemap locations, {len(items)} originals, {len(languages)} languages.')
if errors:
    print('\n'.join(errors[:50]));sys.exit(1)
print('PASS static links, languages, SEO, HTML structure, sitemaps and original SHA-256.')
