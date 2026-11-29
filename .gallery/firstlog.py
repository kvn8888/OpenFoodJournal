import json,os
from pathlib import Path
from PIL import Image,ImageOps,ImageDraw,ImageFont
p=Path(os.environ['OUT'])
m=json.loads((p/'manifest.json').read_text())
assert set(m['families'])=={1,2}
pages={'onboard-0':'Welcome','onboard-1':'Practice Journal','onboard-2':'Targets','onboard-3':'AI Scanning','food-bank':'Food Bank','food-bank-long':'Long-name fixture'}
assert set(r['file'] for r in m['images'])=={k+'.png' for k in pages}
font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial Bold.ttf',25)
sheet=Image.new('RGB',(1500,1450),'#f1f2ed')
draw=ImageDraw.Draw(sheet)
for i,(key,title) in enumerate(pages.items()):
    with Image.open(p/(key+'.png')) as im:
        thumb=ImageOps.contain(im.convert('RGB'),(480,650),Image.Resampling.LANCZOS)
        x,y=i%3*500,i//3*725
        sheet.paste(thumb,(x+(500-thumb.width)//2,y+48))
        draw.text((x+12,y+8),title,font=font,fill='#1c302a')
sheet.save(p/'contact.jpg',quality=91)
(p/'index.html').write_text('<meta name="viewport" content="width=device-width"><style>body{font:16px system-ui;max-width:1250px;margin:auto}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(290px,1fr));gap:10px}img{width:100%}</style><h1>First Log and On Shelf</h1><p>'+m['device']+' · Preview · '+m['source']+'</p><main>'+''.join(f'<section><h2>{v}</h2><a href="{k}.png"><img src="{k}.png"></a></section>' for k,v in pages.items())+'</main>')
