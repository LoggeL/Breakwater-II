"""Assemble an original stage cut from the same clock, live geometry and mix.
Frame IDs on CLI are 1-based (inclusive), app timecode is zero-based.
No raw frame sequence is needed on disk. Optional --root for a bundled app.
"""
from pathlib import Path
import argparse, datetime, hashlib, json, os, re, shutil, subprocess as sp, sys, time
if os.name=='nt' and os.environ.get('FF'):
    os.environ.setdefault('FFMPEG',os.environ['FF'])
    os.environ.setdefault('FFPROBE',str(Path(os.environ['FF']).with_name('ffprobe.exe')))
directory=Path(__file__).resolve().parent
pic=directory.parent
delivery=directory.parents[2]/'outputs/Fleet/Breakwater II - Fassung 10/Renderer' if (pic/'finish10.py').is_file() else directory/'Ausgabe'
def read(p):return json.loads(Path(p).read_text(encoding="utf-8"))
def save(p,obj):Path(p).write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n',encoding="utf-8")
def hashfile(p):
    with open(p,'rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def getmeta(p):
    return json.loads(sp.check_output([os.environ.get('FFPROBE','ffprobe'),'-v','error','-show_entries','stream=codec_name,codec_type,width,height,avg_frame_rate,duration,sample_rate,channels,nb_frames,color_space,color_transfer,color_primaries','-of','json',str(p)]))['streams']
def command():
    a=argparse.ArgumentParser()
    a.add_argument("project",help="Camera letters with optional 1-based global ranges like J,K:1025-1283,M")
    a.add_argument("--title",default="")
    a.add_argument("--root",default=directory,type=Path)
    a.add_argument("--exe",default=None,type=Path)
    a.add_argument("--engine-home",type=Path,help="Mac only. Directory with compiled shader sources and stage data")
    a.add_argument("--rt",type=int,choices=[0,1,2,3,4],default=0,help="0 raster, 1 refit per frame, 2 rebuild, 3 incremental BVH updates, 4 instance moving ships and update torn skin")
    a.add_argument("--lens",type=Path,help="Optional registered camera data for the fleet")
    a.add_argument("--cycles-rd",action="store_true",help="Use the matched shot positions with a registered lens")
    a.add_argument("--output",default=None,type=Path)
    a.add_argument("--log",default=None,type=Path)
    a.add_argument("--audio",choices=["foley","sound","silent"],default="foley")
    a.add_argument("--soundtrack",type=Path,help="Use a complete stereo WAV matching the edited sequence and its speed, starting at output frame one")
    a.add_argument("--cull",type=int,choices=[0,1],help="Override the engine default for conservative visibility culling")
    a.add_argument("--width",type=int,default=1920)
    a.add_argument("--aa",type=int,default=8)
    a.add_argument("--overcrank",type=int,default=1,choices=[1,2,3,4,5,6,8,10,12,16],
                   help="Render extra 3D time samples per film frame and slow down the chosen track")
    a.add_argument("--steps",type=int,default=32)
    a.add_argument("--shadow",type=int,default=4096)
    a.add_argument("--warmup",type=int,default=1)
    a.add_argument("--threads",type=int,default=8)
    a.add_argument("--crf",type=int,default=15)
    a.add_argument("--preset",default='medium')
    a.add_argument("--replace",action='store_true')
    a.add_argument("--reel",action='store_true',help="Add fades on each FX cut even when the ranges touch")
    return a.parse_args()
def render(a):
    t0=time.perf_counter()
    root=a.root.resolve()
    exe=a.exe.resolve() if a.exe else (
        root/('build/BreakwaterRTX.exe' if a.rt else 'build/BreakwaterGPU.exe') if os.name=='nt' else
        root/'metal_build/BW10' if (root/'metal_build/BW10').exists() else root.parent/'MacOS/BW10')
    if not exe.is_file():raise FileNotFoundError(exe)
    if os.name=='nt' and a.engine_home:raise ValueError("Use --root for data on Windows")
    if a.lens and not a.lens.is_file():raise FileNotFoundError(a.lens)
    if a.cycles_rd and not a.lens:raise ValueError('Specify --lens for --cycles-rd')
    show=read(root/'dailies/show.json')['labels']
    pieces=[]
    nf=0
    for part in a.project.upper().split(','):
        m=re.fullmatch(r'([A-QSU])(?::(\d+)-(\d+))?',part)
        if not m:raise ValueError('Camera or range: '+part)
        key=m.group(1);cam={'S':17,'U':18}.get(key,ord(key)-65);t=show[cam];assert t['key']==key
        start,end=t['first']+1,t['last']+1
        lo,hi=(int(m.group(2)),int(m.group(3))) if m.group(2) else (start,end)
        if not start<=lo<=hi<=end:raise ValueError(f"{key} outside {start}..{end}")
        offset=start-1 if t['scene']!='fleet' else 0
        pieces.append(dict(key=key,name=t['name'],scene=t['scene'],first=lo,last=hi,offset=offset,
            camera=0 if offset else cam,outputFirst=nf+1,outputLast=nf+(hi-lo+1)*a.overcrank))
        nf+=(hi-lo+1)*a.overcrank
    title='Breakwater II - '+(a.title or pieces[0]['name'])
    dest=(a.output or delivery/(title+'.mp4')).resolve()
    dest.parent.mkdir(parents=True,exist_ok=True)
    fn=dest.with_name('.'+dest.stem+'.printing-'+str(os.getpid())+'.mp4')
    if dest.exists() and not a.replace:raise FileExistsError(dest)
    inside_app=(root.name=='Resources' and root.parent.name=='Contents')
    log=(a.log or (dest.with_suffix('.log') if inside_app else root/'metal_build'/dest.with_suffix('.log').name)).resolve()
    log.parent.mkdir(exist_ok=True,parents=True)
    w=a.width;h=w*17//40
    if w%160:raise ValueError("Width must be a multiple of 160")
    cmd=[os.environ.get('FFMPEG','ffmpeg'),'-loglevel','error','-nostdin','-y','-f','rawvideo','-pixel_format','bgra','-video_size',f'{w}x{h}',
        '-framerate','24','-i','pipe:0']
    aux=[]
    if a.soundtrack:
        wav=a.soundtrack.resolve()
        if a.audio!='foley':raise ValueError("Choose either --soundtrack or --audio")
        a.audio='original'
        stream=next(x for x in getmeta(wav) if x['codec_type']=='audio')
        if stream['channels']!=2 or int(stream['sample_rate'])!=48000 or abs(float(stream['duration'])-nf/24)>.00002:
            raise ValueError(f"{nf} frames require {nf*2000} stereo samples at 48 kHz")
        cmd+=['-i',str(wav)]
        aux+=['-map','0:v:0','-map','1:a:0','-c:a','aac','-b:a','288k','-ar','48000']
    elif a.audio!='silent':
        # Follow the exterior microphone for U. All the film tracks use the global clock.
        folders=(root/'audio',pic/'cache/rev10/single-c',root/'engineRoom/keelBlack/diveaudio')
        tracks={};ranges=[]
        for p in pieces:
            own=p['key']=='U' and a.audio=='foley' and any((q/'reelU.wav').is_file() for q in folders)
            asset='reelU.wav' if own else a.audio+'.wav'
            if asset not in tracks:
                wav=next(q/asset for q in folders if (q/asset).is_file())
                tracks[asset]=len(tracks)+1
                cmd+=['-i',str(wav)]
            p['audioFile']=asset
            if ranges and not a.reel and ranges[-1][1]+1==p['first'] and ranges[-1][2]==asset:
                ranges[-1][1]=p['last']
            else:ranges.append([p['first'],p['last'],asset])
        audio=[];n=len(ranges);heads={}
        for track,index in tracks.items():
            pos=[i for i,q in enumerate(ranges) if q[2]==track]
            if len(pos)==1:
                heads[pos[0]]=f'[{index}:a]'
            else:
                heads.update({i:f'[snd{i}]' for i in pos})
                audio.append(f'[{index}:a]asplit={len(pos)}'+''.join(heads[i] for i in pos))
        for i,(l,r,asset) in enumerate(ranges):
            size=2000*(r-l+1)
            fade=min(8500,size//4)
            head=heads[i]
            offset,last=(886,2313) if asset=='reelU.wav' else (0,3907)
            trim=f'{head}atrim=start_sample={(l-1-offset)*2000}:end_sample={(r-offset)*2000},asetpts=N/SR/TB'
            if l!=1+offset:trim+=f',afade=t=in:ns={min(fade,2160)}'
            if r!=last:trim+=f',afade=t=out:ss={size-fade}:ns={fade}'
            if a.overcrank>1:
                trim+=f',asetrate={48000//a.overcrank},aresample=48000,apad=whole_len={size*a.overcrank},atrim=end_sample={size*a.overcrank}'
            audio.append(trim+f'[a{i}]')
        if n>1:audio.append(''.join(f'[a{i}]' for i in range(n))+f'concat=n={n}:v=0:a=1[aud]')
        aux+=['-filter_complex',';'.join(audio),'-map','0:v:0','-map','[aud]' if n>1 else '[a0]',
              '-c:a','aac','-b:a','288k','-ar','48000']
    else:aux+=['-an']
    cmd+=aux+['-vf','scale=out_color_matrix=bt709:out_range=tv,format=yuv420p',
              '-color_primaries','bt709','-colorspace','bt709','-color_trc','bt709',
              '-c:v','libx264','-preset',a.preset,'-crf',str(a.crf),'-threads',str(a.threads),
              # 48 kHz is a common clock for the sound samples and the 24 Hz
              # picture. A millisecond MP4 movie timescale can trim the last
              # 16 or 32 samples when the frame count isn't divisible by three.
              '-movie_timescale','48000','-movflags','+faststart','-metadata','title='+title,'-metadata','comment='+a.project,str(fn)]
    manifest=dict(title=title,output=dest.name,frames=nf,width=w,height=h,fps=24,crf=a.crf,audio=a.audio,
                  samples=a.aa,shadows=a.shadow,steps=a.steps,shots=pieces,rayMode=a.rt,engine=exe.name,overcrank=a.overcrank,
                  device=('CUDA + OptiX' if a.rt else 'CUDA') if os.name=='nt' else ('Metal RT' if a.rt else 'Metal'))
    if a.soundtrack:manifest.update(track=wav.name,trackSHA=hashfile(wav))
    if a.cull is not None:manifest['cull']=a.cull
    if a.lens:manifest.update(lens=a.lens.name,lensSHA=hashfile(a.lens),cyclesRD=a.cycles_rd)
    plan=root/'meshtest/angles/list.json'
    if a.lens:
        from struct import iter_unpack
        lens=list(iter_unpack('<16f',a.lens.read_bytes()))
        if len(lens)!=3907:raise ValueError("Expected 3907 lens samples")
        manifest['boundaries']=[p['outputFirst']+a.overcrank*(f-p['first']) for p in pieces
            for f in range(p['first'],p['last']+1) if f==p['first'] or lens[f-1][-1]<0]
    elif all(p['key']=='U' for p in pieces):
        manifest['boundaries']=[p['outputFirst'] for p in pieces]
        manifest['directorSHA']=hashfile(root/'meshtest/angles/cameraU.bin')
    elif any(p['key']=='S' for p in pieces) and plan.is_file():
        segments=read(plan)
        cuts=set()
        for p in pieces:
            cuts.add(p['outputFirst'])
            if p['key']=='S':
                for shot in segments:
                    start=int(shot['first'])+1
                    if p['first']<start<=p['last']:cuts.add(p['outputFirst']+a.overcrank*(start-p['first']))
        manifest['boundaries']=sorted(cuts)
        manifest['directorSHA']=hashfile(root/'meshtest/angles/cameraS.bin')
    print(f'{title} | {nf} frames, {w}x{h}, {a.aa} samples, {a.audio}',flush=True)
    with log.open('wb') as diary:
        encode=sp.Popen(cmd,cwd=root,stdin=sp.PIPE,stderr=diary)
        try:
            for p in pieces:
                s=time.perf_counter()
                args=['--scene',p['scene'],'--camera',str(p['camera']),'--width',str(a.width),'--shadow',str(a.shadow),
                      '--steps',str(a.steps),'--samples',str(a.aa),'--warmup',str(a.warmup),'--pipe','--start',
                      str(p['first']-p['offset']),'--stop',str(p['last']-p['offset'])]
                if a.cull is not None:args+=['--cull',str(a.cull)]
                if a.rt:args+=['--rt',str(a.rt)]
                if a.overcrank>1:args+=['--overcrank',str(a.overcrank)]
                if a.engine_home:args+=['--home',str(a.engine_home.resolve())]
                if a.lens:args+=['--lens',str(a.lens.resolve())]
                if a.cycles_rd:args+=['--cycles-rd']
                print(' '.join(args),flush=True)
                sp.run([str(exe),*args],cwd=root,stdout=encode.stdin,stderr=diary,check=True)
                p['renderAndTransferSeconds']=round(time.perf_counter()-s,3)
        finally:
            encode.stdin.close()
            ret=encode.wait()
        if ret:raise RuntimeError('ffmpeg failed '+str(ret)+' see '+str(log))
    manifest['completeSeconds']=round(time.perf_counter()-t0,3)
    lines=log.read_text('utf-8',errors='replace').splitlines()
    meta=getmeta(fn)
    video=next(x for x in meta if x['codec_type']=='video')
    assert int(video['nb_frames'])==nf and video['width']==w and video['height']==h and video['avg_frame_rate']=='24/1' and video['color_space']=='bt709',meta
    if a.audio!='silent':
        audio=next(x for x in meta if x['codec_type']=='audio')
        assert abs(float(audio['duration'])-nf/24)<.0015 and audio['channels']==2 and int(audio['sample_rate'])==48000,meta
    reported=[int(x.split()[1]) for x in lines if x.startswith('FRAME ')]
    expected=[k-p['offset'] for p in pieces for k in range(p['first'],p['last']+1) for _ in range(a.overcrank)]
    assert reported==expected,(len(reported),len(expected),reported[:3],expected[:3])
    summaries=[x for x in lines if x.startswith('RESULT ')]
    assert len(summaries)==len(pieces)
    for p,s in zip(pieces,summaries):p['stats']=dict(zip(s.split()[2::2],map(float,s.split()[3::2])))
    manifest.update(streams=meta,sha256=hashfile(fn),bytes=fn.stat().st_size)
    save(log.with_suffix('.json'),manifest)
    fn.replace(dest)
    print(f"Finished {nf}f in {manifest['completeSeconds']}s. {dest}",flush=True)
if __name__=="__main__":render(command())

