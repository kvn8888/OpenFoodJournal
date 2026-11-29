"""Build the offline comparison, long-form crops and two promo proofs on a hosted Mac."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont,ImageOps
import cv2, numpy as np
import json, re, html, hashlib
from collections import Counter

base=Path('output')
cap=base/'captures'
promo=base/'promo-studies'
promo.mkdir(exist_ok=True,parents=True)
proof=cap/'review'
proof.mkdir(exist_ok=True,parents=True)
sources={}
fontfiles={'regular':'/System/Library/Fonts/Supplemental/Arial.ttf','bold':'/System/Library/Fonts/Supplemental/Arial Bold.ttf'}
def font(n,b=False): return ImageFont.truetype(fontfiles['bold' if b else 'regular'],n)
def page(title,body):
    return f"""<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{title}</title><style>body{{font:16px/1.5 system-ui,sans-serif;margin:3vw auto;padding:0 2vw;max-width:1440px;background:#f8f8f5;color:#182925}}a{{color:#126253}}h1{{letter-spacing:-.04em}}main{{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:20px}}img{{width:100%;height:auto}}figure{{margin:0}}figcaption{{padding:4px 0 18px}}</style><h1>{title}</h1>{body}</html>"""
def card(path,title,thumb=None): return f'<figure><a href="{path}"><img loading="lazy" src="{thumb or path}" alt="{html.escape(title)}"></a><figcaption>{html.escape(title)}</figcaption></figure>'
def basename(i): return i['file'][:-4]
def stitch(folder,items):
    items=[r for r in items if r['file']=='settings.png' or 'settings-scroll-' in r['file']]
    items.sort(key=lambda r: (r['file'] != 'settings.png', r['file']))
    if len(items)==1 and items[0].get('max',0)-items[0].get('offset',0)<1:
        import shutil
        shutil.copyfile(folder/'settings.png',folder/'settings-full.png')
        (folder/'stitch.json').write_text(json.dumps({'method':'entire page fits initial viewport','frames':1}))
        return items[0]['pixels'][1]
    if len(items)<2: raise ValueError('Missing scroll sequence')
    # Estimate each actual displacement from repeated high-contrast content.
    # Fixed chrome votes for zero. Ignore it and require a cluster of agreeing
    # keypoint matches plus a low residual in the final join's overlapping band.
    def load(it):return cv2.imread(str(folder/it['file']))
    detector=cv2.SIFT_create(nfeatures=3500)
    prev=load(items[0])
    h,w=prev.shape[:2]
    scale=min(1,850/w)
    def descriptors(im):
        small=cv2.resize(im,None,fx=scale,fy=scale,interpolation=cv2.INTER_AREA)
        gray=cv2.cvtColor(small,cv2.COLOR_BGR2GRAY)
        return detector.detectAndCompute(gray,None)
    kp,desc=descriptors(prev)
    parts=[]
    log=[]
    start=0
    for rec in items[1:]:
        curr=load(rec)
        kp2,desc2=descriptors(curr)
        pairs=cv2.BFMatcher().knnMatch(desc,desc2,k=2)
        dy=[]
        for a,b in pairs:
            if a.distance >= .79*b.distance: continue
            x,y=kp[a.queryIdx].pt
            xx,yy=kp2[a.trainIdx].pt
            if abs(x-xx)<2 and 2 < y-yy < h*scale*.72: dy.append((y-yy)/scale)
        if len(dy)<5: raise ValueError(f"Insufficient matched content in {rec['file']} ({len(dy)} offsets)")
        bins=Counter(round(v/4) for v in dy)
        peak=bins.most_common(1)[0][0]*4
        agree=[v for v in dy if abs(v-peak)<5]
        if len(agree)<5: raise ValueError('Ambiguous overlap')
        shift=round(np.median(agree))
        # Refine at full pixel scale. Search only the central content region,
        # so status/nav bars and any simulator window surround cannot dominate.
        region=lambda im:cv2.cvtColor(im[:,w*3//8:w*5//8],cv2.COLOR_BGR2GRAY)
        a,b=region(prev),region(curr)
        opts=[]
        for d in range(max(1,shift-4),shift+5):
            for seam in range(max(start+12,d+int(h*.18),int(h*.43)),int(h*.82),10):
                band=a[seam-9:seam+9].astype('float32')
                bb=b[seam-d-9:seam-d+9].astype('float32')
                if band.shape!=bb.shape:continue
                loss=np.mean(np.abs(band-bb))
                opts.append((loss+.0001*abs(d-shift)+.00001*abs(seam-h*.65),d,seam,loss))
        if not opts: raise ValueError('No safe seam in content')
        _,d,seam,loss=min(opts)
        if loss>8: raise ValueError(f'Unmatched seam {loss}')
        log.append(dict(source=rec['file'],shift=d,seam=seam,matches=len(agree),residual=float(loss)))
        parts.append(prev[start:seam].copy())
        start=seam-d
        prev,kp,desc=curr,kp2,desc2
    parts.append(prev[start:])
    stitched=np.vstack(parts)
    if items[-1].get('offset',0)<items[-1].get('max',1)-2: raise ValueError('Did not reach bottom')
    if folder.name.endswith('-pad'):
        app_width=round(items[0]['window'][0]*items[0]['scale'])
        if 0 < app_width < w:
            left=(w-app_width)//2
            stitched=stitched[:,left:left+app_width]
    cv2.imwrite(str(folder/'settings-full.png'),stitched)
    (folder/'stitch.json').write_text(json.dumps(log,indent=2))
    return stitched.shape[0]
coverage={}
for folder in sorted(cap.glob('*-*')):
    mfile=folder/'manifest.json'
    if not mfile.exists(): continue
    m=json.loads(mfile.read_text())
    items=m['images']
    sources[folder.name]={basename(i):folder/i['file'] for i in items}
    try: coverage[folder.name]=dict(fullSettingsPixels=stitch(folder,items))
    except Exception as ex: coverage[folder.name]=dict(stitchGap=str(ex))
    def route_action(r):
        k=basename(r)
        if k.startswith('settings-scroll-'): return 'Journal → Settings. Advance the normal scroll view and capture its settled content offset.'
        if k=='settings': return 'Journal → Settings. Initial navigation destination.'
        if k.startswith('settings-'): return 'Journal → Settings. Initialize the named built-in destination: '+k[9:]+'. Provider variants use temporary launch-domain preferences.'
        if k.startswith('onboard-'): return 'Launch with onboarding incomplete. Select the existing onboarding TabView page '+k.split('-')[1]+'.'
        actions={'sidebar':'Assistant → Show Chats (1.6) / Conversations sheet (1.5).','attachments':'Assistant → Add attachment, open menu.','composer':'Assistant, focus the composer and stage an unsent sample question.','reasoning':'Assistant, focus the composer then open the Fast/Smart selector.','scan':'Journal → Scan, camera-free fixture and real camera controls.','scan-review':'Journal → Scan, insert the same synthetic bowl image into the real captured-photo review state.'}
        return actions.get(k, 'Select the '+k+' root tab with seeded data.')
    m.update(configuration='Preview' if folder.name.startswith('after-') else 'Release',storeBuildReference='1.5 (4)' if folder.name.startswith('before-') else None,simulatorOnly=True)
    present={basename(r) for r in items}
    m['supersededFailures']=[g for g in m['gaps'] if g[0] in present]
    m['gaps']=[g for g in m['gaps'] if g[0] not in present]
    for r in items: r['actionDescription']=route_action(r)
    mfile.write_text(json.dumps(m,indent=2))
    names=[basename(i) for i in items if 'scroll-' not in i['file']]
    contents=''.join(card(n+'.png',n) for n in names)
    full='<a href="settings-full.png">Full-length Settings PNG</a> · ' if (folder/'settings-full.png').exists() else ''
    (folder/'index.html').write_text(page(folder.name,f'<p>{m["device"]} · {m["runtime"]} · {m["source"]}</p><p>{full}<a href="manifest.json">Provenance and scroll sequence</a></p><main>{contents}</main>'))
def pastefit(canvas,src,box):
    x,y,w,h=box
    im=ImageOps.contain(Image.open(src).convert('RGB'),(w,h),Image.Resampling.LANCZOS)
    canvas.paste(im,(int(x+(w-im.width)/2),int(y+(h-im.height)/2)))
def duplicates():
    result={}
    for lane,files in sources.items():
        thumbs={}
        similar=[]
        for name,src in files.items():
            if 'scroll-' in name:continue
            a=np.array(Image.open(src).convert('L').resize((165,260))).astype('float32')
            for k,val in thumbs.items():
                if np.mean(abs(a-val))<.65:similar.append([k,name])
            thumbs[name]=a
        result[lane]=similar
    return result
report={'settings':coverage,'nearIdenticalForReview':duplicates()}
(cap/'image-review.json').write_text(json.dumps(report,indent=2))
pairs=[]
for device in ['phone','pad']:
    bef=sources.get('before-'+device,{})
    aft=sources.get('after-'+device,{})
    for name in ['journal','food-bank','history','assistant','sidebar','composer','attachments','scan-review','settings','settings-goalsMeals','settings-shelf','settings-turso','settings-disclaimers','onboard-0','onboard-1','onboard-2','onboard-3','onboard-4']:
        if name not in bef or name not in aft: continue
        art=Image.new('RGB',(1120,1120),'#f2f1ec')
        g=ImageDraw.Draw(art)
        g.text((32,22),name.replace('-',' ').title(),fill='#1c302a',font=font(34,True))
        for x,label,src in [(14,'App Store 1.5 · rebuilt',bef[name]),(566,'1.6 · Preview',aft[name])]:
            g.text((x+18,76),label,font=font(23),fill='#40574d')
            pastefit(art,src,(x,128,536,956))
        dest=proof/f'{device}-{name}.jpg'
        art.save(dest,quality=90)
        pairs.append(card(f'review/{dest.name}',f'{device} · {name}'))
    # Six pairs visible as one sheet per device.
    chart=Image.new('RGB',(1350,916),'white')
    for j,key in enumerate(['journal','food-bank','history','assistant','settings','sidebar']):
        src=proof/f'{device}-{key}.jpg'
        if src.exists():pastefit(chart,src,((j%3)*450,(j//3)*458,450,458))
    chart.save(proof/(device+'-contact.jpg'),quality=91)
for d,name,kicker,lines in [('phone','journal','FOOD JOURNAL',['Your day,','at a glance.']),('pad','history','NUTRITION HISTORY',['See the shape','of your month.'])]:
    src=sources.get('after-'+d,{}).get(name)
    if not src:continue
    w,h=(1320,2868) if d=='phone' else (2048,2732)
    art=Image.new('RGB',(w,h),'#ecefe4' if d=='phone' else '#143e38')
    g=ImageDraw.Draw(art)
    ink='#17392e' if d=='phone' else '#f6f4df'
    x=int(w*.077); g.text((x,int(h*.052)),'OpenFoodJournal',font=font(int(w*.035),True),fill=ink)
    g.line((x,int(h*.091),w-x,int(h*.091)),fill=ink,width=2)
    g.text((x,int(h*.11)),kicker,font=font(int(w*.018),True),fill=ink)
    for j,line in enumerate(lines):g.text((x,int(h*.135)+j*int(w*.095)),line,font=font(int(w*.096),True),fill=ink)
    y=int(h*(.285 if d=='phone' else .318))
    pastefit(art,src,(x,y,w-2*x,h-y-int(h*.065)))
    g.text((x,int(h*.955)),'DRAFT  /  '+('iPhone' if d=='phone' else 'iPad · iPhone compatibility mode'),font=font(int(w*.018)),fill=ink)
    art.save(promo/(d+'-draft.png'))
    art.thumbnail((550,900));art.save(promo/(d+'-review.jpg'),quality=92)
for device in ['phone','pad']:
    sides=[]
    for lane,label in [('before','1.5 · Release-source rebuild'),('after','1.6 · Preview')]:
        folder=cap/(lane+'-'+device)
        if not (folder/'settings-full.png').exists(): continue
        seq=[r for r in json.loads((folder/'manifest.json').read_text())['images'] if r['file']=='settings.png' or r['file'].startswith('settings-scroll-')]
        href='../'+folder.name+'/settings-full.png'
        raw=' '.join('<a href="../'+folder.name+'/'+r['file']+'">'+str(i+1)+'</a>' for i,r in enumerate(seq))
        sides.append(f'<section><h2>{label}</h2><p>Raw viewports {raw}</p><div class="scroll"><a href="{href}"><img src="{href}" alt="Full Settings"></a></div></section>')
    (proof/(device+'-settings-full.html')).write_text(page('Full Settings · '+device,'<style>.columns{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:24px}.scroll{overflow:auto;max-height:78vh;border:1px solid #ccc}.columns section{min-width:0}</style><div class="columns">' + ''.join(sides)+'</div>'))
links=' · '.join(f'<a href="{k}/index.html">{k}</a>' for k in sources)
(cap/'index.html').write_text(page('OpenFoodJournal · 1.5 and 1.6',f'<p>US App Store 1.5 (4) release-source rebuild and 1.6 Preview simulator candidate. Both use synthetic August 12, 2026 data. The iPad runs each iPhone-only app in compatibility mode.</p><p>{links}</p><p><a href="review/phone-settings-full.html">Compare full iPhone Settings</a> · <a href="review/pad-settings-full.html">Compare full iPad Settings</a></p><p><a href="review/phone-contact.jpg">iPhone contact sheet</a> · <a href="review/pad-contact.jpg">iPad contact sheet</a> · <a href="../promo-studies/phone-draft.png">iPhone promo draft</a> · <a href="../promo-studies/pad-draft.png">iPad promo draft</a></p><main>{"".join(pairs)}</main>'))
print(json.dumps(report))
