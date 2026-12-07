"""Golden model INT8 (numpy) dari golden_params.npz hasil script kuantisasi. Identik dengan int_forward."""
import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

def _conv(x, W):
    kh, kw, cin, cout = W.shape
    w = sliding_window_view(x, (kh, kw), axis=(1, 2))
    n, ho, wo = w.shape[:3]
    cols = w.transpose(0, 1, 2, 4, 5, 3).reshape(n, ho, wo, -1)
    return cols @ W.reshape(kh * kw * cin, cout).astype(np.float64)

def _pool(x):
    n, h, w, c = x.shape; h2, w2 = h // 2, w // 2
    return x[:, :2*h2, :2*w2].reshape(n, h2, 2, w2, 2, c).max(axis=(2, 4))

def _requant(acc, m0, sh):
    return np.clip((acc * m0 + (np.int64(1) << (sh - 1))) >> sh, 0, 255)

class Golden:
    # urutan layer sama dengan script kuantisasi: conv, pool, conv, pool, flatten, dense x3
    TYPES = ['conv', 'pool', 'conv', 'pool', 'flatten', 'dense', 'dense', 'dense']
    def __init__(self, path):
        z = np.load(path)
        self.q = {k: {n: z[f"L{k}_{n}"] for n in ('Wq', 'bq', 'M0', 'shift') if f"L{k}_{n}" in z}
                  for k in range(8)}
    def __call__(self, img_u8):                       # (32,32,3) uint8 -> 4 logit int
        x = img_u8[None].astype(np.float64)
        for k, t in enumerate(self.TYPES):
            if t in ('conv', 'dense'):
                q = self.q[k]; Wf = q['Wq'].astype(np.float64)
                acc = (_conv(x, Wf) if t == 'conv' else x @ Wf).astype(np.int64) + q['bq']
                x = acc if 'M0' not in q else _requant(acc, q['M0'], q['shift']).astype(np.float64)
            elif t == 'pool': x = _pool(x)
            else: x = x.reshape(len(x), -1)
        return x.astype(np.int64)[0].tolist()
