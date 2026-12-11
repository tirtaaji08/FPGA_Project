"""Uji kecepatan kamera lewat OpenCV (tanpa FPGA, tanpa LeNet).
Tujuan: tahu apakah OpenCV bisa mendapat ~26-28 fps seperti v4l2-ctl, dan apakah jumlah buffer (BUFFERSIZE) penyebabnya.

Pakai (di KV260, hentikan program lain yang memakai kamera dulu):
  python3 test_cv_fps.py            # kamera /dev/video0
  python3 test_cv_fps.py --cam 1    # kamera lain
Hasilnya satu tabel. Kirim seluruh tabel itu.
"""
import argparse
import time

import cv2


def info(cap):
    code = int(cap.get(cv2.CAP_PROP_FOURCC))
    fourcc = "".join(chr((code >> (8 * i)) & 0xFF) for i in range(4))
    fourcc = fourcc if fourcc.isprintable() and code else "?"
    return (f"{int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))}x{int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))}"
            f" {cap.get(cv2.CAP_PROP_FPS):.0f}fps {fourcc}")


def rate(fn, n=60, warm=10):
    for _ in range(warm):
        fn()
    t = time.perf_counter()
    for _ in range(n):
        fn()
    return n / (time.perf_counter() - t)


def open_cfg(index, fourcc, w, h, fps, order, buf=None):
    cap = cv2.VideoCapture(index, cv2.CAP_V4L2)
    if not cap.isOpened():
        return None
    for step in order:
        if step == "fourcc" and fourcc:
            cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*fourcc))
        elif step == "size" and w:
            cap.set(cv2.CAP_PROP_FRAME_WIDTH, w)
            cap.set(cv2.CAP_PROP_FRAME_HEIGHT, h)
        elif step == "fps" and fps:
            cap.set(cv2.CAP_PROP_FPS, fps)
    if buf is not None:
        cap.set(cv2.CAP_PROP_BUFFERSIZE, buf)
    return cap


CONFIGS = [
    # nama, fourcc, w, h, fps, urutan set, jumlah buffer (None = bawaan OpenCV)
    ("A. bawaan, buffer bawaan",               None,   0,   0,  0, [],                          None),
    ("B. bawaan, BUFFERSIZE=1 (cara lama)",    None,   0,   0,  0, [],                          1),
    ("C. MJPG 640x480, buffer bawaan",         "MJPG", 640, 480, 30, ["fourcc", "size", "fps"], None),
    ("D. MJPG 640x480, BUFFERSIZE=1",          "MJPG", 640, 480, 30, ["fourcc", "size", "fps"], 1),
    ("E. MJPG 640x480, BUFFERSIZE=4",          "MJPG", 640, 480, 30, ["fourcc", "size", "fps"], 4),
    ("F. YUYV 640x480, buffer bawaan",         "YUYV", 640, 480, 30, ["fourcc", "size", "fps"], None),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cam", type=int, default=0)
    ap.add_argument("--n", type=int, default=60, help="jumlah frame yang diukur per cara")
    a = ap.parse_args()

    print(f"{'cara membuka':42} {'dilaporkan OpenCV':24} {'grab fps':>9} {'read fps':>9}")
    for name, fourcc, w, h, fps, order, buf in CONFIGS:
        cap = open_cfg(a.cam, fourcc, w, h, fps, order, buf)
        if cap is None:
            print(f"{name:42} kamera {a.cam} tidak bisa dibuka (program lain masih memakainya?)")
            continue
        try:
            reported = info(cap)
            g = rate(cap.grab, a.n)      # hanya ambil buffer dari kamera, tanpa decode/konversi
            cap.release()
            cap = open_cfg(a.cam, fourcc, w, h, fps, order, buf)
            r = rate(cap.read, a.n)      # ambil + decode + konversi ke BGR (yang dipakai skrip)
            print(f"{name:42} {reported:24} {g:9.1f} {r:9.1f}")
        finally:
            if cap is not None:
                cap.release()
        time.sleep(0.5)


if __name__ == "__main__":
    main()
