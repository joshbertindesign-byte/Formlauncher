import sys,math,json,collections
sys.path.insert(0,'.')
import dxf
def prims(fn):
    E=dxf.entities(dxf.read(fn)); P=[]
    for e in E:
        if e['t'] not in('LINE','ARC','CIRCLE','LWPOLYLINE'): continue
        if e['blk'] and e['blk'].startswith('*'): continue
        d=collections.defaultdict(list)
        for c,v in e['d']: d[c].append(v)
        f=lambda k,i=0: float(d[k][i])
        if e['t']=='LINE': P.append(('L',[(f(10),f(20)),(f(11),f(21))],e.get('layer')))
        elif e['t']=='ARC':
            cx,cy,r,a0,a1=f(10),f(20),f(40),f(50),f(51)
            if a1<=a0: a1+=360
            n=max(2,int((a1-a0)/4)+1)
            pts=[(cx+r*math.cos(math.radians(a0+(a1-a0)*k/n)),cy+r*math.sin(math.radians(a0+(a1-a0)*k/n))) for k in range(n+1)]
            P.append(('A',pts,e.get('layer')))
        elif e['t']=='CIRCLE':
            cx,cy,r=f(10),f(20),f(40); P.append(('C',[(cx+r*math.cos(t*math.pi/32),cy+r*math.sin(t*math.pi/32)) for t in range(65)],e.get('layer')))
        else:
            p,c=dxf.lw(e)
            if c: p=p+[p[0]]
            if len(p)>1: P.append(('P',p,e.get('layer')))
    return P
def loops(P,tol=None):
    xs=[p[0] for _,pts,_ in P for p in pts]; ys=[p[1] for _,pts,_ in P for p in pts]
    if not xs: return [],0
    size=max(max(xs)-min(xs),max(ys)-min(ys)); tol=tol or size*2e-4
    key=lambda p:(round(p[0]/tol),round(p[1]/tol))
    # snap: merge endpoints within tol using grid hash
    ends=collections.defaultdict(list)
    for i,(_,pts,_) in enumerate(P):
        for side in (0,1): ends[key(pts[0 if side==0 else -1])].append((i,side))
    def near(p):
        k=key(p); out=[]
        for dx in(-1,0,1):
            for dy in(-1,0,1): out+=ends.get((k[0]+dx,k[1]+dy),[])
        return out
    used=[False]*len(P); L=[]
    for s in range(len(P)):
        if used[s]: continue
        used[s]=True; chain=list(P[s][1]); ok=False
        while True:
            if math.hypot(chain[0][0]-chain[-1][0],chain[0][1]-chain[-1][1])<=tol*1.5 and len(chain)>3: ok=True;break
            tail=chain[-1]; nxt=None
            for i,side in near(tail):
                if used[i]: continue
                pts=P[i][1]; q=pts[0] if side==0 else pts[-1]
                if math.hypot(q[0]-tail[0],q[1]-tail[1])<=tol*1.5: nxt=(i,side);break
            if not nxt: break
            i,side=nxt; used[i]=True; pts=P[i][1]; chain+= (pts[1:] if side==0 else pts[::-1][1:])
        if ok: L.append(chain[:-1])
    return L,len(P)
if __name__=='__main__':
    fn=sys.argv[1]; P=prims(fn); L,n=loops(P)
    L.sort(key=lambda l:-dxf.area(l))
    print(fn.split('/')[-1],n,'prims',len(L),'loops')
    for l in L[:12]:
        xs=[p[0] for p in l];ys=[p[1] for p in l]
        print('  area %.4f n %d bbox %.3f %.3f %.3f %.3f'%(dxf.area(l),len(l),min(xs),min(ys),max(xs),max(ys)))
    if len(sys.argv)>2: json.dump({'loops':[[ [round(x,5),round(y,5)] for x,y in l] for l in L]},open(sys.argv[2],'w'))
