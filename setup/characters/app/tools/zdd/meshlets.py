"""Print meshlet records beside what can be computed from their triangles, to find what each field holds."""
import json, os, struct, sys, math
sys.path.insert(0, os.path.dirname(__file__))
from zdd import Res, Geometry, meshlet_records, decode_positions

path, virt = sys.argv[1], int(sys.argv[2])
r = Res(open(path, "rb").read(), virt)
dr, ms = r.drawables()[0]
m = ms[0]
gm = Geometry(r, r.v(r.v(m + 8)))
md = gm.md
print("buffer header", struct.unpack_from("<HHII", r.d, md), "units", r.u32(gm.ml + 8), "unit", r.u16(gm.ml + 0xC) & 0xFFF, "mo fields", r.d[gm.mo:gm.mo + 0x20].hex())
recs = meshlet_records(r, gm)
kind, fields, (o, sc, order) = decode_positions(r, gm)
axes = {0: (2, 1, 0), 1: (2, 0, 1), 2: (0, 1, 2)}[order]
pts = []
for f in fields:
    v = [f[k] * sc[k] + o[k] for k in range(3)]
    p = [0.0] * 3
    for k in range(3): p[axes[k]] = v[k]
    pts.append(p)
tris_at = md + 12 + 16 * gm.nmeshlets
refs_at = tris_at + 4 * gm.ntris
for k, rec in enumerate(recs[:12]):
    v0, t0 = rec[2], rec[3]
    v1, t1 = (recs[k + 1][2], recs[k + 1][3]) if k + 1 < len(recs) else (gm.nrefs, gm.ntris)
    refs = [r.u16(refs_at + 2 * i) for i in range(v0, v1)]
    tw = [r.u32(tris_at + 4 * t) for t in range(t0, t1)]
    hi = sorted(set(w >> 21 for w in tw))
    P = [pts[i] for i in refs]
    lo = [min(p[a] for p in P) for a in range(3)]; up = [max(p[a] for p in P) for a in range(3)]
    print(f"{k:2} {rec}  verts {len(refs)} tris {len(tw)} top bits {hi[:4]} a=0x{rec[0]:04x} b=0x{rec[1]:04x} c=0x{rec[4]:08x} d=0x{rec[5]:04x} e=0x{rec[6]:04x} box {[round(x,3) for x in lo]}..{[round(x,3) for x in up]}")
print("positions range", [round(min(p[a] for p in pts), 3) for a in range(3)], [round(max(p[a] for p in pts), 3) for a in range(3)])
