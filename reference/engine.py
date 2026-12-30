import numpy as np
from scipy.ndimage import gaussian_filter as gf, map_coordinates as mc, zoom

M1 = np.array([[.4122214708,.5363325363,.0514459929],[.2119034982,.6806995451,.1073969566],[.0883024619,.2817188376,.6299787005]])
M2 = np.array([[.2104542553,.793617785,-.0040720468],[1.9779984951,-2.428592205,.4505937099],[.0259040371,.7827717662,-.808675766]])
to_lin = lambda v: np.where(v <= .04045, v/12.92, ((np.maximum(v,0)+.055)/1.055)**2.4)
to_srgb = lambda v: np.where(v <= .0031308, 12.92*v, 1.055*np.maximum(v,1e-9)**(1/2.4)-.055)
to_lab = lambda c: np.cbrt(to_lin(c) @ M1.T) @ M2.T
raw_rgb = lambda k: ((k @ np.linalg.inv(M2).T)**3) @ np.linalg.inv(M1).T
def to_rgb(k):                                     # lower chroma until the colour fits, never clip a channel first
    k = k.copy(); k[...,0] = k[...,0].clip(0,1)
    for _ in range(8):
        r = raw_rgb(k); k[...,1:] *= np.where((r.min(-1) < -.003) | (r.max(-1) > 1.003), .86, 1)[...,None]
    return to_srgb(raw_rgb(k).clip(0,1)).clip(0,1)
lum = lambda x: x @ np.array([.2126,.7152,.0722])
blur = lambda x, s: gf(x, (s,s,0)) if s > .05 else x
film = lambda x: ((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14)).clip(0,1)**(1/2.2)     # scene light to screen

def colour(c, p):                                  # the part that is baked into a 33 x 33 x 33 table
    k = to_lab(c); L, a, b = k[...,0], k[...,1], k[...,2]; g = lambda n, d=0: p.get(n, d)
    l = L + g('con')/100*.16*np.sin((L-.5)*2*np.pi)*(1-abs(L-.5)*.6)
    l = (g('lo')/100 + (g('hi',100)-g('lo'))/100*l).clip(0,1)**g('gam',1)
    h, C = np.arctan2(b,a), np.hypot(a,b)
    skin = np.exp(-(h-.95)**2/.18)*np.minimum(1, C*9); s = g('sat',100)/100; s = s+(1-s)*.45*skin
    for name, at, wide in (('red',.45,.22),('green',2.1,.35),('blue',-1.65,.35)):
        turn, more = g(name,(0,0)); w = np.exp(-(np.angle(np.exp(1j*(h-at))))**2/wide); h = h+np.radians(turn)*w; s = s*(1+more/100*w)
    if g('mono'): s = s*0; mw = np.array(g('mw',(30,59,11)))/100; l = l+.55*(c@mw-c@np.array([.3,.59,.11]))
    ws, wm, wh = (1-L)**2*(1-np.exp(-L*9)), 4*L*(1-L), L**1.8*(1-.55*L**8); out = [l.clip(0,1), np.cos(h)*C*s, np.sin(h)*C*s]
    for n, w in (('sh',ws),('mid',wm),('hl',wh)): out[1] = out[1]+g(n,(0,0))[0]/700*w; out[2] = out[2]+g(n,(0,0))[1]/700*w
    return to_rgb(np.stack(out,-1))

def shoot(x, p, seed=1):                           # x: linear scene light, middle grey .18
    rng = np.random.default_rng(seed); H, W = x.shape[:2]; u = W/1000; g = lambda n, d=0: p.get(n, d)
    yy, xx = np.mgrid[0:H,0:W]; nx, ny = (xx-W/2)/(W/2), (yy-H/2)/(W/2); r = np.hypot(nx,ny)/np.hypot(1,H/W)
    x = x*2**g('ev')*np.array([2**(g('temp')/100*.55), 2**(-g('tint')/100*.35), 2**(-g('temp')/100*.55)])
    if g('fish'): f = g('fish')/100*.45; R = np.hypot(nx,ny); d = 1-f+f*R**2; x = np.stack([mc(x[...,i], [H/2+ny*d*W/2, W/2+nx*d*W/2], order=1, mode='nearest') for i in range(3)],-1); x = x*(R[...,None] < .97) if g('fish') > 90 else x
    if g('ca') or g('split'):
        sh = g('ca')/100*.010; x = np.stack([mc(x[...,i], [H/2+(yy-H/2)*(1+k*sh), W/2+(xx-W/2)*(1+k*sh)-k*g('split')/100*14*u], order=1, mode='nearest') for i,k in ((0,-1),(1,0),(2,1))],-1)
    x = blur(x, g('soft')/100*5*u)
    hot = np.minimum(x*np.clip((x.max(-1,keepdims=True)-.75)/1.45,0,1), 7)
    x = x + g('halo')/100*blur(hot,7*u)*np.array([.55,.13,.03]) + g('glow')/100*(blur(hot,10*u)*.22+blur(hot,38*u)*.30) + g('mist')/100*.5*(blur(x,24*u)-x*.55)
    x = x*(1-g('vig')/100*.85*np.clip((r-.25)/.75,0,1)[...,None]**1.6)
    if g('px'): k = g('px')/max(H,W); lo = blur(x,.45/k if k<1 else 0); x = lo
    y = colour(film(x), p)
    if g('px'):
        hh, ww = max(8,int(H*k)), max(8,int(W*k)); y = np.stack([mc(y[...,i], np.mgrid[0:hh,0:ww]/k+.5/k-.5, order=1, mode='nearest') for i in range(3)],-1); u2 = 1
    n = lambda sh, s: (lambda q: q/(q.std()+1e-9))(gf(rng.normal(size=sh), s) if s > .3 else rng.normal(size=sh))
    h2, w2 = y.shape[:2]; l = lum(y)[...,None]; amp = (1-(abs(l-.42)*1.35)**1.6).clip(.12,1)
    if g('sharp'): y = y+g('sharp')/100*1.3*(y-blur(y, 1.1 if g('px') else 1.8*u))
    if g('cn'): y = y+g('cn')/100*.09*amp*np.stack([n((h2,w2),.9) for _ in range(3)],-1)*np.array([1,.5,1.3])
    if g('grain'): y = y+g('grain')/100*.10*amp*n((h2,w2), g('gs',12)/10*(1 if g('px') else max(.45,u)))[...,None]
    if g('pal'): lv = g('pal'); bay = np.array([[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]])/16-.47; y = np.round(y.clip(0,1)*(lv-1)+np.tile(bay,(h2//4+1,w2//4+1))[:h2,:w2,None])/(lv-1)
    if g('px'): iy, ix = (yy*k).astype(int).clip(0,h2-1), (xx*k).astype(int).clip(0,w2-1); y = y[iy,ix] if g('hard') else np.stack([mc(y[...,i], [yy*k,xx*k], order=1, mode='nearest') for i in range(3)],-1)
    if g('bleed'): k3 = to_lab(y.clip(0,1)); s = g('bleed')/100*16*u; k3[...,1:] = np.roll(gf(k3[...,1:],(1*u,s,0)), int(s*.8), 1); y = to_rgb(k3)
    if g('jit'): off = gf(rng.normal(size=H),2)*g('jit')/100*9*u; y = np.stack([mc(y[...,i], [yy, xx+off[:,None]], order=1, mode='nearest') for i in range(3)],-1)
    if g('scan'): y = y*(1-g('scan')/100*.30*((yy/(3.2*max(u,.35)))%2 < 1)[...,None])
    if g('dust'):
        d = np.zeros((H,W)); m = int(g('dust')*1.1); d[rng.integers(0,H,m), rng.integers(0,W,m)] = rng.uniform(.4,1,m); d = gf(d,.8*max(u,.5)); y = y+(d/(d.max()+1e-9))[...,None]*.7
    if g('scr'):
        for _ in range(int(g('scr')/14)+1): cx = rng.uniform(0,W); y = y+(.35*np.exp(-((xx-cx-3*u*np.sin(yy/H*4))/(1.1*max(u,.5)))**2))[...,None]
    if g('leak'):
        e = rng.choice([-1,1]); t = np.exp(-((nx-e*1.05)/.42)**2)*(.55+.45*np.sin(ny*2+rng.uniform(0,6))); y = 1-(1-y.clip(0,1))*(1-g('leak')/100*t[...,None]*np.array([1,.42,.10]))
    return y.clip(0,1)
