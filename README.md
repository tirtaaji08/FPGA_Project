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

## Demo Kamera: Menampilkan Video

Skrip `software/live_camera_fast.py` (butuh `camera_fast.py` di folder yang sama) menampilkan video demo dengan dua cara, tergantung cara kamu terhubung ke board:

| Situasi | Opsi | Bagian |
|---|---|---|
| Mengakses board lewat SSH dari laptop (MobaXterm atau terminal biasa) | `--stream` | Metode 1 |
| Monitor external terhubung langsung ke KV260 | `--show` | Metode 2 |

> **Jangan memakai `--show` lewat SSH (X forwarding).** Setiap frame mentah (sekitar 0,9 MB) dikirim lewat jaringan dan fps jatuh ke 2-4 fps. Pakai Metode 1.

Siapkan dulu satu folder di board berisi: `lenet.bit`, `lenet.hwh`, `test_board.py`, `golden_np.py`, folder `quant/`, `camera_fast.py`, dan `live_camera_fast.py`. Jalankan sebagai root dengan venv PYNQ aktif.

---

### Metode 1: Lewat SSH, video dilihat di browser laptop (tunneling)

**Cara kerja:** opsi `--stream 8000` menjalankan server video kecil di board pada port 8000, dan hanya menerima koneksi dari board itu sendiri (`127.0.0.1`). Terowongan SSH (*SSH tunnel*) meneruskan port 8000 di laptop ke port 8000 di board. Jadi di laptop kamu cukup membuka `http://localhost:8000` di browser. Setiap frame dikirim sebagai JPEG (puluhan KB), bukan gambar mentah.

#### Langkah 1: buat terowongan SSH

Pilih salah satu cara. Ganti `<user>` dan `<alamat_kria>` dengan yang biasa kamu pakai untuk login ke board.

**Cara A: terminal lokal MobaXterm (satu perintah)**

1. Di MobaXterm, klik **Start local terminal**.
2. Ketik:
   ```bash
   ssh -L 8000:localhost:8000 <user>@<alamat_kria>
   ```
3. Masukkan password. Tab ini sekarang berisi terowongan sekaligus sesi SSH ke board. Jangan ditutup.

**Cara B: menu Tunneling MobaXterm (tanpa mengetik perintah)**

1. Klik tombol **Tunneling** di toolbar, lalu **New SSH tunnel**.
2. Pilih **Local port forwarding**, lalu isi (nama kolom bisa sedikit berbeda antar versi):

   | Kolom | Isi |
   |---|---|
   | Forwarded port | 8000 |
   | Remote server | localhost |
   | Remote port | 8000 |
   | SSH server | alamat board |
   | SSH login | user di board |
   | SSH port | 22 |

3. Klik **Save**, lalu tekan tombol **start** pada baris terowongan itu dan masukkan password. Buka sesi SSH ke board seperti biasa di tab terpisah.

**Cara C: terminal biasa (Windows PowerShell, macOS, atau Linux)**

```bash
ssh -L 8000:localhost:8000 <user>@<alamat_kria>
```

Tidak perlu `-X`.

#### Langkah 2: jalankan skrip di board

Di sesi SSH ke board (venv PYNQ aktif, di folder proyek):

```bash
python3 live_camera_fast.py --quant quant --stream 8000
```

Akan tercetak `stream video: http://127.0.0.1:8000/`.

#### Langkah 3: buka di browser laptop

Buka **http://localhost:8000**. Video tampil dengan nama kelas dan fps di pojok kiri atas.

#### Langkah 4: berhenti

Tekan **Ctrl+C** di terminal board. Terowongan boleh ditutup dengan menutup tab atau menekan tombol stop.

#### Opsi streaming

| Opsi | Fungsi |
|---|---|
| `--stream-width 480` | kecilkan lebar video yang dikirim (default 640) |
| `--stream-quality 50` | kualitas JPEG 1-100 (default 70), lebih kecil = lebih ringan |
| `--stream-host 0.0.0.0` | buka server untuk seluruh jaringan, tanpa terowongan (lihat catatan keamanan) |
| `--timing` | cetak waktu tiap tahap, bisa dipakai bersamaan |

> **Catatan keamanan:** secara bawaan video hanya bisa dibuka lewat terowongan SSH. Dengan `--stream-host 0.0.0.0`, siapa pun di jaringan yang sama bisa membuka video kameramu di `http://<alamat_kria>:8000`. Pakai hanya di jaringan pribadi yang dipercaya.

#### Pemecahan masalah (Metode 1)

| Masalah | Penyebab dan solusi |
|---|---|
| Browser: "tidak bisa terhubung" | Skrip belum berjalan, atau terowongan terputus. Pastikan tab SSH atau baris tunnel masih aktif, lalu jalankan ulang skripnya. |
| `Address already in use` | Port 8000 dipakai. Ganti 8000 menjadi 8001 di perintah terowongan, perintah skrip (`--stream 8001`), dan alamat browser. |
| `ssh` tidak dikenali di terminal lokal MobaXterm | Pakai Cara B. |
| Video patah-patah | Tambahkan `--stream-width 480 --stream-quality 50`. |

---

### Metode 2: Monitor external langsung ke KV260

Dipakai kalau monitor (plus keyboard dan mouse) terhubung langsung ke board. Jendela ditampilkan dengan `--show` di desktop board, tanpa jaringan.

> Langkah di bawah memakai prosedur umum X11 dan belum diuji di board ini. Nama port dan nomor display bisa berbeda tergantung image yang terpasang. Sesuaikan kalau perlu.

1. Sambungkan monitor ke port video board (DisplayPort, atau adaptor DP ke HDMI), nyalakan board, dan login ke desktop. Kalau monitor tidak menampilkan desktop, image-mu kemungkinan tanpa desktop. Pakai Metode 1.
2. Di desktop board, buka **Terminal** (sebagai user desktop, bukan root) dan cek nomor display:
   ```bash
   echo $DISPLAY
   ```
   Biasanya `:0` atau `:1`. Catat angkanya.
3. Masih di terminal itu, izinkan root menampilkan jendela di desktop:
   ```bash
   xhost +local:root
   ```
4. Masuk sebagai root dan arahkan ke display tadi (ganti `:0` kalau hasil langkah 2 berbeda):
   ```bash
   sudo -i
   export DISPLAY=:0
   ```
   Aktifkan venv PYNQ seperti biasa, lalu `cd` ke folder proyek.
5. Jalankan:
   ```bash
   python3 live_camera_fast.py --quant quant --show
   ```
   Jendela video muncul di monitor. Tekan **q** pada jendela untuk berhenti.

**Tip:** langkah 2 dan 3 harus dijalankan dari terminal di desktop board. Setelah itu langkah 4 dan 5 juga bisa dijalankan dari sesi SSH, selama `DISPLAY` diarahkan ke display yang sama. Jendelanya tetap muncul di monitor board, bukan di laptop.

#### Opsi tampilan

| Opsi | Fungsi |
|---|---|
| `--show-every 2` | tampilkan setiap 2 frame saja (inferensi tetap tiap frame), meringankan jendela |
| `--show-width 480` | kecilkan jendela sebelum ditampilkan |
| `--timing` | cetak waktu tiap tahap, termasuk `tampil` (waktu menggambar jendela) |

#### Pemecahan masalah (Metode 2)

| Masalah | Penyebab dan solusi |
|---|---|
| `cannot open display` atau `could not connect to display` | `DISPLAY` salah. Cek `echo $DISPLAY` di terminal desktop, lalu `export DISPLAY=<nilai itu>` di sesi root. |
| `Authorization required, but no authorization protocol specified` | `xhost +local:root` belum dijalankan dari terminal desktop (langkah 3). |
| Monitor kosong atau tidak ada desktop | Image tanpa desktop. Pakai Metode 1. |
| Jendela patah-patah | Tambahkan `--show-every 2 --show-width 480`, dan lihat nilai `tampil` dengan `--timing`. |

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

## Riwayat versi lenet_rtl

V2-5x5 (30 Des 2026): varian pembanding, conv2 5x5
- conv2 5x5 (R = 750), FC1 325 masukan. `r` di layer_cfg/sequencer menjadi 10 bit.
- ID = 0x4C4E5437. CYCLES = 135.786.
- `board/eval_board.py`: akurasi dan kecepatan atas seluruh test set.
- `synth_xc7s25.tcl`: paket csga225.
- Kuantisasi: batas bias harus dihitung per kanal dari bobot sebenarnya (bukan asumsi 127).

V2.0 (23 Des 2026): 30 lane
- `LANES` menjadi parameter (diuji: 20, 30, 32; default 30).
- Bobot lane-major: byte ke-(lane*4096 + t). Satu RAMB36 per lane. `w.bin` 122.880 byte (30 lane).
- Parameter: indeks pass*LANES + lane, kedalaman 320, wilayah AXI 0x01000..0x019FF.
- Register ID = 0x4C4E5436 agar `w.bin` V1 tidak tertukar.
- Siklus (CYCLES): 100.238 (V1: 161.270).
- `board/export_v2.py`: kemas ulang `golden_params.npz` menjadi w/p V2.
- Simulasi Icarus dengan bobot acak (normal dan ekstrem): core dan AXI bit-exact. Belum disintesis.

V1.1 (22 Des 2026): requant dipipeline
- `requant.v`: 4 tahap -> 6 tahap (jumlah+pembulatan, geser kasar, geser halus, saturasi dipisah).
  Penyebab: jalur kritis 8,83 ns di XC7S25 -1 (DSP -> 3 LUT6 -> shifted_reg), periode minimum sekitar 9,0 ns.
- `lenet_core.v`: rantai tag m1..m5 -> m1..m7 (pool_writer membaca m7).
- Jumlah siklus tidak berubah: 161.271 (core), CYCLES = 161.270 (AXI). Drain 48 clock masih cukup:
  tulisan terakhir terjadi maksimal 24 clock setelah drain dimulai.
- Uji baru: `tb/tb_requant.v` (300 ribu vektor, terhadap rumus 64 bit dan `tb/ref/requant_v1.v`), `make sim_rq`.
- `scripts/synth_xc7s25.tcl`: variabel `period`, laporan `paths.rpt` dan perkiraan periode minimum.

V1.0 (Des 2026): baseline
- 16 lane, bobot dan parameter dimuat dari PS lewat AXI4-Lite, lulus bit-exact di KV260.
- 161.270 siklus, 35 BRAM tile, 17 DSP.

