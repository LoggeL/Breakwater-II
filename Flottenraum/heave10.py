"""Mooring, six averaged degrees of freedom in the GPU sea.
Buoyancy is integrated on a disc of nine independent water contacts. Horizontal
return, finite chain length, rotational inertia and drag are stateful. Forces
are mass normalised, so no mass fit for the actual prop is implied.
"""
from pathlib import Path
import numpy as np, math,json,hashlib
from math import sin,cos
base=Path(__file__).resolve().parent
tr=base/'meshtest/tracks'
sea=base/'tidetest'
frames=np.fromfile(tr/'clock.bin','<f4').reshape(-1,4)[:,0].astype(float)
clock=np.fromfile(sea/'clock10.f32','<f4').reshape(-1,2).astype(float)
tide=np.memmap(sea/'tide10.f16',mode='r',dtype='<f2').reshape(224,288,384,4)
freq=120
dt=1/freq
T=np.arange(frames.min()-8.,frames.max()+dt,dt)
# Pads before the first shot (8 s), interpolate only after the fixed-step solve.
phi=np.arange(8)*math.pi/4
rim=np.c_[np.r_[0,np.cos(phi)*1.215],np.r_[0,np.sin(phi)*1.215]]
def rolling(xy):
    p=xy[None]+rim[None,:,:]+np.zeros((T.size,1,1))
    v=np.zeros((T.size,9))
    d=np.array([.501,-.8655])
    size=144.;amp=.748;sign=1.
    for k in range(6):
        w=2*np.pi/size
        p0=w*(p@d)-T[:,None]*np.sqrt(9.81*w)+k*1.713
        h=np.sin(p0)
        v+=amp*(h+.149*h*h)
        p-=d*(amp*np.cos(p0)*.75)[:,:,None]
        sign*=-1
        a=(.345+sin(7.21*k)*.97)*sign+1.314
        d=np.array([cos(a),-sin(a)])
        size*=.638;amp*=.708
    return v
def sample(pos,layer):
    uv=(pos+np.array([2048,2880]))*np.array([384/4096,288/4032])
    if uv[0,0]<0 or layer<=.001 or layer>=222.99:return np.zeros((len(pos),4))
    ij=np.floor(uv).astype('i')
    f=(uv-ij)[:,:,None];x,y=ij.T;t=int(layer);a=layer-t
    def at(j):
        return ((tide[j,y,x]*(1-f[:,0])+tide[j,y,x+1]*f[:,0])*(1-f[:,1])+
                (tide[j,y+1,x]*(1-f[:,0])+tide[j,y+1,x+1]*f[:,0])*f[:,1])
    return at(t)*(1-a)+at(t+1)*a
def simulate(xy):
    w=rolling(xy);slices=np.interp(T,frames,clock[:,1])
    trajectory=np.zeros((len(T),6));v=np.zeros(6)
    x,y=rim.T
    states=np.zeros((len(T),6))
    for k in range(1,len(T)):
        p=trajectory[k-1]
        z=w[k].copy()
        ux=uy=0.
        if xy[0]>0 and 26<T[k]<49:
            flow=sample(xy+rim+p[:2],slices[k])
            z+=flow[:,0]
            ux,uy=flow[0,2:]
        # Rise saturates as the collar is inundated. Added mass resists the
        # sudden overtopping bore. Submerged keel and line limit excursion.
        pos=p[2]+y*sin(p[3])-x*sin(p[4])
        lift=np.clip((z-pos)*9.81/1.26,-9.81,10.5)
        h=z.mean()-p[2]
        roll,pitch=p[3:5]
        line=max(0.,p[2]-.93+.11*(p[0]**2+p[1]**2))
        vrel=np.array([ux,uy])-v[:2]
        acc=np.zeros(6)
        acc[:2]=vrel*(.55+.53*np.abs(vrel))-(.77+.32*line)*p[:2]
        acc[:2]+=.085*np.array([sin(1.727*T[k]),cos(1.011*T[k])])
        acc[2]=lift.mean()-.94*v[2]-.105*abs(v[2])*v[2]-.295*line
        hydrod=np.array([np.mean(y*lift),-np.mean(x*lift)])
        heel=-vrel[::-1]*np.array([.69,-.55])
        acc[3:5]=hydrod*1.83+heel-(2.53+.47*abs(v[3:5]))*v[3:5]-5.1*np.sin(p[3:5])
        acc[5]=.165*sin(.68*T[k])+.019*vrel[1]-1.74*p[5]-1.61*v[5]
        v+=acc*dt
        trajectory[k]=p+v*dt
        states[k]=[z.mean(),ux,uy,line,lift.mean(),v[2]]
    q=np.stack([np.interp(frames,T,a) for a in trajectory.T],axis=1)
    rot=np.zeros((len(q),3,4))
    for i,(dx,dy,z,rx,ry,rz) in enumerate(q):
        a,b,c=cos(rx),cos(ry),cos(rz);d,e,f=sin(rx),sin(ry),sin(rz)
        rot[i,:,:3]=[[c*b,c*e*d-a*f,c*a*e+f*d],[b*f,a*c+f*d*e,a*f*e-c*d],[-e,b*d,b*a]]
        keel=np.array([0.,0.,-.45])
        rot[i,:,3]=np.r_[xy+[dx,dy],z]+keel-rot[i,:,:3]@keel
    err=states[:,0]-trajectory[:,2]
    ages=(T>30.99)&(T<35.1)
    stats=dict(ordinary_error_rms_m=float(np.sqrt((err[ages]**2).mean())),max_heave_m=float(q[:,2].max()),peak_tilt_deg=np.degrees(abs(q[:,3:5]).max(axis=0)).tolist(),max_horizontal_m=np.linalg.norm(q[:,:2],axis=1).max(),step_hz=freq)
    return rot,stats
if __name__=='__main__':
    a,qa=simulate(np.array([102.,-2291.]))
    b,qb=simulate(np.array([-9025.,-544.]))
    assert max(qa['peak_tilt_deg'])<70 and qa['max_horizontal_m']<14.
    o=np.stack([a,b],axis=1).astype('<f4')
    assert np.isfinite(o).all() and np.abs(np.linalg.det(o[:,:,:,:3])-1).max()<2e-6
    o.tofile(tr/'heave.bin')
    doc=dict(fps=24,shape=list(o.shape),sea='GPU pressure atlas plus six travelling wave bands',actors=[6,7],results=[qa,qb],sha256=hashlib.sha256(o.tobytes()).hexdigest())
    (tr/'heave.json').write_text(json.dumps(doc,indent=2)+'\n')
    print(doc)

