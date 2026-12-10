import sys,math,collections
def read(fn):
    L=open(fn,encoding='latin1',errors='replace').read().split('\n')
    pairs=[(int(L[i].strip()),L[i+1].strip()) for i in range(0,len(L)-1,2) if L[i].strip().lstrip('-').isdigit()]
    return pairs
def entities(pairs):
    # returns list of dict(type, layer, data pairs) from ENTITIES and BLOCKS
    out=[];i=0;sec=None;blk=None
    n=len(pairs)
    while i<n:
        c,v=pairs[i]
        if c==0 and v=='SECTION': sec=pairs[i+1][1]
        if c==0 and v=='ENDSEC': sec=None
        if sec in('ENTITIES','BLOCKS') and c==0 and v not in('SECTION','ENDSEC','ENDBLK'):
            j=i+1
            while j<n and pairs[j][0]!=0: j+=1
            e={'t':v,'d':pairs[i+1:j],'blk':blk if sec=='BLOCKS' else None}
            if v=='BLOCK': blk=dict(e['d']).get(2)
            for cc,vv in e['d']:
                if cc==8: e['layer']=vv;break
            out.append(e); i=j; continue
        i+=1
    return out
def area(p):
    return abs(sum(p[i][0]*p[(i+1)%len(p)][1]-p[(i+1)%len(p)][0]*p[i][1] for i in range(len(p))))/2
def lw(e):
    pts=[];closed=False;cur=[None,None]
    for c,v in e['d']:
        if c==70: closed=bool(int(v)&1)
        if c==10: cur=[float(v),None]
        if c==20 and cur[0] is not None: pts.append((cur[0],float(v))); cur=[None,None]
    return pts,closed
if __name__=='__main__':
    for fn in sys.argv[1:]:
        E=entities(read(fn)); t=collections.Counter(e['t'] for e in E)
        print('==',fn.split('/')[-1],dict(t))
        lay=collections.Counter(e.get('layer') for e in E if e['t'] in('LWPOLYLINE','LINE','ARC','CIRCLE','POLYLINE','SPLINE'))
        print(' layers',dict(lay))
        cl=[]
        for e in E:
            if e['t']=='LWPOLYLINE':
                p,c=lw(e)
                if len(p)>2: cl.append((area(p),len(p),c,e.get('layer'),e['blk']))
        cl.sort(reverse=True)
        for a in cl[:6]: print('  lwpoly area %.3f n %d closed %s layer %s blk %s'%a)
