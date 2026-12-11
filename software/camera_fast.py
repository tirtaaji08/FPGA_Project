"""Pembantu untuk mempercepat demo kamera di KV260. Letakkan satu folder dengan live_camera.py.

Isi:
  open_camera()      buka kamera dengan format, resolusi, dan fps yang diminta (bukan tebakan driver)
  describe()         cetak format/resolusi/fps yang BENAR-BENAR dipakai kamera
  LatestFrame        membaca kamera di thread terpisah, selalu menyimpan frame terbaru
  preprocess_fast()  hasil identik dengan preprocess() lama, tapi crop dan resize dulu, baru tukar kanal
  fast_load()        tulis data ke MMIO sekaligus (menggantikan LeNet.load yang menulis 1 kata per loop)
"""
import threading
import time

import cv2
import numpy as np


def open_camera(index=0, width=640, height=480, fps=30, fourcc="MJPG"):
    """fourcc: "MJPG" (terkompresi, hemat bandwidth USB) atau "YUYV" (mentah). Coba keduanya."""
    cap = cv2.VideoCapture(index, cv2.CAP_V4L2)
    if fourcc:
        cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*fourcc))
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
    cap.set(cv2.CAP_PROP_FPS, fps)
    cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    return cap


def describe(cap):
    code = int(cap.get(cv2.CAP_PROP_FOURCC))
    fourcc = "".join(chr((code >> (8 * i)) & 0xFF) for i in range(4))
    return (f"kamera: {int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))}x"
            f"{int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))}, "
            f"{cap.get(cv2.CAP_PROP_FPS):.0f} fps, format {fourcc}")


class LatestFrame:
    """Thread pembaca kamera. get() mengembalikan frame terbaru yang belum pernah diambil."""

    def __init__(self, cap):
        self.cap = cap
        self.lock = threading.Lock()
        self.frame = None
        self.idx = 0
        self.running = True
        self.thread = threading.Thread(target=self._loop, daemon=True)
        self.thread.start()

    def _loop(self):
        while self.running:
            ok, f = self.cap.read()
            if ok:
                with self.lock:
                    self.frame, self.idx = f, self.idx + 1

    def get(self, last_idx=-1, timeout=1.0):
        t0 = time.time()
        while True:
            with self.lock:
                f, i = self.frame, self.idx
            if f is not None and i != last_idx:
                return f, i
            if time.time() - t0 > timeout:
                return None, last_idx
            time.sleep(0.001)

    def stop(self):
        self.running = False
        self.thread.join(timeout=1.0)


def preprocess_fast(frame_bgr, zoom=1.0):
    """Frame BGR -> (32,32,3) uint8 RGB. Hasil identik dengan preprocess() di live_camera.py.
    Urutan dibalik: crop, resize ke 32x32, baru tukar B dan R (hanya 3.072 byte, bukan seluruh frame)."""
    h, w = frame_bgr.shape[:2]
    s = int(min(h, w) / max(zoom, 1.0))
    y0, x0 = (h - s) // 2, (w - s) // 2
    small = cv2.resize(frame_bgr[y0:y0 + s, x0:x0 + s], (32, 32), interpolation=cv2.INTER_AREA)
    return np.ascontiguousarray(small[:, :, ::-1])


def fast_load(self, offset, data):
    """Pengganti LeNet.load: tulis semua kata 32-bit lewat satu salinan numpy ke MMIO.
    Pasang dengan:  LeNet.load = fast_load   (setelah import LeNet, sebelum dipakai)."""
    words = np.frombuffer(data.tobytes(), "<u4")
    start = offset // 4
    self.m.array[start:start + len(words)] = words
