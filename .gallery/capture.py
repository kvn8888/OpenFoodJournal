import shutil, json, os, plistlib, subprocess as sp, sys, time, hashlib
from pathlib import Path
from PIL import Image
import numpy as np

def run(*args, **kw):
    return sp.check_output(args,text=True,**kw).strip()
def sim(*args,**kw): return run('xcrun','simctl',*args,**kw)
out=Path(os.environ['OUT'])
out.mkdir(exist_ok=True,parents=True)
device=os.environ['DEVICE']
runtime='com.apple.CoreSimulator.SimRuntime.iOS-'+run('xcrun','--sdk','iphonesimulator','--show-sdk-version').replace('.','-')
uid=sim('create',device,device,runtime)
sim('boot',uid)
sim('bootstatus',uid,'-b')
sim('ui',uid,'appearance','light')
sim('status_bar',uid,'override','--time','9:41','--wifiBars','3','--batteryState','charged','--batteryLevel','100')
app=Path(sys.argv[1])
info=plistlib.loads((app/'Info.plist').read_bytes())
bundle=info['CFBundleIdentifier']
current='preview' in bundle
sim('install',uid,str(app))
docs=Path(sim('get_app_container',uid,bundle,'data'))/'Documents'
manifest=dict(source=run('git','rev-parse','HEAD'),captureHarness=os.environ['GITHUB_SHA'],run=os.environ['GITHUB_RUN_ID'],xcode=run('xcodebuild','-version'),runtime=runtime,device=device,orientation='portrait',appearance='light',bundle=bundle,version=info['CFBundleShortVersionString'],families=info['UIDeviceFamily'],fixture='2026-08-12T12:00:00Z, en_US, Large, fixed synthetic meals and conversation, in-memory SwiftData, simulated network adapter',images=[],gaps=[])
def save():
    (out/'manifest.json').write_text(json.dumps(manifest,indent=2))
def probe(command):
    response=docs/'gallery-response'
    response.unlink(missing_ok=True)
    (docs/'gallery-request').write_text(command)
    for _ in range(90):
        if response.exists(): return json.loads(response.read_text())
        time.sleep(.12)
    raise RuntimeError('Simulator app did not respond')
def shot(name,facts):
    png=out/(name+'.png')
    sim('io',uid,'screenshot',str(png))
    manifest['images'].append(dict(facts,action=page,file=png.name,sha256=hashlib.sha256(png.read_bytes()).hexdigest(),pixels=Image.open(png).size))
    save()
def axe(*args): return run(os.environ['AXE'],*args,'--udid',uid,timeout=20)
pages=['journal','food-bank','history','assistant','sidebar','composer','attachments','scan','scan-review','settings']
if current: pages+=['reasoning']
pages+=['onboard-'+str(i) for i in range(5 if current else 6)]
routes='environment appearance journalBackground goalsMeals micronutrientGoals ai scanning assistant research keys key-gemini usage foodBank shelf foodIcons connections appleHealth turso data safety disclaimers about' if current else 'goalsMeals shelf turso disclaimers'
pages+=['settings-'+s for s in routes.split()]
variants={}
if current:
    for route, key, values in [
        ('scanning','ai.provider',['openRouter','openAICompatible']),
        ('assistant','assistant.provider',['openAI','azureOpenAI','anthropic','museSpark','openAICompatible','openRouter']),
        ('research','assistant.researchProvider',['tavily','parallel','exa'])
    ]:
        for val in values:
            variants['settings-'+route+'-'+val]=('settings-'+route,['-'+key,val])
    for key in 'openRouter azureOpenAI openAI anthropic museSpark openAICompatible tavily parallel exa'.split():
        variants['settings-key-'+key]=('settings-key-'+key,[])
if current and os.environ.get('PAGES')=='all':
    pages.extend(variants)
if os.environ.get('PAGES')=='conditional':
    pages=list(variants)
elif os.environ.get('PAGES','all')!='all':
    pages=os.environ['PAGES'].split(',')
save()
def legacy_menu():
    local=Path(__file__).parent
    shutil.copyfile(local/'LegacyMenuTests.swift','OpenFoodJournalUITests/ScreenshotTests.swift')
    results=Path(os.environ['RUNNER_TEMP'])/'legacy.xcresult'
    # Build the runner for this simulator. The application retains UIDeviceFamily=1.
    args=['xcodebuild','-scheme','OpenFoodJournalScreenshots','-configuration','Release',
          '-destination','platform=iOS Simulator,id='+uid,'-derivedDataPath',os.environ['RUNNER_TEMP']+'/DD',
          '-parallel-testing-enabled','NO','CODE_SIGNING_ALLOWED=NO','SWIFT_OPTIMIZATION_LEVEL=-Onone',
          '-only-testing:OpenFoodJournalUITests/ScreenshotTests/testOpenMenu','-resultBundlePath',str(results),'test']
    with (out/'menu-test.log').open('w') as log:
        sp.run(args,stdout=log,stderr=sp.STDOUT,check=True)
    ex=results.parent/'menu-attachments'
    run('xcrun','xcresulttool','export','attachments','--path',str(results),'--output-path',str(ex))
    files=json.loads((ex/'manifest.json').read_text())
    result=next(a for t in files for a in t['attachments'] if 'legacy-menu' in a['suggestedHumanReadableName'])
    return ex/result['exportedFileName']

for page in pages:
    print(page,flush=True)
    try:
        tab={'food-bank':'foodBank','food-bank-long':'foodBank','history':'history'}.get(page,'assistant' if page in ('assistant','sidebar','composer','attachments','reasoning') else 'journal')
        target,launchArgs = variants.get(page,(page,[]))
        env=os.environ.copy()
        env.update({'SIMCTL_CHILD_'+k:v for k,v in {'OFJ_UI_TEST_MODE':'1','OFJ_SCREENSHOT_MODE':'1','OFJ_PAGE':target,'OFJ_STEP':page.split('-')[-1],'OFJ_TAB':tab,'TZ':'UTC'}.items()})
        sim('launch','--terminate-running-process',uid,bundle,'-AppleLanguages','(en)','-AppleLocale','en_US','-UIPreferredContentSizeCategoryName','UICTContentSizeCategoryL',*launchArgs,env=env)
        time.sleep(2.7)
        facts=probe('read')
        if page=='attachments' and not current:
            if os.environ.get('PAGES')=='attachments':
                raw=legacy_menu()
                path=out/'attachments.png'
                shutil.copyfile(raw,path)
                manifest['images'].append(dict(facts,action=page,file=path.name,sha256=hashlib.sha256(path.read_bytes()).hexdigest(),pixels=Image.open(path).size))
                save()
                continue
            axe('tap','--label','Add attachment')
            time.sleep(.7)
        shot(page,facts)
        if page=='settings':
            for i in range(1,70):
                before=probe('read')
                if before.get('offset',0)>=before.get('max',0)-1: break
                probe('advance')
                time.sleep(.65)
                facts=probe('read')
                shot(f'settings-scroll-{i:02d}',facts)
                if abs(before['offset']-facts['offset'])<.2: break
        if page in ['settings','attachments','reasoning','sidebar','journal','scan-review','settings-environment','onboard-0']:
            try: (out/(page+'.ax.json')).write_text(axe('describe-ui'))
            except Exception as ex: print(ex)
    except Exception as ex:
        manifest['gaps'].append([page,str(ex)])
        save()
        print('GAP',page,ex,flush=True)
save()
if not manifest['images']: raise RuntimeError('No app captures')
