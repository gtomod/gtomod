# Keeps a top closed around a hole: python3 make_kept.py <depth_programs.h without it> <the new one>
# Needs llvm-mc with AMD's instructions. Two more bits of the header, for the 13 programs that draw people:
#   20  the clothes hang as the game has them, near a wound too, instead of following the bones there
#   21  what lies under clothes (the game marks those meshes) goes 2.6 cm wider than the clothes. Their points are up to 3 cm
#       apart, so without that skin shows beside a hole. A belly has had that from the start (kUnder in Enhanced Gore 1.2, MIT).
# With both of them 0 every program does what it did.
import re,subprocess,sys
src,out=sys.argv[1:3]
text=open(src).read()
CPU=['-arch=amdgcn','-mcpu=gfx1030','-mattr=+wavefrontsize32,-wavefrontsize64','-show-encoding']
def run(args,s):
    r=subprocess.run(['llvm-mc']+args+CPU,input=s,capture_output=True,text=True)
    if 'error' in r.stderr or 'warning' in r.stderr: raise SystemExit(r.stderr[:800])
    res=[]
    for l in r.stdout.splitlines():
        if 'encoding: [' in l:
            a,b=re.split(r'[;/]+ encoding: \[',l);by=[int(x,16) for x in b.split(']')[0].split(',')]
            res.append((a.strip(),[int.from_bytes(bytes(by[i:i+4]),'little') for i in range(0,len(by),4)]))
    return res
s16=lambda x:x-65536 if x>32767 else x
seen=[]
for n,base in [(int(b),int(a)//4) for a,b in re.findall(r'\}, (\d+), \d+, places_(\d+),',text)][:13]:
    mm=re.search(r'more_%d\[\] = \{(.*?)\};'%n,text,re.S); words=[int(x,16) for x in re.findall(r'0x[0-9A-Fa-f]+',mm.group(1))]
    pm=re.search(r'places_%d\[\] = \{(.*?)\n\};'%n,text,re.S)
    places=[(int(a,16),int(k),[int(x,16) for x in w.split(',')],[int(x,16) for x in o.split(',')]) for a,k,w,o in re.findall(r'\{(0x\w+), (\d), \{([^}]*)\}, \{([^}]*)\}\}',pm.group(1))]
    d=run(['-disassemble'],'\n'.join(' '.join('0x%02x'%(x>>(8*i)&255) for i in range(4)) for x in words))
    assert [x for t,e in d for x in e]==words
    T=[t for t,e in d]; ins={} # index -> what goes in before it
    marks=[re.search(r', 0x80[0-9a-f]+, (v\d+)|, 0x[0-9a-f]+, (v\d+)',t) for t in T if re.fullmatch(r'v_and_b32_e32 v\d+, 0x[0-9a-f]+, v\d+',t) and int(t.split(', ')[1],16)==(1<<6+n|1<<19)]
    H={m.group(1) or m.group(2) for m in marks}; assert len(H)==1; H=H.pop()
    kept=wider=0
    for i,t in enumerate(T):
        m=re.fullmatch(r'v_fma_f32 (v\d+), -(v\d+), \1, \1',t)
        if m and any(re.fullmatch(r'v_lshrrev_b32_e32 '+m.group(1)+', 31, '+H,x) for x in T[max(0,i-240):i]):
            F=m.group(2); V=re.match(r'v_\w+ (v\d+), ',T[i+1]).group(1); assert V!=F and V not in T[i+1].split(None,1)[1].split(', ')[1:]
            ins[i]=f'v_bfe_i32 {V}, {H}, 20, 1\nv_bfi_b32 {F}, {V}, 0, {F}'; kept+=1
        m=re.fullmatch(r'v_add_f32_e32 (v\d+), 0x3d23d70a, \1',t)
        if m:
            R=m.group(1); A=re.fullmatch(r'v_add_f32_e32 (v\d+), 0x3d0f5c29, '+R,T[i+1]).group(1)
            f=next(x for x in reversed(T[:i]) if '0x3cd4fdf4' in x)
            flag=re.fullmatch(r'v_fmac_f32_e32 v\d+, 0x3cd4fdf4, (v\d+)',f); assert flag or re.fullmatch(r'v_add_f32_e32 (v\d+), 0x3cd4fdf4, \1',f)
            ins[i+1]=f'v_bfe_u32 {A}, {H}, 21, 1\nv_cvt_f32_u32_e32 {A}, {A}\n'+(f'v_mul_f32_e32 {A}, 0x3cd4fdf4, {A}\nv_fmac_f32_e32 {R}, {A}, {flag.group(1)}' if flag else f'v_fmac_f32_e32 {R}, 0x3cd4fdf4, {A}'); wider+=1
    assert kept==wider and kept in (4,20),(n,kept,wider)
    begins=[0]*kept
    seen.append((n,len(begins)))
    new=[];where={};old=0;jumps=[]
    for j,(t,e) in enumerate(d):
        if j in ins:
            put=run(['-assemble'],ins[j]+'\n'); assert len(put)==len(ins[j].splitlines())
            new+=[x for _,w in put for x in w]
        where[old]=len(new)
        if (e[0]>>16)&0xFFFF in range(0xBF82,0xBF8A): jumps.append((len(new),old,e[0]))
        new+=e; old+=len(e)
    for p,at,w in jumps:
        goal=at+1+s16(w&0xFFFF); assert goal<len(words)
        off=(where[goal] if goal>=0 else goal)-(p+1); assert -32768<=off<=32767
        new[p]=(w&0xFFFF0000)|(off&0xFFFF)
    now=[]
    for a,k,was,o in places:
        o=list(o)
        for q in range(k):
            if o[q]>>16==0xBF82:
                goal=a//4+q+1+s16(o[q]&0xFFFF)-base; assert 0<=goal<len(words),(n,hex(a))
                off=where[goal]+base-(a//4+q+1); assert off<=32767
                o[q]=0xBF820000|off
        now.append((a,k,was,o))
    f=lambda x:', '.join('0x%08X'%v for v in x)
    text=text.replace(mm.group(0),'more_%d[] = {\n%s};'%(n,''.join('    '+f(new[i:i+12])+',\n' for i in range(0,len(new),12))))
    text=text.replace(pm.group(0),'places_%d[] = {\n%s\n};'%(n,'\n'.join('    {0x%X, %d, {%s}, {%s}},'%(a,k,f(w),f(o)) for a,k,w,o in now)))
    text=re.sub(r'(places_%d, \d+, more_%d, )%d\}'%(n,n,len(words)),r'\g<1>%d}'%len(new),text)
open(out,'w').write(text)
print(seen)
