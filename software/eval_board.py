"""Jalankan seluruh set gambar uji di FPGA (KV260) dan cetak akurasi + confusion matrix.
Tujuan: membandingkan hasil FPGA (INT8) dengan model FP32 pada gambar yang PERSIS sama.

Siapkan: lenet.bit dan lenet.hwh (satu folder), test_board.py (di folder ini atau di software/), folder quant/, dan file data:
  x.npy        gambar uji, bentuk (N,32,32,3), tipe uint8, piksel 0..255, urutan kanal RGB
  y.npy        label benar, bentuk (N,), nilai 0..3 (urutan kelas sama dengan training: cat,deer,dog,horse)
  pred_fp32.npy  (opsional) prediksi FP32 untuk gambar yang sama, bentuk (N,), untuk dibandingkan

Pakai (root, venv PYNQ aktif):
  python3 eval_board.py --x x.npy --y y.npy --fp32 pred_fp32.npy
  Tambah --limit 300 untuk mencoba cepat dengan 300 gambar ACAK (data biasanya terurut per kelas,
  jadi N gambar pertama hanya berisi satu kelas dan tidak mewakili apa pun).
  # dari akar repo:  python3 software/eval_board.py --bit prebuilt/kv260/lenet.bit --quant quant --x x.npy --y y.npy --fp32 pred_fp32.npy
Hasil: akurasi FPGA, confusion matrix, kesesuaian dengan FP32, dan pred_fpga.npy.
"""
import argparse
import os
import sys
import time

import numpy as np

# Cari test_board.py: di folder skrip ini, di software/ di sebelahnya, atau di ../software/.
_here = os.path.dirname(os.path.abspath(__file__))
for _d in (_here, os.path.join(_here, "software"), os.path.join(_here, "..", "software")):
    if os.path.exists(os.path.join(_d, "test_board.py")):
        sys.path.insert(0, _d)
        break

from test_board import LeNet, BASE, SPAN, ID, PARAM, WEIGHT

NAMES = ["cat", "deer", "dog", "horse"]


def fast_load(self, offset, data):
    """Tulis ke MMIO sekaligus (sama dengan camera_fast.fast_load); kembali ke cara lama bila gagal."""
    words = np.frombuffer(data.tobytes(), "<u4")
    try:
        self.m.array[offset // 4: offset // 4 + len(words)] = words
    except AttributeError:
        for i, v in enumerate(words):
            self.m.write(offset + 4 * i, int(v))


def print_confusion(cm, names):
    w = max(len(n) for n in names) + 2
    print(" " * (w + 6) + "".join(f"{n:>{w}}" for n in names) + "   (kolom = prediksi)")
    for i, n in enumerate(names):
        print(f"benar {n:>{w}}" + "".join(f"{cm[i, j]:>{w}}" for j in range(len(names)))
              + f"   recall {cm[i, i] / max(cm[i].sum(), 1):.3f}")
    prec = [cm[j, j] / max(cm[:, j].sum(), 1) for j in range(len(names))]
    print("precision per kelas: " + ", ".join(f"{n} {p:.3f}" for n, p in zip(names, prec)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--x", default="x.npy")
    ap.add_argument("--y", default="y.npy")
    ap.add_argument("--fp32", default=None, help="prediksi FP32 (npy) untuk dibandingkan")
    ap.add_argument("--quant", default="quant")
    ap.add_argument("--bit", default="lenet.bit")
    ap.add_argument("--limit", type=int, default=0, help="pakai N gambar ACAK saja (0 = semua)")
    ap.add_argument("--seed", type=int, default=0, help="seed untuk sampel acak --limit")
    ap.add_argument("--out", default="pred_fpga.npy")
    a = ap.parse_args()

    x = np.load(a.x)
    y = np.load(a.y).astype(np.int64).reshape(-1)
    assert x.ndim == 4 and x.shape[1:] == (32, 32, 3), f"bentuk x harus (N,32,32,3), ini {x.shape}"
    assert x.dtype == np.uint8, f"x harus uint8 (0..255), ini {x.dtype}. Kalau 0..1, kalikan 255 lalu bulatkan."
    assert len(x) == len(y), "jumlah gambar dan label berbeda"
    pf = None
    if a.fp32:
        pf = np.load(a.fp32).astype(np.int64).reshape(-1)
        assert len(pf) == len(y), "jumlah prediksi FP32 berbeda dengan jumlah gambar"
    orig_idx = np.arange(len(x))
    if a.limit and a.limit < len(x):
        orig_idx = np.sort(np.random.default_rng(a.seed).choice(len(x), a.limit, replace=False))
        x, y = x[orig_idx], y[orig_idx]
        if pf is not None:
            pf = pf[orig_idx]
    print(f"{len(x)} gambar, rentang piksel {x.min()}..{x.max()}, jumlah per kelas {np.bincount(y, minlength=4).tolist()}")

    from pynq import Overlay, MMIO
    Overlay(a.bit)
    LeNet.load = fast_load
    dut = LeNet(MMIO(BASE, SPAN))
    assert dut.m.read(ID) == 0x4C4E5435, "ID salah, bitstream belum termuat"
    dut.load(WEIGHT, np.fromfile(f"{a.quant}/w.bin", np.uint8))
    dut.load(PARAM, np.fromfile(f"{a.quant}/p.bin", np.uint8))

    pred = np.zeros(len(x), dtype=np.int64)
    t = time.time()
    for i in range(len(x)):
        pred[i], _ = dut.infer(np.ascontiguousarray(x[i]))
    dt = time.time() - t
    np.save(a.out, pred)
    print(f"selesai: {dt:.1f} s ({dt / len(x) * 1e3:.2f} ms per gambar), prediksi disimpan di {a.out}\n")

    cm = np.zeros((4, 4), dtype=np.int64)
    for t_, p_ in zip(y, pred):
        cm[t_, p_] += 1
    print(f"AKURASI FPGA (INT8): {(pred == y).mean():.4f}  ({int((pred == y).sum())}/{len(y)})")
    print_confusion(cm, NAMES)

    if pf is not None:
        print(f"\nAKURASI FP32       : {(pf == y).mean():.4f}")
        print(f"FPGA sama dengan FP32 pada {(pf == pred).mean():.4f} gambar ({int((pf != pred).sum())} berbeda)")
        diff = np.where(pf != pred)[0]
        benar_fp32_salah_fpga = int(((pf == y) & (pred != y)).sum())
        benar_fpga_salah_fp32 = int(((pred == y) & (pf != y)).sum())
        print(f"  FP32 benar tetapi FPGA salah: {benar_fp32_salah_fpga}")
        print(f"  FPGA benar tetapi FP32 salah: {benar_fpga_salah_fp32}")
        if len(diff):
            print("  indeks gambar yang berbeda (nomor baris di x.npy, maks 20):", orig_idx[diff][:20].tolist())


if __name__ == "__main__":
    main()
