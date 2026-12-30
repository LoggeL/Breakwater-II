"""Bake filmstrip chapter thumbnails from the actual live Metal scene."""
import json,subprocess as sp,sys
from pathlib import Path
import numpy as np
import cv2 as cv
base=Path(__file__).resolve().parent
tmp=base/'metal_build'
out=base/'dailies'
out.mkdir(exist_ok=True)
chapter=json.loads((base/'meshtest/tracks/tracks.json').read_text('utf-8'))['chapters']
angles=json.loads((base/'meshtest/angles/angles.json').read_text('utf-8'))['cameras']
tracks=[('Begleitfahrt',0,3906),('Gesamte Flotte',0,3906)]
titles=['Schatten der Flotte','Vordere Batterie','Hangartor','Hubturbine','Glockenboje','Am Bug','Abgrund','Projektilkamera','Katapultfahrt','Aufbauten','Seitengeschütz','Geschützgrube']
for i,r in enumerate(angles):tracks.append((titles[i],r['frameStart'],r['frameEnd']))
tracks.extend([('Unterflug',96,161),('Schwarzer Zerstörer',309,383)])
directed=json.loads((base/'meshtest/angles/list.json').read_text('utf-8'))
assert len(directed)==36 and directed[0]['first']==0 and directed[-1]['last']==3906
assert all(a['last']+1==b['first'] for a,b in zip(directed,directed[1:]))
data={'labels':[],'chapters':chapter,'cuts':[dict(label=r['name'],**r) for r in directed]}
tracks.append(('Mit dem Bruchstück',1368,2254))
if (base/'meshtest/angles/cameraS.bin').is_file():tracks.append(('Filmschnitt',0,3906))
if (base/'meshtest/angles/cameraU.bin').is_file():tracks.append(('Am Geschütz',886,2312))
for i,(title,a,b) in enumerate(tracks):
    key=chr(65+i) if i<17 else 'SU'[i-17]
    rig='underwing' if i==14 else 'junction' if i==15 else 'fleet'
    data['labels'].append(dict(key=key,name=title,first=a,last=b,scene=rig))
    if len(sys.argv)>1 and key not in sys.argv[1:]:continue
    print(key,title,flush=True)
    lo=a+1 if rig=='fleet' else 1
    ids=np.unique(np.rint(lo+(np.arange(24)+.5)*(b-a)/24).astype(int))
    folder=tmp/('thumbnails_'+key)
    run=sp.run([tmp/'BW10','--scene',rig,'--width','640','--shadow','2048','--steps','15','--warmup','0','--samples','2',
        '--camera',str(i if i<14 or i>=16 else 0),'--out',folder,'--frames',','.join(map(str,ids))],cwd=base,capture_output=True,encoding='utf-8')
    assert run.returncode==0,run.stdout+run.stderr
    frames=[np.fromfile(folder/f'f{k:04d}.bgra','u1').reshape(272,640,4)[:,:,:3] for k in ids]
    strip=np.concatenate([cv.resize(frame[:,90:550],(180,106),interpolation=cv.INTER_AREA) for frame in frames],axis=1)
    assert cv.imwrite(str(out/(key+'.jpg')),strip,[cv.IMWRITE_JPEG_QUALITY,92])
    poster=cv.resize(frames[1 if i==18 else 7 if i==10 else 9],(400,170),interpolation=cv.INTER_AREA)
    assert cv.imwrite(str(out/(key+'-angle.jpg')),poster,[cv.IMWRITE_JPEG_QUALITY,95])
    for k in ids:(folder/f'f{k:04d}.bgra').unlink()
    folder.rmdir()
(out/'show.json').write_text(json.dumps(data,ensure_ascii=False,indent=2))

