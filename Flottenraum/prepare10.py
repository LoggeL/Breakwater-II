"""Build the portable renderer from source. Use resources from an unpacked release.
Reads the chosen data, verifies each item and creates local resources explicitly.
No network dependencies. Source archive excludes proprietary SDK files and scene data.
"""
import argparse,json,os,sys,hashlib,shutil,subprocess as sp
from pathlib import Path
src=Path(__file__).resolve().parent
def sha(f):
    with f.open('rb') as p:return hashlib.file_digest(p,'sha256').hexdigest()
def find(folder):
    path=folder.resolve()
    for x,kind in [(path/'Contents/Resources',False),(path/'System',True),(path,path.name=='System')]:
        ledger=x/'stage.json'
        if not ledger.is_file():continue
        return x,json.loads(ledger.read_text('utf-8-sig')),kind
    raise FileNotFoundError('Choose the Flottenraum application or its Windows folder.')
def attach(folder,copy):
    data,table,win=find(folder)
    if src==data or src.is_relative_to(data):raise ValueError('Extract the source into a separate directory.')
    checked={}
    for k,item in table.items():
        name=k.removeprefix('System/') if win else k
        if not name.startswith(('meshtest/','audio/','dailies/','lens/','tidetest/')):continue
        q=data/name
        if not q.resolve().is_relative_to(data) or q.is_symlink():raise ValueError(k)
        if q.stat().st_size!=item['bytes'] or sha(q)!=item['sha256']:raise ValueError('Check failed: '+k)
        checked[name]=item
    for name in ('meshtest/angles/cameraS.bin','meshtest/angles/cameraU.bin','meshtest/xpbd/Rail_082.bin',
                 'audio/reelU.wav','dailies/show.json','lens/sharedFullRD.bin','tidetest/tide10.f16'):
        assert name in checked,name
    print(len(checked),'stage files verified')
    # Never point the render scripts at the signed application for writes.
    for name,item in checked.items():
        path=src/name
        path.parent.mkdir(parents=True,exist_ok=True)
        if path.exists():
            if sha(path)!=item['sha256']:raise FileExistsError(path)
            continue
        if copy or os.name=='nt':shutil.copyfile(data/name,path)
        else:
            try:sp.run(['/bin/cp','-c',data/name,path],stdout=sp.DEVNULL,stderr=sp.DEVNULL,check=True)
            except sp.CalledProcessError:shutil.copyfile(data/name,path)
        if sha(path)!=item['sha256']:raise IOError(path)
def build():
    if os.name=='nt':
        for name in ('compile.cmd','compile_rt.cmd'):sp.run(['cmd','/d','/c',name],cwd=src,check=True)
        sp.run([src/'build/Flottenraum.exe','--check'],cwd=src,check=True)
    elif sys.platform=='darwin':
        target=src/'metal_build'
        target.mkdir(exist_ok=True)
        args=['clang++','-std=c++17','-O3','-fobjc-arc','-arch','arm64','-mmacosx-version-min=14.0','-framework','Metal']
        for f,out,libs in [('native10.mm','BW10',['Foundation']),('Viewer10.mm','Flottenraum',['AppKit','AVFoundation','QuartzCore','UniformTypeIdentifiers'])]:
            sp.run(args+[v for s in libs for v in ['-framework',s]]+[f,'-o',target/out],cwd=src,check=True)
    else:raise SystemExit('Expected Apple Silicon macOS or Windows with CUDA.')
if __name__=='__main__':
    a=argparse.ArgumentParser()
    a.add_argument('stage',type=Path,nargs='?',help='Flottenraum.app or the extracted Windows application directory')
    a.add_argument('--copy',action='store_true',help='Use a byte copy when possible instead of an independent APFS clone')
    a.add_argument('--only-data',action='store_true')
    opt=a.parse_args()
    if opt.stage:attach(opt.stage,opt.copy)
    if not opt.only_data:build()

