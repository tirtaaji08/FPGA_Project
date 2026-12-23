"""Kemas ulang hasil kuantisasi untuk RTL V2 (tanpa melatih atau mengkuantisasi ulang).
Pakai:  python export_v2.py <folder_quant_V1> <folder_quant_V2> [--lanes 30]
Masukan : golden_params.npz dan vec_*.hex dari script PTQ.
Keluaran: w.bin / w.hex  bobot lane-major, byte ke-(lane*4096 + t)
          p.bin / p.hex  entri ke-(pass*lanes + lane), format record sama dengan V1
          salinan golden_params.npz dan vec_*.hex (angka golden tidak berubah)."""
import argparse, glob, os, shutil
import numpy as np

STRIDE, P_DEPTH = 4096, 320
LAYERS = (0, 2, 5, 6, 7)          # indeks layer berbobot di script PTQ
SHAPES = ((5, 5, 3, 30), (3, 3, 30, 13), (468, 120), (120, 86), (86, 4))   # topologi tetap di RTL

def pack(z, lanes):
    parts = [[] for _ in range(lanes)]
    bias, m0, sh = [], [], []
    for k, shape in zip(LAYERS, SHAPES):
        Wq = z[f"L{k}_Wq"]
        assert Wq.shape == shape, f"layer {k}: bentuk {Wq.shape}, RTL mengharapkan {shape}"
        cout = shape[-1]
        wmat = Wq.reshape(-1, cout).T.astype(np.int8)                # (cout, R)
        bq = z[f"L{k}_bq"]
        mk = z[f"L{k}_M0"] if f"L{k}_M0" in z else np.zeros(cout, np.int64)
        sk = z[f"L{k}_shift"] if f"L{k}_shift" in z else np.ones(cout, np.int64)
        for first in range(0, cout, lanes):
            for l in range(lanes):
                c = first + l
                ok = c < cout
                parts[l].append(wmat[c] if ok else np.zeros(wmat.shape[1], np.int8))
                bias.append(bq[c] if ok else 0)
                m0.append(mk[c] if ok else 0)
                sh.append(sk[c] if ok else 1)
    used = np.stack([np.concatenate(p) for p in parts])              # (lanes, T)
    T = used.shape[1]
    assert T <= STRIDE, f"{T} byte per lane > {STRIDE}: pakai lanes lebih besar"
    assert len(bias) <= P_DEPTH, f"{len(bias)} entri parameter > {P_DEPTH}"
    W = np.zeros((lanes, STRIDE), np.int8); W[:, :T] = used
    return W, np.array(bias), np.array(m0), np.array(sh), T

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst")
    ap.add_argument("--lanes", type=int, default=30)
    a = ap.parse_args()
    assert os.path.abspath(a.src) != os.path.abspath(a.dst), "folder tujuan harus berbeda"
    z = np.load(f"{a.src}/golden_params.npz")
    W, B, M, S, T = pack(z, a.lanes)
    os.makedirs(a.dst, exist_ok=True)

    W.tofile(f"{a.dst}/w.bin")
    with open(f"{a.dst}/w.hex", "w") as f:
        f.write("".join(f"{v:02x}\n" for v in W.astype(np.uint8).ravel()))
    rec = np.zeros(B.size, dtype=[('b', '<i4'), ('m', '<u2'), ('s', 'u1'), ('pad', 'u1')])
    rec['b'], rec['m'], rec['s'] = B, M, S
    rec.tofile(f"{a.dst}/p.bin")
    with open(f"{a.dst}/p.hex", "w") as f:
        f.write("".join(f"{(int(b) & 0xFFFFFFFF) | (int(m) << 32) | (int(s) << 48):016x}\n"
                        for b, m, s in zip(B, M, S)))

    for p in [f"{a.src}/golden_params.npz", *glob.glob(f"{a.src}/vec_*.hex")]:
        shutil.copy(p, a.dst)
    print(f"LANES={a.lanes}: {T} byte/lane terpakai (maks {STRIDE}), {B.size} entri parameter -> {a.dst}")

if __name__ == "__main__":
    main()
