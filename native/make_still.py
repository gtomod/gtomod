# Lets the clothes follow the bones on one with wounds too: python3 make_still.py <depth_programs.h without it> <the new one>
# Needs llvm-mc with AMD's instructions. How much of the cloth counts began at 1 in every loop over the wounds, whatever the
# header said. Now it begins at 0 when the header's highest bit is set. All jumps are set anew.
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
count=0
for n,base in [(int(b),int(a)//4) for a,b in re.findall(r'\}, (\d+), \d+, places_(\d+),',text)]:
    mm=re.search(r'more_%d\[\] = \{(.*?)\};'%n,text,re.S); words=[int(x,16) for x in re.findall(r'0x[0-9A-Fa-f]+',mm.group(1))]
    pm=re.search(r'places_%d\[\] = \{(.*?)\n\};'%n,text,re.S)
    places=[(int(a,16),int(k),[int(x,16) for x in w.split(',')],[int(x,16) for x in o.split(',')]) for a,k,w,o in re.findall(r'\{(0x\w+), (\d), \{([^}]*)\}, \{([^}]*)\}\}',pm.group(1))]
    d=run(['-disassemble'],'\n'.join(' '.join('0x%02x'%(x>>(8*i)&255) for i in range(4)) for x in words))
    assert [x for t,e in d for x in e]==words
    new=[];where={};old=0;jumps=[]
    for j,(t,e) in enumerate(d):
        where[old]=len(new)
        a=re.fullmatch(r'v_mov_b32_e32 (v\d+), 1\.0',t); b=j+1<len(d) and re.fullmatch(r'v_lshrrev_b32_e32 v\d+, 1, (v\d+)',d[j+1][0])
        if a and b:
            C,H=a.group(1),b.group(1)
            put=run(['-assemble'],f'v_lshrrev_b32_e32 {C}, 31, {H}\nv_cvt_f32_u32_e32 {C}, {C}\nv_sub_f32_e32 {C}, 1.0, {C}\n')
            assert len(put)==3; new+=[x for _,w in put for x in w]; count+=1
        else:
            if (e[0]>>16)&0xFFFF in range(0xBF82,0xBF8A): jumps.append((len(new),old,e[0]))
            new+=e
        old+=len(e)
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
print(count,'loops')
