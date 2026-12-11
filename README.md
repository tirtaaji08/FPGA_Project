# FPGA Verilog Project (Kria KV260 & PYNQ-Z1)

Repository ini berisi desain RTL Verilog, konfigurasi IP Core, Block Design (TCL), serta file biner siap pakai (*prebuilt*) untuk board **AMD/Xilinx Kria KV260** dan **PYNQ-Z1**.

## Struktur Direktori

```text
├── src/                        # Kode sumber Verilog (.v / .sv)
├── sim/                        # File testbench untuk simulasi
├── ip/                         # Konfigurasi IP Core mandiri (.xci)
├── quant/                      # File hasil descriptor model
├── boards/
│   ├── kv260/
│   │   ├── xdc/                # Pin & timing constraints Kria KV260
│   │   └── scripts/            # Skrip TCL pembangun proyek & Block Design KV260
├── software/                   # Kode aplikasi host (Jupyter Notebook PYNQ / C Vitis)
└── prebuilt/                   # Bitstream (.bit) & hardware handoff (.hwh / .xsa) siap pakai
    ├── kv260/
```

---

## Prasyarat

* **AMD Vivado Design Suite** (direkomendasikan versi 2022.2 atau lebih baru)
* Board files untuk **Kria KV260** dan/atau **PYNQ-Z1** sudah terpasang di Vivado
* **PYNQ Image** (v3.0+) pada SD Card board (jika menjalankan overlay via Python)

---

## Cara Menggunakan Repository

### Opsi 1: Langsung Menjalankan di Board (Tanpa Compile Ulang)
Jika kamu hanya ingin menguji desain di hardware tanpa membangun ulang proyek Vivado:

1. Clone repository ini:
   ```bash
   git clone https://github.com
   ```
2. Salin file `design.bit` dan `design.hwh` dari folder `prebuilt/kv260/` ke direktori kerja di board kamu (misalnya `/home/xilinx/jupyter_notebooks/`).
3. Muat overlay melalui Python / Jupyter Notebook di board:
   ```python
   from pynq import Overlay

   overlay = Overlay("design.bit")
   ```
   > **Catatan:** Pastikan file `design.bit` dan `design.hwh` berada di folder yang sama dengan nama yang identik.

---

### Opsi 2: Membangun Ulang Proyek Vivado dari Sumber (Source)
Jika kamu ingin memodifikasi kode Verilog, mengubah parameter IP Core, atau melakukan simulasi:

1. Clone repository ini ke komputer lokal:
   ```bash
   git clone https://github.com
   ```
2. Buka **Vivado**, lalu arahkan ke panel **Tcl Console** di bagian bawah jendela.
3. Jalankan skrip pembangun sesuai target board:
   * **Untuk Kria KV260:**
     ```tcl
     source /path/ke/NAMA-REPO/boards/kv260/scripts/build_kv260.tcl
     ```

4. Vivado akan otomatis membuat proyek lokal di dalam folder `vivado_proj/` (folder ini diabaikan oleh `.gitignore`), memuat semua file Verilog, serta menyusun ulang Block Design beserta IP Core-nya.
5. Klik **Generate Bitstream** di Vivado untuk mengompilasi desain baru.

---

## Panduan Kontribusi & Update Desain

Agar repository tetap bersih dan bebas dari konflik *merge*:

1. **Jangan meng-commit folder `vivado_proj/`** atau file sementara Vivado (`.xpr`, `.runs/`, `.cache/`, `.gen/`).
2. Jika melakukan perubahan pada **Block Design** atau parameter **IP Core** di Vivado:
   * Ekspor ulang Block Design melalui **File > Export > Export Block Design...** dan timpa file `bd_kv260.tcl` atau `bd_pynq.tcl`.
3. Jika melakukan perubahan pada **port modul Verilog** yang terhubung ke Block Design:
   * Klik kanan modul di kanvas Block Design > **Refresh Module**, lalu ekspor ulang file `.tcl`-nya.
4. Perbarui file di folder `prebuilt/` hanya jika desain baru sudah lolos *timing* dan teruji di board.

## Dokumentasi Result tiap versi

1. Versi 1: Akurasi = 60% dan speed = 8 ms.
2. Versi 2 (jalur kamera dan MMIO dioptimasi, model dan RTL tidak diubah): Akurasi = 60% (model sama), speed = 1,3 ms per inferensi dari Python (sudah termasuk muat gambar; RTL tetap 161.270 siklus), demo kamera 29,8 fps (dibatasi kamera 30 fps).

## Catatan 

Speed itu dari RTL, Akurasi itu dari model.

Tambahan (11-12-2026): angka 8 ms pada Versi 1 diukur di sekitar `dut.infer()`, jadi sudah termasuk waktu Python menulis gambar ke MMIO, bukan hanya waktu RTL. Turunnya ke 1,3 ms di Versi 2 berasal dari perbaikan penulisan MMIO (`fast_load`), bukan dari perubahan RTL. Waktu RTL murni = jumlah siklus (161.270) dibagi frekuensi clock.

## Report

Tgl: 9-12-2026

temuan:

1. Fps naik saat ukuran frame kamera diturunkan  (max = 15 FPS)
2. Background gambar uji berpengaruh ke akurasi (read: kontras)
3. Beban komputasi paling besar di video processing (video : 58 ms, komputasi : 8 ms)

What to do:
1. Tambah penunjuk titik tengah frame
2. cari cara buat push video processing
3. coba perbaiki preprocessing (baik di training dan inference)


---

Tgl: 11-12-2026

ringkasan: fps demo kamera naik dari 5-15 fps menjadi 29,8 fps (dibatasi kamera 30 fps), waktu per inferensi dari Python turun dari sekitar 8 ms menjadi 1,3 ms, dan tampilan lewat SSH naik dari 2-4 fps menjadi 30 fps.

temuan:

1. Penyebab utama fps rendah adalah `cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)`. Dengan satu buffer, kamera tidak punya tempat menyimpan frame berikutnya selagi program memegang frame sebelumnya, sehingga setiap frame kedua terbuang (30 fps menjadi sekitar 15). Kamera sendiri sanggup 26-28 fps (diuji dengan `v4l2-ctl`, MJPG 640x480). Setelah pengaturan itu tidak dipaksa: 29,8 fps.
2. Temuan 1 dan 3 pada laporan 9-12-2026 (fps maksimum 15, video 58 ms) ternyata berasal dari pengaturan di atas dan waktu menunggu frame dari kamera. Bukan dari ukuran frame dan bukan dari komputasi.
3. `tunggu_frame` tetap 60-79 ms di semua kombinasi format (MJPG/YUYV) dan resolusi. Angka yang sama di semua variasi menunjukkan frame datang dengan irama terkunci sekitar 15 fps, jadi format dan resolusi bukan penyebabnya.
4. Waktu per inferensi turun dari sekitar 8 ms ke 1,3 ms setelah gambar ditulis ke MMIO sekaligus (`fast_load`), bukan satu kata per loop. RTL tidak berubah.
5. Pembagian waktu per frame sekarang: `tunggu_frame` 25-31 ms, `preproc` 3,2 ms, `infer` 1,3 ms. Pengolahan per frame sekitar 4,5 ms, sisanya menunggu kamera 30 fps.
6. `--show` lewat SSH (X forwarding) hanya 2-4 fps karena setiap frame mentah (sekitar 0,9 MB) dikirim lewat jaringan. Diganti streaming MJPEG ke browser lewat SSH tunnel (MobaXterm): 30 fps.

dugaan awal yang salah dan mitigasinya:

| Dugaan atau kesalahan | Mitigasi |
|---|---|
| Fps rendah dikira karena auto exposure kamera di cahaya redup | Dicoret setelah `v4l2-ctl` menunjukkan kamera sanggup 26-28 fps. Ukur per tahap (`--timing`) dan uji kamera tanpa Python sebelum menyimpulkan. |
| Tes pertama (`test_cv_fps.py`) memakai `BUFFERSIZE = 1` di semua variasi, jadi tidak bisa membedakan penyebabnya | Jadikan `BUFFERSIZE` salah satu variabel yang dibandingkan, dan `open_camera` tidak lagi memaksanya |
| Mengganti format dan resolusi kamera berulang kali tanpa perubahan | Angka yang sama di semua variasi berarti variasi itu bukan penyebabnya |
| Contoh nama kelas di komentar skrip lama salah (`kucing,anjing,mobil,pesawat`) | Kelas model adalah `cat,deer,dog,horse` (nilai bawaan kode), komentar diperbaiki |
| `--show` dipakai lewat SSH, padahal pengiriman gambar mentah | Waktu tampilan diukur (`tampil`), lalu diganti `--stream` ke browser |

hasil:

| Metrik | Awal | Akhir |
|---|---|---|
| FPS demo kamera | 5-15 | 29,8 |
| `tunggu_frame` | 60-79 ms | 25-31 ms |
| `preproc` | belum terukur | 3,2 ms |
| `infer` (termasuk muat gambar) | sekitar 8 ms | 1,3 ms |
| Tampilan lewat SSH | 2-4 fps (`--show`) | 30 fps (`--stream`) |

perubahan kode (folder `software/`):

* `camera_fast.py`: `open_camera` tanpa `BUFFERSIZE` paksa, pembaca kamera di thread terpisah (`LatestFrame`), `preprocess_fast`, `fast_load`, dan `MJPEGServer` untuk streaming.
* `live_camera_fast.py`: memakai semua itu, ditambah opsi `--timing`, `--show-every`, `--show-width`, `--stream`.
* `test_cv_fps.py`: alat diagnosa kecepatan kamera lewat OpenCV (opsional).

cara pakai singkat (di board, venv PYNQ aktif):

```bash
# cek kebenaran (harus: beda terhadap golden: 0)
python3 live_camera_fast.py --quant quant --golden --frames 100

# ukur waktu per tahap
python3 live_camera_fast.py --quant quant --timing --frames 300

# video ke browser lewat SSH tunnel (di laptop: ssh -L 8000:localhost:8000 <user>@<alamat_kria>)
python3 live_camera_fast.py --quant quant --stream 8000
# lalu buka http://localhost:8000 di browser laptop
```

catatan untuk laporan: fps 30 dibatasi kecepatan kamera, bukan akselerator. Kecepatan akselerator ditunjukkan oleh waktu `infer` (1,3 ms) dan jumlah siklus RTL (161.270).

What to do:
1. Jalankan `--golden --frames 100` dan pastikan `beda terhadap golden: 0` untuk versi `fast_load` (belum dites di board)
2. Push `camera_fast.py` dan `live_camera_fast.py` terbaru; di `live_camera.py` asli hapus baris `BUFFERSIZE` bila masih dipakai
3. Tambah penunjuk titik tengah frame (dari laporan 9-12-2026, belum dikerjakan)
4. Coba perbaiki preprocessing (baik di training dan inference), terutama soal kontras dan background (dari laporan 9-12-2026, belum dikerjakan)
5. Push RTL agar dibawah 8 ms
6. Perbaiki model (Cifar 11 dari 44 salah; Custom 12 dari 44 salah)