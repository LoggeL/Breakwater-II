"""Read the actual delivery back. Inspect seams using forward and backward frame differences."""
import json,sys,hashlib
import cv2 as cv
import numpy as np
from pathlib import Path
from film10_gpu import getmeta,save,read,hashfile
def inspect(path,manifest):
    m=read(manifest);assert hashfile(path)==m['sha256']
    cap=cv.VideoCapture(str(path))
    assert cap.isOpened()
    a=[];last=None
    nf=m['frames']
    cuts=[q['outputFirst'] for q in m['shots']]
    cuts=m.get('boundaries',cuts)
    assert cuts[0]==1 and cuts==sorted(set(cuts)) and cuts[-1]<=nf
    for frame in range(1,nf+1):
        ok,p=cap.read();assert ok and list(p.shape)==[m['height'],m['width'],3],frame
        s=cv.resize(p,(320,136),interpolation=cv.INTER_AREA)
        y=cv.cvtColor(s,cv.COLOR_BGR2GRAY)
        av=y.mean()
        delta=0 if last is None else cv.absdiff(s,last).mean()
        ed=cv.Laplacian(y,cv.CV_32F).std()
        a.append([av,y.std(),y.max(),delta,ed])
        last=s
    assert not cap.grab();cap.release()
    vals=np.array(a)
    for k in cuts:vals[k-1,3]=0
    delta=vals[:,3]
    assert np.isfinite(vals).all()
    still=[i+1 for i in np.flatnonzero(delta<.003).tolist() if i+1 not in cuts]
    flats=[i+1 for i in np.flatnonzero(vals[:,1]<.5).tolist()]
    jumps=np.argsort(delta)[-18:][::-1]
    near=np.maximum(np.roll(delta,1),np.roll(delta,-1))
    gaps=np.argsort(delta/(near+.5))[-12:][::-1]
    report=dict(file=path.name,frames=nf,cuts=cuts,rawBlack=flats,repeated=still,
                luminanceExtrema=vals[:,0].min().item(),peak=vals[:,0].max().item(),
                largest=[[int(i)+1,round(float(delta[i]),3)] for i in jumps],
                isolated=[[int(i)+1,round(float(delta[i]),3),round(float(near[i]),3)] for i in gaps],
                averageDelta=np.percentile(delta,[25,50,95,99]).round(3).tolist())
    print(path.name,nf, 'flat',flats[:8],'still',still[:6],len(still),'largest',report['largest'][:6],'isolated',report['isolated'][:5],'min max',round(report['luminanceExtrema'],1),round(report['peak'],1),flush=True)
    save(manifest.with_suffix('.checked.json'),report)
    np.save(manifest.with_suffix('.quality.npy'),vals)
if __name__=="__main__":
    inspect(Path(sys.argv[1]),Path(sys.argv[2]))

