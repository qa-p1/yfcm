import numpy as np
from engine import to_lab, to_rgb
# baseline of ordinary scenes: 33 brightness steps, then per zone (share, a, b, var a, cov, var b)
BASE_Q = np.array([.1546,.2169,.2596,.2912,.3094,.3281,.3468,.3666,.3865,.4071,.4292,.4526,.4792,.5074,.535,.5601,.5845,.6102,.6375,.6614,.6834,.7032,.7228,.7432,.7643,.7837,.8005,.8146,.831,.8568,.9061,.9658,.9975])
BASE_Z = np.array([[.274884,.01069,.020005,.000371,.000006,.000543],[.426904,.007686,.025344,.001035,.000685,.002636],[.338793,-.000924,-.004766,.000917,.000038,.002599]])
ZONES = np.array([.25,.55,.85])

def zone(k, at, width):
    L, ab = k[:,0], k[:,1:]; w = np.exp(-(L-at)**2/(2*width**2)); m = (w[:,None]*ab).sum(0)/(w.sum()+1e-6)
    for _ in range(4):                              # near grey areas tell the cast, a forest does not
        v = w*np.exp(-((ab-m)**2).sum(1)/.0072)*np.exp(-(ab**2).sum(1)/.012)
        if v.sum() > 1e-4: m = (v[:,None]*ab).sum(0)/v.sum()
    d = ab-m; c = (w[:,None,None]*d[:,:,None]*d[:,None,:]).sum(0)/(w.sum()+1e-6)
    return np.array([w.sum()/len(L), *m, c[0,0], c[0,1], c[1,1]])

def root(m): e, v = np.linalg.eigh(m); return (v*np.sqrt(e.clip(1e-14)))@v.T
def carry(S, T): s = root(S+np.eye(2)*2e-5); i = np.linalg.inv(s); return i@root(s@T@s)@i      # linear Monge Kantorovich

def steal(photo):                                   # photo: rgb 0..1, longest side 200, cinema bars cut off
    k = to_lab(photo.reshape(-1,3)); q = np.quantile(k[:,0], np.clip(np.linspace(0,1,33),.004,.996))
    z = np.array([zone(k,a,.13) for a in ZONES]); whole = zone(k,.5,9.); n = 48; x = np.linspace(0,1,n+1)
    y = np.interp(x, np.r_[0,BASE_Q,1], np.r_[q[0]*.8,q,min(1,q[-1]*1.02)]); t = x+(y-x)*.68
    for _ in range(10): t[1:-1] = (t[:-2]+2*t[1:-1]+t[2:])/4
    t = np.r_[t[0], t[0]+np.cumsum(np.diff(t).clip(.32/n,2.1/n))]; t = t/max(1,t[-1])
    parts = []
    for i in range(3):
        w = min(1,z[i,0]*7); u = whole*(1-w)+z[i]*w; cov = lambda v: np.array([[v[3],v[4]],[v[4],v[5]]])
        m = carry(cov(BASE_Z[i]), cov(u)); size = np.linalg.norm(m)/2**.5; keep = 1 if size < .35 else .62
        m = np.eye(2)*min(1.25,size)*(1-keep) + m*min(size,1.45)/max(size,1e-6)*keep
        d = (u[1:3]-BASE_Z[i,1:3])*.85; d = d*min(1,.085/max(np.linalg.norm(d),1e-6)); parts.append((m,BASE_Z[i,1:3],d))
    def look(rgb):
        c = to_lab(rgb); L = c[...,0]; w = np.stack([np.exp(-(L-a)**2/.045)+1e-5 for a in ZONES],-1); w = w/w.sum(-1,keepdims=True)
        ab = sum(w[...,i,None]*(o+d+(c[...,1:]-o)@m.T) for i,(m,o,d) in enumerate(parts))
        return to_rgb(np.concatenate([np.interp(L,x,t)[...,None], ab*((1-np.exp(-L*10))*(1-.6*((L-.86)/.14).clip(0,1)**2))[...,None]],-1))
    return look                                     # sample it on a 33 grid to get the table
