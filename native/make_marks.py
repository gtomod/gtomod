# Lets the scripts say in which program nothing is taken away for a hole: python3 make_marks.py <depth_programs.h without it> <the new one>
# Needs llvm-mc with AMD's instructions. A point that is taken away is no number. Some programs hand on their points as whole
# numbers, and make the far corner of the body's box of it. Bits 6 to 19 of the header, which nobody else uses: 6 to 18 are the first
# 13 programs, 19 all of them. With all of them 0 every program does what it did.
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
    h=next(i for i,t in enumerate(T) if re.fullmatch(r'v_mov_b32_e32 v\d+, s105',t)); H=T[h].split()[1][:-1]
    begins=[i for i,t in enumerate(T) if t.startswith('s_cbranch_execz')]; ends=[i for i,t in enumerate(T) if t.startswith('s_cbranch_execnz')]
    assert len(begins)==len(ends) and len(begins) in (4,20)
    for a,b in zip(begins,ends):
        assert any(re.fullmatch(r'v_lshrrev_b32_e32 v\d+, 1, '+H,t) for t in T[a:b])
        m=next(i for i in range(a,b) if T[i].endswith(', 0x7fc00000')); V=T[m].split()[1][:-1]
        A=re.fullmatch(r'v_and_b32_e32 (v\d+), \1, v\d+',T[m-3]).group(1); K=re.match(r'v_bfi_b32 v\d+, (v\d+), '+V+',',T[m+1]).group(1)
        assert all(t.startswith('v_fma_f32') for t in T[m-2:m])
        ins[m-2]=f'v_and_b32_e32 {V}, {hex(1<<6+n|1<<19)}, {H}\nv_min_u32_e32 {V}, 1, {V}\nv_sub_nc_u32_e32 {V}, 0, {V}\nv_bfi_b32 {A}, {V}, 0, {A}\nv_bfi_b32 {K}, {V}, 0, {K}'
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
