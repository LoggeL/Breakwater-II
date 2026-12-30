"""Low angle on the bell. Run after prepare10.py, from any working directory."""
import argparse,math,sys,subprocess,struct
from pathlib import Path
src=Path(__file__).resolve().parent

def ease(a):
    s=max(0.,min(1.,a))
    return s*s*(3.-2.*s)

def unit(v):
    n=math.sqrt(sum(x*x for x in v))
    return tuple(x/n for x in v)

def pose(i):
    # 3D metre coordinates. Keep the horizon level. The camera descends as
    # the wave reaches the lens. It does not share the buoy's rotation.
    u=(i-2523)/144
    t=ease(.17+.85*u)
    fall=ease((i-2652)/25)
    gaze=math.radians(47.-21.*t-2.*fall)
    sn,cs=math.sin(gaze),math.cos(gaze)
    radius=13.48-3.98*t
    lead=2.85-.92*t
    eye=(102.+sn*radius,-2291.-cs*radius,2.52+(.26*math.sin(5.1*u-.7)-.16*t-.78*fall))
    target=(102.+cs*lead,-2291.+sn*lead,2.15+(.70*math.sin(4.5*u-.36)+.19*t-.12*ease((i-2613)/26)-1.17*fall))
    f=unit(tuple(y-x for x,y in zip(eye,target)))
    r=unit((f[1],-f[0],-0.))
    up=unit((r[1]*f[2],-r[0]*f[2],r[0]*f[1]-r[1]*f[0]))
    return (*eye,*r,*up,*f,1663.-231.*t-77.*fall,0.,0.)

def build(data):
    q=bytearray(data)
    if len(q)!=3907*64:raise ValueError('Expected the cut with 3907 frames')
    for i in range(2523,2682):
        struct.pack_into('<15f',q,64*i,*pose(i))
    off=2682*64+60
    struct.pack_into('<f',q,off,-abs(struct.unpack_from('<f',q,off)[0]))
    return q

def run():
    cli=argparse.ArgumentParser(description='Glockenboje, seitliche Kamera am Wellenberg')
    cli.add_argument('--test',action='store_true',help='Nur den Durchgang durch die Wasseroberfläche rendern')
    cli.add_argument('--tempo',action='store_true',help='Im Tempo des Films rendern')
    cli.add_argument('--raster',action='store_true',help='Raytracing deaktivieren')
    cli.add_argument('--ziel',type=Path,help='Neuer Dateiname für den Clip')
    opts=cli.parse_args()
    lens=build((src/'meshtest/angles/cameraS.bin').read_bytes())
    tag='Boje'+('Test' if opts.test else '')+('Normal' if opts.tempo else 'Zeitlupe')+('Raster' if opts.raster else '')
    out=(opts.ziel or src/(tag+'.mp4')).resolve()
    out.parent.mkdir(parents=True,exist_ok=True)
    if out.suffix.lower()!='.mp4':raise ValueError("Expected an MP4 file")
    for ending in ['.mp4','.json','.log','.bin']:
        if out.with_suffix(ending).exists():raise FileExistsError(out.with_suffix(ending))
    cam=out.with_suffix('.bin')
    with cam.open('xb') as f:f.write(lens)
    args=[sys.executable,str(src/'film10_gpu.py'),'S:2649-2665' if opts.test else 'S:2524-2682',
       '--lens',str(cam),'--title','Bell Buoy','--overcrank','1' if opts.tempo else '4',
       '--output',str(out),'--log',str(out.with_suffix('.log')),'--width','1920','--aa','12',
       '--steps','36','--shadow','4096','--rt','0' if opts.raster else '4',
       '--audio','foley','--crf','12','--preset','slow']
    subprocess.run(args,cwd=src,check=True)
if __name__=='__main__':run()
