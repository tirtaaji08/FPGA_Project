"""Vektor uji dengan bobot ACAK, memakai fungsi asli dari script kuantisasi.
Pakai: python gen_dummy.py <script_kuantisasi.py> <folder_output> [--extreme]"""
import ast, sys, os, math
import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

src = open(sys.argv[1]).read(); out = sys.argv[2]; extreme = '--extreme' in sys.argv
want = {'im2col','conv_valid','maxpool2','quantize_multiplier','requant','int_forward',
        'dump','write_words','pack_lanes'}
tree = ast.parse(src)
tree.body = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in want]
g = dict(np=np, math=math, sliding_window_view=sliding_window_view, M_BITS=16, SHIFT_MAX=40)
exec(compile(tree, 'quant', 'exec'), g)

rng = np.random.RandomState(1); K = 3
x = rng.randint(0, 256, (K, 32, 32, 3)).astype(np.uint8)
if extreme: x[0] = 255; x[1] = 0
shapes = [('conv',(5,5,3,30)), ('pool',None), ('conv',(3,3,30,13)), ('pool',None), ('flatten',None),
          ('dense',(468,120)), ('dense',(120,86)), ('dense',(86,4))]
ql, a = [], x.astype(np.int64)
for k, (t, s) in enumerate(shapes):
    if s is None:
        q = dict(type=t)
    else:
        cout = s[-1]; R = int(np.prod(s[:-1])); last = k == 7
        Wq = rng.randint(-127, 128, s).astype(np.int8)
        if extreme: Wq[..., 0] = 127; Wq[..., 1] = -127
        lim = (1 << 24) - 1 - 255 * 127 * R
        bq = rng.randint(-2000, 2000, cout).astype(np.int64)
        if extreme: bq[0] = lim; bq[1] = -lim
        q = dict(type=t, Wq=Wq, bq=bq, last=last)
        if not last:
            acc = (g['conv_valid'](a.astype(float), Wq.astype(float)) if t == 'conv'
                   else a.astype(float) @ Wq.astype(float)) + bq
            top = max(np.percentile(np.abs(acc), 98), 1.0)
            ms = [g['quantize_multiplier'](255 / top * rng.uniform(0.6, 1.4)) for _ in range(cout)]
            q['M0'] = np.array([m for m, _ in ms]); q['shift'] = np.array([s for _, s in ms])
    ql.append(q)
    tr = {}; a = g['int_forward'](a, [q], tr)

os.makedirs(out, exist_ok=True)
W, B, M, S, _ = g['pack_lanes'](ql, 16)
g['write_words'](f"{out}/w.hex", [int.from_bytes(r.astype(np.uint8).tobytes(), 'little') for r in W], 32)
g['write_words'](f"{out}/p.hex", [(int(b) & 0xFFFFFFFF) | ((int(m) & 0xFFFF) << 32) | ((int(s) & 0xFF) << 48)
                                  for b, m, s in zip(B.ravel(), M.ravel(), S.ravel())], 16)
tr = {}; logits = g['int_forward'](x, ql, tr)
g['dump'](f"{out}/vec_input.hex", x, 8)
for k, q in enumerate(ql): g['dump'](f"{out}/vec_L{k}_{q['type']}.hex", tr[k], 32 if q.get('last') else 8)
g['dump'](f"{out}/vec_pred.hex", logits.argmax(1), 8)
for k in (1, 3, 5, 6):
    print(f"L{k}: nol {np.mean(tr[k]==0):.2f}, 255 {np.mean(tr[k]==255):.3f}")
print("logits", logits.tolist())
