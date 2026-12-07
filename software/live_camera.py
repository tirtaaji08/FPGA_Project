"""Demo kamera langsung di KV260 (PYNQ + webcam USB / V4L2).
Letakkan satu folder dengan lenet.bit, lenet.hwh, test_board.py, golden_np.py, folder quant/.
Pakai (root, venv PYNQ aktif):
  python3 live_camera.py --quant quant --classes kucing,anjing,mobil,pesawat
Opsi: --cam 0  --golden (bandingkan tiap frame dengan numpy)  --show (jendela, perlu layar)  --save-crops"""
import argparse, os, sys, time
from collections import Counter, deque
import numpy as np
import cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_board import LeNet, BASE, SPAN, ID, STATUS, PARAM, WEIGHT

def preprocess(frame_bgr, zoom=1.0):
    """Frame BGR -> (32,32,3) uint8 RGB. Crop persegi di tengah, area-resize (seperti downscale dataset)."""
    h, w = frame_bgr.shape[:2]
    s = int(min(h, w) / max(zoom, 1.0))
    y0, x0 = (h - s) // 2, (w - s) // 2
    crop = frame_bgr[y0:y0 + s, x0:x0 + s]
    small = cv2.resize(crop, (32, 32), interpolation=cv2.INTER_AREA)
    return np.ascontiguousarray(cv2.cvtColor(small, cv2.COLOR_BGR2RGB), dtype=np.uint8)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quant", default="quant")
    ap.add_argument("--bit", default="lenet.bit")
    ap.add_argument("--cam", type=int, default=0)
    ap.add_argument("--classes", default="cat,deer,dog,horse", help="4 nama kelas, urutan sama dengan label training")
    ap.add_argument("--smooth", type=int, default=5, help="voting mayoritas atas N frame terakhir")
    ap.add_argument("--zoom", type=float, default=1.0, help=">1 memperkecil area crop (objek lebih besar)")
    ap.add_argument("--golden", action="store_true", help="bandingkan logit board dengan golden numpy")
    ap.add_argument("--show", action="store_true", help="tampilkan jendela (perlu display)")
    ap.add_argument("--save-crops", action="store_true", help="simpan crop 32x32 ke crops/ untuk dicek")
    ap.add_argument("--frames", type=int, default=0, help="berhenti setelah N frame (0 = sampai Ctrl+C)")
    a = ap.parse_args()
    names = a.classes.split(",")
    assert len(names) == 4, "butuh tepat 4 nama kelas"

    from pynq import Overlay, MMIO
    Overlay(a.bit)
    dut = LeNet(MMIO(BASE, SPAN))
    assert dut.m.read(ID) == 0x4C4E5435, "ID salah, bitstream belum termuat"
    dut.load(WEIGHT, np.fromfile(f"{a.quant}/w.bin", np.uint8))
    dut.load(PARAM, np.fromfile(f"{a.quant}/p.bin", np.uint8))
    gold = None
    if a.golden:
        from golden_np import Golden
        gold = Golden(f"{a.quant}/golden_params.npz")

    cap = cv2.VideoCapture(a.cam, cv2.CAP_V4L2)
    if not cap.isOpened():
        sys.exit(f"Kamera {a.cam} tidak bisa dibuka (cek: ls /dev/video*)")
    cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    if a.save_crops: os.makedirs("crops", exist_ok=True)

    hist, n, bad, t0 = deque(maxlen=max(a.smooth, 1)), 0, 0, time.time()
    try:
        while True:
            ok, frame = cap.read()
            if not ok: print("frame gagal dibaca"); continue
            img = preprocess(frame, a.zoom)
            pred, logits = dut.infer(img)
            if gold is not None and gold(img) != logits:
                bad += 1
            hist.append(pred)
            vote = Counter(hist).most_common(1)[0][0]
            n += 1
            if a.save_crops and n % 30 == 0:
                cv2.imwrite(f"crops/{n:05d}.png", cv2.resize(cv2.cvtColor(img, cv2.COLOR_RGB2BGR),
                            (256, 256), interpolation=cv2.INTER_NEAREST))
            fps = n / (time.time() - t0)
            label = f"{names[vote]}  (frame ini: {names[pred]})  {fps:.0f} fps"
            if a.show:
                cv2.putText(frame, label, (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.8, (0, 255, 0), 2)
                cv2.imshow("LeNet KV260", frame)
                if cv2.waitKey(1) & 0xFF == ord('q'): break
            elif n % 10 == 0:
                print(f"{label}  logit={logits}" + (f"  beda_golden={bad}" if gold else ""))
            if a.frames and n >= a.frames: break
    except KeyboardInterrupt:
        pass
    cap.release()
    if a.show: cv2.destroyAllWindows()
    print(f"{n} frame, rata-rata {n / (time.time() - t0):.1f} fps" +
          (f", beda terhadap golden: {bad}" if gold else ""))

if __name__ == "__main__":
    main()
