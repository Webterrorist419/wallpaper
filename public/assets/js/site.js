'use strict';
(() => {
  const data = JSON.parse(document.getElementById('page-data').textContent);
  const {lang, strings:s, categories} = data;
  const store = (key,value) => { try { localStorage.setItem(key,value); } catch { /* optional preferences */ } };
  document.querySelector('.theme-toggle')?.addEventListener('click', () => {
    const theme = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
    document.documentElement.dataset.theme = theme; store('kelvorian-theme',theme);
  });
  document.querySelectorAll('[data-language]').forEach(a => a.addEventListener('click', () => store('kelvorian-language',a.dataset.language)));
  // Language preference is remembered, but never forces navigation away from an indexed URL.
  const dialog = document.getElementById('preview');
  document.querySelectorAll('[data-open-preview]').forEach(b => b.addEventListener('click', async () => {
    const img=dialog.querySelector('img'); img.src=img.dataset.original;
    dialog.showModal();
    try { if (dialog.requestFullscreen && !document.fullscreenElement) await dialog.requestFullscreen(); } catch { /* Native dialog remains usable. */ }
  }));
  const closePreview = () => { if(document.fullscreenElement === dialog) document.exitFullscreen().catch(()=>{}); dialog.close(); };
  document.querySelector('[data-close-preview]')?.addEventListener('click', closePreview);
  dialog?.addEventListener('cancel', () => { if(document.fullscreenElement === dialog) document.exitFullscreen().catch(()=>{}); });
  document.addEventListener('keydown', e => { if(e.key==='/' && !/INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName)) { const el=document.getElementById('search'); if(el){ e.preventDefault(); el.focus(); } } });
  const form=document.getElementById('filters'); if(!form) return;
  const params=new URLSearchParams(location.search);
  const catMatch=location.pathname.match(/\/category\/([a-z0-9-]+)\//);
  if(catMatch && !params.has('category')) params.set('category',catMatch[1]);
  for(const [key,value] of params) if(form.elements.namedItem(key)) form.elements.namedItem(key).value=value;
  if(params.size || catMatch) form.querySelector('details').open=true;
  const results=document.getElementById('results');
  // On the home page use ordinary GET navigation to the searchable catalog.
  if(!results) return;
  let matches=[], page=1, controller;
  const size=data.pageSize;
  const el=(tag,cls,text) => {const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;};
  const localized=w=>({title:w.localizations?.[lang]?.title || w.title,description:w.localizations?.[lang]?.description || w.description});
  const categoryName=id=> {const c=categories.find(c=>c.id===id);return c?.names[lang] || c?.names.en || id;};
  function card(w){
    const article=el('article','wallpaper-card'), a=el('a','picture'), img=el('img');
    a.href=`/${lang}/wallpaper/${w.id}/`;img.src=w.thumbnail;img.srcset=`${w.thumbnailSmall} 480w, ${w.thumbnail} 960w`;img.sizes='(max-width:520px) 100vw, (max-width:800px) 50vw, 33vw';img.alt=localized(w).title;img.width=w.width;img.height=w.height;img.loading='lazy';img.decoding='async';
    a.append(img,el('span','image-label',`${w.width} × ${w.height}`));
    const content=el('div','card-content'), body=el('div'), titleLink=el('a'), cat=el('a','category-label',categoryName(w.category)), download=el('a','download-icon','↓');
    titleLink.href=a.href;titleLink.append(el('h3','',localized(w).title));cat.href=`/${lang}/category/${w.category}/`;download.href=w.original;download.download=w.filename;download.setAttribute('aria-label',s.download);body.append(titleLink,cat);content.append(body,download);article.append(a,content);return article;
  }
  function render(){
    results.replaceChildren();const head=el('div','section-heading');head.append(el('h2','',s.results),el('span','result-count',String(matches.length)));results.append(head);
    const grid=el('div','wallpaper-grid');matches.slice((page-1)*size,page*size).forEach(w=>grid.append(card(w)));
    results.append(matches.length?grid:el('p','empty-state',s.empty));
    let nav=document.querySelector('.pagination');if(!nav){nav=el('nav','pagination');results.after(nav);}nav.replaceChildren();nav.setAttribute('aria-label',s.catalog);
    const pages=Math.max(1,Math.ceil(matches.length/size));
    if(page>1){const b=el('button','button secondary',s.previous);b.onclick=()=>{page--;render();results.scrollIntoView({block:'start'});};nav.append(b);}
    nav.append(el('span','',`${page} ${s.of} ${pages}`));
    if(page<pages){const b=el('button','button secondary',s.next);b.onclick=()=>{page++;render();results.scrollIntoView({block:'start'});};nav.append(b);}
  }
  const fetchJSON=async(url,signal)=>{const r=await fetch(`${url}?v=${encodeURIComponent(data.revision)}`,{signal,cache:'no-cache'});if(!r.ok)throw Error('catalog');return r.json();};
  async function search(updateURL=true){
    controller?.abort();controller=new AbortController();const {signal}=controller;
    const p=new URLSearchParams(new FormData(form));for(const [k,v] of [...p])if(!v)p.delete(k);
    if(updateURL)history.replaceState(null,'',`${location.pathname}?${p}`);
    const query=(p.get('q')||'').trim().toLocaleLowerCase(lang), cat=p.get('category'), orientation=p.get('orientation'), ratio=p.get('ratio'), format=p.get('format'), since=p.get('date');
    let minW=Number(p.get('width'))||0,minH=Number(p.get('height'))||0;
    const res=(p.get('resolution')||'').split('x').map(Number);
    matches=[];page=1;results.setAttribute('aria-busy','true');
    try{
      const manifest=await fetchJSON('/data/wallpapers.json',signal);
      const shards=cat?(manifest.categories.find(c=>c.id===cat)?.pages||[]):manifest.pages;
      // Fetch one small shard at a time; the initial page never downloads a full catalog.
      for(const path of shards){
        const batch=await fetchJSON(path,signal);
        for(const w of batch){
          const loc=localized(w);const text=[loc.title,loc.description,categoryName(w.category),...(w.tags||[])].join(' ').toLocaleLowerCase(lang);
          if(query&&!text.includes(query)||cat&&w.category!==cat||orientation&&w.orientation!==orientation||format&&w.format!==format||since&&w.publishedAt.slice(0,10)<since||w.width<minW||w.height<minH)continue;
          // Resolution tiers follow the actual long/short edges and also work for phones.
          if(res[0]&&(Math.max(w.width,w.height)<res[0]||Math.min(w.width,w.height)<res[1]))continue;
          if(ratio){const [rw,rh]=ratio.split(':').map(Number);if(Math.abs(w.width/w.height-rw/rh)>.015)continue;}
          matches.push(w);
        }
      }
      const sort=p.get('sort');
      if(sort==='pixels')matches.sort((a,b)=>b.width*b.height-a.width*a.height);
      else if(sort==='random'){for(let i=matches.length-1;i>0;i--){const j=Math.floor(Math.random()*(i+1));[matches[i],matches[j]]=[matches[j],matches[i]];}}
      else matches.sort((a,b)=>b.publishedAt.localeCompare(a.publishedAt));
      if(!signal.aborted)render();
    }catch(error){if(error.name!=='AbortError'){results.replaceChildren(el('p','empty-state',s.loadError));}}
    finally{if(!signal.aborted)results.removeAttribute('aria-busy');}
  }
  form.addEventListener('submit',e=>{e.preventDefault();search();});
  form.addEventListener('reset',()=>setTimeout(()=>{for(const element of form.elements)if(element.name)element.value=element.name==='sort'?'newest':'';search();},0));
  if(location.search)search(false);
})();
