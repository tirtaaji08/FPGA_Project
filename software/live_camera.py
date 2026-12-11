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

def run_image_batch(folder_path, dut, names, show_window, use_golden, gold):
    """Menguji sekumpulan gambar dari folder lokal beserta waktu inferensinya."""
    print(f"\n--- Menguji Gambar dari Folder: {folder_path} ---")
    
    extensions = ('*.jpg', '*.jpeg', '*.png', '*.bmp', '*.webp')
    image_files = []
    for ext in extensions:
        image_files.extend(glob.glob(os.path.join(folder_path, ext)))
    
    if not image_files:
        print(f"Tidak ada gambar ditemukan di folder '{folder_path}'.")
        return

    out_dir = "test_results"
    os.makedirs(out_dir, exist_ok=True)
    
    bad = 0
    total_infer_time = 0.0  # Akumulasi waktu untuk rata-rata
    
    for idx, img_path in enumerate(image_files):
        frame_bgr = cv2.imread(img_path)
        if frame_bgr is None:
            print(f"Gagal membaca: {img_path}")
            continue
            
        img_32 = preprocess(frame_bgr)
        
        # --- PENGUKURAN WAKTU INFERENSI DIMULAI ---
        t_start = time.perf_counter()
        pred, logits = dut.infer(img_32)
        t_end = time.perf_counter()
        # --- PENGUKURAN WAKTU INFERENSI SELESAI ---
        
        # Hitung waktu dalam milidetik (ms) dan FPS
        infer_time_ms = (t_end - t_start) * 1000.0
        infer_fps = 1.0 / (t_end - t_start) if (t_end - t_start) > 0 else 0
        total_infer_time += (t_end - t_start)
        
        if use_golden and gold is not None:
            if gold(img_32) != logits:
                bad += 1
                
        display_img = cv2.resize(frame_bgr, (400, 400))
        
        # Tampilkan prediksi dan waktu inferensi di layar gambar
        label = f"Pred: {names[pred]}"
        time_label = f"Time: {infer_time_ms:.2f} ms ({infer_fps:.0f} fps)"
        
        cv2.putText(display_img, label, (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.8, (0, 255, 0), 2)
        cv2.putText(display_img, time_label, (10, 60), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 0), 2)
        
        img_32_bgr = cv2.cvtColor(img_32, cv2.COLOR_RGB2BGR)
        img_32_zoom = cv2.resize(img_32_bgr, (100, 100), interpolation=cv2.INTER_NEAREST)
        display_img[290:390, 10:110] = img_32_zoom
        
        out_name = os.path.basename(img_path)
        out_path = os.path.join(out_dir, out_name)
        cv2.imwrite(out_path, display_img)
        
        # Cetak ke terminal: hasil dan waktu (ms)
        print(f"[{idx+1}/{len(image_files)}] {out_name} -> {names[pred]}  |  {infer_time_ms:.2f} ms")
        
        if show_window:
            cv2.imshow("Image Batch Test (Tekan 'q' untuk lanjut)", display_img)
            if cv2.waitKey(0) & 0xFF == ord('q'):
                break
                
    if show_window:
        cv2.destroyAllWindows()
        
    # Cetak rata-rata di akhir
    avg_ms = (total_infer_time / len(image_files)) * 1000.0
    print(f"\nSelesai! Hasil disimpan di folder '{out_dir}'.")
    print(f"Rata-rata waktu inferensi murni FPGA: {avg_ms:.2f} ms/gambar (setara {1000/avg_ms:.0f} FPS)")
    
    if use_golden:
        print(f"Total beda terhadap golden: {bad} dari {len(image_files)} gambar.")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quant", default="quant")
    ap.add_argument("--bit", default="lenet.bit")
    ap.add_argument("--cam", type=int, default=0)
    ap.add_argument("--classes", default="0,1,2,3", help="4 nama kelas, urutan sama dengan label training")
    ap.add_argument("--smooth", type=int, default=5, help="voting mayoritas atas N frame terakhir")
    ap.add_argument("--zoom", type=float, default=1.0, help=">1 memperkecil area crop (objek lebih besar)")
    ap.add_argument("--golden", action="store_true", help="bandingkan logit board dengan golden numpy")
    ap.add_argument("--show", action="store_true", help="tampilkan jendela (perlu display)")
    ap.add_argument("--save-crops", action="store_true", help="simpan crop 32x32 ke crops/ untuk dicek")
    ap.add_argument("--width", type=int, default=640)
    ap.add_argument("--height", type=int, default=480)
    ap.add_argument("--fps", type=int, default=30)
    ap.add_argument("--yuyv", action="store_true", help="pakai YUYV (default MJPG, jauh lebih cepat di USB)")
    ap.add_argument("--frames", type=int, default=0, help="berhenti setelah N frame (0 = sampai Ctrl+C)")
    ap.add_argument("--images", type=str, default=None, help="Path ke folder gambar untuk diuji (mode batch)")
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

    if a.images is not None:
        run_image_batch(a.images, dut, names, a.show, a.golden, gold)
        return  # Keluar dari fungsi main, tidak melanjutkan ke kamera    

    cap = cv2.VideoCapture(a.cam, cv2.CAP_V4L2)
    if not cap.isOpened():
        sys.exit(f"Kamera {a.cam} tidak bisa dibuka (cek: ls /dev/video*)")
    if not a.yuyv:
        cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, a.width); cap.set(cv2.CAP_PROP_FRAME_HEIGHT, a.height)
    cap.set(cv2.CAP_PROP_FPS, a.fps); cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    fcc = int(cap.get(cv2.CAP_PROP_FOURCC)).to_bytes(4, "little").decode(errors="replace")
    print(f"Kamera: {int(cap.get(3))}x{int(cap.get(4))} {fcc} diminta {a.fps} fps, dilaporkan {cap.get(5):.0f} fps")
    if a.save_crops: os.makedirs("crops", exist_ok=True)

    hist, n, bad, t0 = deque(maxlen=max(a.smooth, 1)), 0, 0, time.time()
    tc = tp = th = 0.0
    try:
        while True:
            t1 = time.time(); ok, frame = cap.read(); t2 = time.time()
            if not ok: print("frame gagal dibaca"); continue
            img = preprocess(frame, a.zoom); t3 = time.time()
            pred, logits = dut.infer(img); t4 = time.time()
            tc += t2 - t1; tp += t3 - t2; th += t4 - t3
            if gold is not None and gold(img) != logits:
                bad += 1
            hist.append(pred)
            vote = Counter(hist).most_common(1)[0][0]
            n += 1
            if a.save_crops and n % 30 == 0:
                cv2.imwrite(f"crops/{n:05d}.png", cv2.resize(cv2.cvtColor(img, cv2.COLOR_RGB2BGR),
                            (256, 256), interpolation=cv2.INTER_NEAREST))
            fps = n / (time.time() - t0)
            label = f"{names[vote]} {fps:.0f} fps"
            tim = f"[ms/frame: kamera {tc/n*1e3:.1f}, prapro {tp/n*1e3:.1f}, hardware {th/n*1e3:.1f}]"
            if a.show:
                cv2.putText(frame, label, (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.8, (0, 255, 0), 2)
                cv2.imshow("LeNet KV260", frame)
                if cv2.waitKey(1) & 0xFF == ord('q'): break
            elif n % 10 == 0:
                print(f"{label}  logit={logits}  {tim}" + (f"  beda_golden={bad}" if gold else ""))
            if a.frames and n >= a.frames: break
    except KeyboardInterrupt:
        pass
    cap.release()
    if a.show: cv2.destroyAllWindows()
    print(f"{n} frame, rata-rata {n / (time.time() - t0):.1f} fps" +
          (f", beda terhadap golden: {bad}" if gold else ""))

if __name__ == "__main__":
    main()
