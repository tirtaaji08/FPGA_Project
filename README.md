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

## Catatan 

Speed itu dari RTL, Akurasi itu dari model.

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
