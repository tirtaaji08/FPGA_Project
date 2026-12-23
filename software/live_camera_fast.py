"""Demo kamera langsung di KV260 (PYNQ + webcam USB / V4L2). Versi cepat: butuh camera_fast.py di folder yang sama.
Letakkan satu folder dengan lenet.bit, lenet.hwh, test_board.py, golden_np.py, folder quant/.
Pakai (root, venv PYNQ aktif):
  python3 live_camera.py --quant quant --classes cat,deer,dog,horse
Opsi: --cam 0  --golden  --show  --save-crops  --images <folder>
      --width 640 --height 480 --fps 30 --fourcc MJPG|YUYV  --timing  --slow-load  --show-every 3  --show-width 320
      --stream 8000  (video ke browser lewat SSH tunnel, pengganti --show)
"""
import argparse, os, sys, time, glob
from collections import Counter, deque
import numpy as np
import cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_board import LeNet, BASE, SPAN, ID, STATUS, PARAM, WEIGHT
from camera_fast import open_camera, describe, LatestFrame, preprocess_fast, fast_load, MJPEGServer

def preprocess(frame_bgr, zoom=1.0):
    """Frame BGR -> (32,32,3) uint8 RGB. Persis seperti training pipeline."""
    # 1. Konversi BGR ke RGB
    frame_rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
    
    # 2. Center crop (memperbesar objek di tengah jika zoom > 1.0)
    h, w = frame_rgb.shape[:2]
    s = int(min(h, w) / max(zoom, 1.0))
    y0, x0 = (h - s) // 2, (w - s) // 2
    crop = frame_rgb[y0:y0 + s, x0:x0 + s]
    
    # 3. Resize ke 32x32 (INTER_AREA setara dengan antialias=True)
    small = cv2.resize(crop, (32, 32), interpolation=cv2.INTER_AREA)
    
    # 4. Pembulatan (rounding) persis seperti to_u8 di training
    img_rounded = np.clip(np.rint(small), 0, 255).astype(np.uint8)
    
    # 5. Pastikan memory contiguous untuk FPGA
    return np.ascontiguousarray(img_rounded)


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
    ap.add_argument("--classes", default="cat,deer,dog,horse", help="4 nama kelas, urutan sama dengan label training")
    ap.add_argument("--smooth", type=int, default=5, help="voting mayoritas atas N frame terakhir")
    ap.add_argument("--zoom", type=float, default=1.0, help=">1 memperkecil area crop (objek lebih besar)")
    ap.add_argument("--golden", action="store_true", help="bandingkan logit board dengan golden numpy")
    ap.add_argument("--show", action="store_true", help="tampilkan jendela (perlu display)")
    ap.add_argument("--save-crops", action="store_true", help="simpan crop 32x32 ke crops/ untuk dicek")
    ap.add_argument("--frames", type=int, default=0, help="berhenti setelah N frame (0 = sampai Ctrl+C)")
    # --- ARGUMEN BARU ---
    ap.add_argument("--images", type=str, default=None, help="Path ke folder gambar untuk diuji (mode batch)")
    
    ap.add_argument("--width", type=int, default=640, help="lebar frame yang diminta ke kamera")
    ap.add_argument("--height", type=int, default=480, help="tinggi frame yang diminta ke kamera")
    ap.add_argument("--fps", type=int, default=30, help="fps yang diminta ke kamera")
    ap.add_argument("--fourcc", default="MJPG", help="format kamera: MJPG atau YUYV (coba keduanya)")
    ap.add_argument("--timing", action="store_true", help="cetak waktu tiap tahap tiap 30 frame")
    ap.add_argument("--slow-load", action="store_true", help="pakai LeNet.load lama (satu kata per loop)")
    ap.add_argument("--show-every", type=int, default=1, help="tampilkan setiap N frame (inferensi tetap tiap frame)")
    ap.add_argument("--show-width", type=int, default=0, help="kecilkan jendela ke lebar ini (piksel) sebelum ditampilkan, 0 = ukuran asli")
    ap.add_argument("--stream", type=int, default=0, help="nomor port: kirim video ke browser (http://localhost:PORT), pengganti --show lewat SSH")
    ap.add_argument("--stream-host", default="127.0.0.1", help="127.0.0.1 = hanya lewat SSH tunnel (aman); 0.0.0.0 = bisa dibuka dari jaringan")
    ap.add_argument("--stream-width", type=int, default=640, help="lebar video yang dikirim (piksel)")
    ap.add_argument("--stream-quality", type=int, default=70, help="kualitas JPEG 1-100")
    a = ap.parse_args()
    names = a.classes.split(",")
    assert len(names) == 4, "butuh tepat 4 nama kelas"
    if not a.slow_load:
        LeNet.load = fast_load          # tulis MMIO sekaligus, bukan satu kata per loop

    from pynq import Overlay, MMIO
    Overlay(a.bit)
    dut = LeNet(MMIO(BASE, SPAN))
    assert dut.m.read(ID) == 0x4C4E5436 #0x4C4E5435, "ID salah, bitstream belum termuat" #Untuk V1
    dut.load(WEIGHT, np.fromfile(f"{a.quant}/w.bin", np.uint8))
    dut.load(PARAM, np.fromfile(f"{a.quant}/p.bin", np.uint8))
    
    gold = None
    if a.golden:
        from golden_np import Golden
        gold = Golden(f"{a.quant}/golden_params.npz")

    # ==========================================
    # JIKA MODE BATCH GAMBAR DIAKTIFKAN
    # ==========================================
    if a.images is not None:
        run_image_batch(a.images, dut, names, a.show, a.golden, gold)
        return  # Keluar dari fungsi main, tidak melanjutkan ke kamera

    # ==========================================
    # MODE KAMERA (LIVE)
    # ==========================================
    cap = open_camera(a.cam, a.width, a.height, a.fps, a.fourcc)
    if not cap.isOpened():
        sys.exit(f"Kamera {a.cam} tidak bisa dibuka (cek: ls /dev/video*)")
    print(describe(cap))
    src = LatestFrame(cap)          # thread pembaca kamera
    server = None
    if a.stream:
        server = MJPEGServer(a.stream, a.stream_host, a.stream_quality)
        print(f"stream video: http://{a.stream_host}:{a.stream}/   (dari laptop: lihat petunjuk SSH tunnel)")
    if a.save_crops: os.makedirs("crops", exist_ok=True)

    hist, n, bad = deque(maxlen=max(a.smooth, 1)), 0, 0
    idx, t0, n0 = -1, time.time(), 0
    t_show = 0.0
    try:
        while True:
            ta = time.perf_counter()
            frame, idx = src.get(idx)
            if frame is None: print("frame gagal dibaca"); continue
            tb = time.perf_counter()
            img = preprocess_fast(frame, a.zoom)
            tc = time.perf_counter()
            pred, logits = dut.infer(img)
            td = time.perf_counter()
            if a.timing and (n + 1) % 30 == 0:
                print(f"tunggu_frame {1e3*(tb-ta):.1f} ms | preproc {1e3*(tc-tb):.1f} ms | infer {1e3*(td-tc):.1f} ms"
                      + (f" | tampil {1e3*t_show:.1f} ms" if a.show else ""))
            if gold is not None and gold(img) != logits:
                bad += 1
            hist.append(pred)
            vote = Counter(hist).most_common(1)[0][0]
            n += 1
            if n == 10: t0, n0 = time.time(), n      # 10 frame pertama = pemanasan, tidak dihitung
            if a.save_crops and n % 30 == 0:
                cv2.imwrite(f"crops/{n:05d}.png", cv2.resize(cv2.cvtColor(img, cv2.COLOR_RGB2BGR),
                            (256, 256), interpolation=cv2.INTER_NEAREST))
            fps = (n - n0) / max(time.time() - t0, 1e-9)
            label = f"{names[vote]}  (frame ini: {names[pred]})  {fps:.0f} fps"
            if server is not None:
                if a.stream_width and a.stream_width != frame.shape[1]:
                    sf = cv2.resize(frame, (a.stream_width, a.stream_width * frame.shape[0] // frame.shape[1]))
                else:
                    sf = frame.copy()
                cv2.putText(sf, label, (10, 30), cv2.FONT_HERSHEY_SIMPLEX,
                            0.8 * sf.shape[1] / 640, (0, 255, 0), 2)
                server.update(sf)
            if a.show:
                if n % max(a.show_every, 1) == 0:
                    te = time.perf_counter()
                    disp = frame
                    if a.show_width:
                        disp = cv2.resize(frame, (a.show_width, a.show_width * frame.shape[0] // frame.shape[1]))
                    cv2.putText(disp, label, (10, 30), cv2.FONT_HERSHEY_SIMPLEX,
                                0.8 * disp.shape[1] / 640, (0, 255, 0), 2)
                    cv2.imshow("LeNet KV260", disp)
                    key = cv2.waitKey(1) & 0xFF
                    t_show = time.perf_counter() - te
                    if key == ord('q'): break
            elif n % 10 == 0:
                print(f"{label}  logit={logits}" + (f"  beda_golden={bad}" if gold else ""))
            if a.frames and n >= a.frames: break
    except KeyboardInterrupt:
        pass
    src.stop()
    if server is not None: server.stop()
    cap.release()
    if a.show: cv2.destroyAllWindows()
    print(f"{n} frame, rata-rata {(n - n0) / max(time.time() - t0, 1e-9):.1f} fps" +
          (f", beda terhadap golden: {bad}" if gold else ""))

if __name__ == "__main__":
    main()