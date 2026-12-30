# Puts the "right through" wound into the programs: python3 make_through.py <depth_programs.h without it> <the new one>
# Needs llvm-mc with AMD's instructions. Every loop over the wounds gets the same few lines in three places, in registers
# that it writes again before it reads them; all jumps are set anew.
import re,subprocess,sys
src,out=sys.argv[1:3]
text=open(src).read()
CPU=['-arch=amdgcn','-mcpu=gfx1030','-mattr=+wavefrontsize32,-wavefrontsize64','-show-encoding']
def run(args,s):
    r=subprocess.run(['llvm-mc']+args+CPU,input=s,capture_output=True,text=True)
    res=[]
    for l in r.stdout.splitlines():
        if 'encoding: [' in l:
            a,b=re.split(r'[;/]+ encoding: \[',l);by=[int(x,16) for x in b.split(']')[0].split(',')]
            res.append((a.strip(),[int.from_bytes(bytes(by[i:i+4]),'little') for i in range(0,len(by),4)]))
    if 'error' in r.stderr or 'warning' in r.stderr: raise SystemExit(r.stderr[:800])
    return res
def dis(w): 
    d=run(['-disassemble'],'\n'.join(' '.join('0x%02x'%(x>>(8*i)&255) for i in range(4)) for x in w))
    assert [x for t,e in d for x in e]==w
    return d
def ops(t):
    p=t.split(None,1); a=[re.sub(r'^-|\s.*$','',x.strip()) for x in p[1].split(',')] if len(p)>1 else []
    return p[0],a
def regs_rw(t):
    o,a=ops(t); w={a[0]} if o.startswith('v_') and 'cmp' not in o else set(); r={x for x in a[1:] if x[:1]=='v'}
    if 'fmac' in o: r|=w
    if 'cmp' in o: r|={x for x in a if x[:1]=='v'}
    return r,w
report=[]
def patch(n,words,code_words,places,kill):
    d=dis(words); at=[];p=0
    for t,e in d: at.append(p);p+=len(e)
    ins={} # index -> asm lines put before the instruction of that index
    downs=[i for i,(t,e) in enumerate(d) if t.startswith('v_bfe_u32') and t.endswith(', 25, 2')]
    for i in downs:
        end=next(j for j in range(i,len(d)) if d[j][0].startswith('s_cbranch_execnz'))
        D,W=ops(d[i][0])[1][:2]
        m=next(j for j in range(i,i+4) if d[j][0].startswith('v_mul_f32_e32 %s, 0xbe5dddde, %s'%(D,D)))
        r=next(j for j in range(m,end) if d[j][0].startswith('v_rcp_f32') and d[j+1][0].startswith('v_rcp_f32'))
        depth=ops(d[r][0])[1][1]; reach=ops(d[r+1][0])[1][1]
        s=next(j for j in range(r,end) if all(d[j+k][0].startswith('v_sub_f32_e32 v') for k in range(3)))
        sub=[ops(d[s+k][0])[1] for k in range(3)]
        (dx,px,_),(dy,py,_),(dz,pz,_)=sub
        # registers that are written again before they are read, from the first place on
        seen=set();free=[]
        for j in range(m+1,end):
            rd,wr=regs_rw(d[j][0])
            seen|=rd
            for x in wr:
                if x not in seen and j>s+2 and x not in free: free.append(x)
            seen|=wr
        assert len(free)>=6,(n,i,free)
        M,R,A,C,K,V=free[:6]
        ins[m+1]=f'''v_bfe_u32 {M}, {W}, 25, 5
v_sub_nc_u32_e32 {M}, 28, {M}
v_ashrrev_i32_e32 {M}, 31, {M}
v_bfi_b32 {D}, {M}, 0, {D}'''
        ins[r]=f'''v_lshrrev_b32_e32 {R}, 30, {W}
v_cvt_f32_u32_e32 {R}, {R}
v_mul_f32_e32 {R}, 0x3c75c28f, {R}
v_add_f32_e32 {R}, 0x3d23d70a, {R}
v_add_f32_e32 {A}, 0x3d0f5c29, {R}
v_bfi_b32 {reach}, {M}, {A}, {reach}
v_mov_b32_e32 {A}, 0x3d4ccccd
v_bfi_b32 {depth}, {M}, {A}, {depth}'''
        # An oval, 0.74 as wide as it is tall, that leans to one side or the other. What lies just inside goes out to its edge
        # instead of away, or whole triangles that reach far out of it would leave gaps beside the hole.
        if kill: ins[s+3]=f'''v_bfe_u32 {V}, {W}, 25, 2
v_cvt_f32_u32_e32 {V}, {V}
v_add_f32_e32 {V}, 0xbfc00000, {V}
v_mul_f32_e32 {V}, 0x3eb851ec, {V}
v_fma_f32 {K}, {V}, {dz}, {dx}
v_mul_f32_e32 {C}, 0x3f3d70a4, {dz}
v_mul_f32_e32 {A}, {K}, {K}
v_fmac_f32_e32 {A}, {C}, {C}
v_max_f32_e32 {A}, 0x3089705f, {A}
v_rsq_f32_e32 {C}, {A}
v_mul_f32_e32 {A}, {A}, {C}
v_sub_f32_e32 {A}, {A}, {R}
v_add_f32_e32 {K}, 0x3ccccccd, {A}
v_ashrrev_i32_e32 {K}, 31, {K}
v_and_b32_e32 {K}, {K}, {M}
v_max_f32_e32 {V}, 0, {A}
v_mul_f32_e32 {V}, 0x42055555, {V}
v_sub_f32_e32 {V}, 1.0, {V}
v_max_f32_e32 {V}, 0, {V}
v_mul_f32_e32 {A}, {A}, {V}
v_mul_f32_e32 {A}, {A}, {C}
v_and_b32_e32 {A}, {A}, {M}
v_fma_f32 {px}, -{dx}, {A}, {px}
v_fma_f32 {pz}, -{dz}, {A}, {pz}
v_mov_b32_e32 {V}, 0x7fc00000
v_bfi_b32 {px}, {K}, {V}, {px}
v_bfi_b32 {py}, {K}, {V}, {py}
v_bfi_b32 {pz}, {K}, {V}, {pz}'''
        report.append((n,i,dict(word=W,down=D,depth=depth,reach=reach,pos=(px,py,pz),temps=free[:6])))
    new=[];where={} # old word offset -> new
    p=0;branch=[]
    for j,(t,e) in enumerate(d):
        if j in ins:
            body=run(['-assemble'],ins[j]+'\n'); assert len(body)==len(ins[j].splitlines())
            assert not any(a.startswith('s_') for a,_ in body)
            # a jump to here comes before what is put in
            where.setdefault(at[j],p)
            for a,x in body: new+=x;p+=len(x)
        where.setdefault(at[j],p)
        if (e[0]>>16)&0xFFFF in range(0xBF82,0xBF8A): branch.append((p,at[j],e[0]))
        new+=e;p+=len(e)
    base=code_words
    s16=lambda x:x-65536 if x>32767 else x
    for p,old,w in branch:
        goal=old+1+s16(w&0xFFFF)
        off=(where[goal] if 0<=goal<len(words) else goal)-(p+1) if goal>=0 else goal-(p+1)
        assert goal<len(words) and -32768<=off<=32767
        new[p]=(w&0xFFFF0000)|(off&0xFFFF)
    np=[]
    for a,k,was,now in places:
        w=now[k-1]; 
        now=list(now)
        for q in range(k):
            if now[q]>>16==0xBF82:
                goal=a//4+q+1+s16(now[q]&0xFFFF)-base
                assert 0<=goal<len(words),(n,hex(a))
                off=where[goal]+base-(a//4+q+1); assert off<=32767
                now[q]=0xBF820000|off
        np.append((a,k,was,now))
    return new,np
code={int(a):int(b) for a,b in re.findall(r'\}, (\d+), \d+, places_\d+, \d+, more_\d+, \d+\}',text) and
      [(m.group(2),m.group(1)) for m in re.finditer(r'\}, (\d+), \d+, places_(\d+),',text)]}
for n in range(21):
    mm=re.search(r'more_%d\[\] = \{(.*?)\};'%n,text,re.S); words=[int(x,16) for x in re.findall(r'0x[0-9A-Fa-f]+',mm.group(1))]
    pm=re.search(r'places_%d\[\] = \{(.*?)\n\};'%n,text,re.S)
    pl=[(int(a,16),int(k),[int(x,16) for x in w.split(',')],[int(x,16) for x in o.split(',')]) for a,k,w,o in re.findall(r'\{(0x\w+), (\d), \{([^}]*)\}, \{([^}]*)\}\}',pm.group(1))]
    new,np=patch(n,words,code[n]//4,pl,n<13)
    f=lambda x:', '.join('0x%08X'%v for v in x)
    lines=''.join('    '+', '.join('0x%08X'%v for v in new[i:i+12])+',\n' for i in range(0,len(new),12))
    text=text.replace(mm.group(0),'more_%d[] = {\n%s};'%(n,lines))
    text=text.replace(pm.group(0),'places_%d[] = {\n%s\n};'%(n,'\n'.join('    {0x%X, %d, {%s}, {%s}},'%(a,k,f(w),f(o)) for a,k,w,o in np)))
    text=re.sub(r'(places_%d, \d+, more_%d, )%d\}'%(n,n,len(words)),r'\g<1>%d}'%len(new),text)
open(out,'w').write(text)
for r in report[:3]+report[-2:]: print(r)
print(len(report))
