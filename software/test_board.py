"""Uji bit-exact di KV260 (PYNQ). Letakkan satu folder dengan lenet.bit dan lenet.hwh.
Pakai: python3 test_board.py <folder_quant>      (jalankan sebagai root, venv PYNQ aktif)"""
import sys, time
import numpy as np

CTRL, STATUS, PRED, LOGIT, CYCLES, ID = 0x00, 0x04, 0x08, 0x10, 0x20, 0x24
PARAM, IMAGE, WEIGHT = 0x01000, 0x02000, 0x20000
BASE, SPAN, EXP_CYCLES = 0xA0000000, 0x40000, 161270

def read_hex(path):
    return np.array([int(s, 16) for s in open(path).read().split()], dtype=np.int64)

class LeNet:
    def __init__(self, mmio):
        self.m = mmio

    def load(self, offset, data):
        """
        for i, v in enumerate(np.frombuffer(data.tobytes(), '<u4')):
            self.m.write(offset + 4 * i, int(v))
        """
        words = np.frombuffer(data.tobytes(), "<u4")
        start = offset // 4
        self.m.array[start:start + len(words)] = words

    def wait_done(self, timeout=1.0):
        t = time.time()
        while not self.m.read(STATUS) & 0x02:
            if time.time() - t > timeout:
                raise TimeoutError(f"done tidak muncul, STATUS={self.m.read(STATUS):#x}")

    def infer(self, img):
        self.load(IMAGE, img)
        self.m.write(STATUS, 0x3E)
        self.m.write(CTRL, 1)
        self.wait_done()
        logits = [self.m.read(LOGIT + 4 * c) for c in range(4)]
        logits = [v - (1 << 32) if v >> 31 else v for v in logits]
        return self.m.read(PRED), logits

def main(qdir):
    from pynq import Overlay, MMIO
    overlay = Overlay("lenet.bit")                  # memprogram PL
    dut = LeNet(MMIO(BASE, SPAN))
    m = dut.m
    ident = m.read(ID)
    assert ident == 0x4C4E5435, f"ID salah: {ident:#010x}"
    print("ID OK")

    # penolakan alamat di luar rentang
    m.write(STATUS, 0x3E)
    m.write(0x28, 1)
    assert m.read(STATUS) == 0x14, f"uji rentang: {m.read(STATUS):#x}"
    m.write(STATUS, 0x3E)
    assert m.read(STATUS) == 0
    print("Penolakan di luar rentang OK")

    t = time.time()
    dut.load(WEIGHT, np.fromfile(f"{qdir}/w.bin", np.uint8))
    dut.load(PARAM, np.fromfile(f"{qdir}/p.bin", np.uint8))
    print(f"Muat bobot + parameter: {time.time() - t:.2f} s")

    x = read_hex(f"{qdir}/vec_input.hex").astype(np.uint8).reshape(-1, 32, 32, 3)
    g = read_hex(f"{qdir}/vec_L7_dense.hex")
    g = np.where(g >= 1 << 31, g - (1 << 32), g).reshape(-1, 4)
    gp = read_hex(f"{qdir}/vec_pred.hex")
    y = read_hex(f"{qdir}/vec_label.hex")

    # penolakan saat busy (tulis citra saat inferensi berjalan)
    dut.load(IMAGE, x[0])
    m.write(STATUS, 0x3E)
    m.write(CTRL, 1)
    m.write(IMAGE + 3068, 0xFFFFFFFF)
    st = m.read(STATUS)
    dut.wait_done()
    if st & 0x08:
        print("Penolakan saat busy OK")
    else:
        print(f"Uji busy tidak konklusif (STATUS={st:#x}), akses PS mungkin terlalu lambat")

    errors = correct = 0
    for n in range(len(x)):
        pred, logits = dut.infer(x[n])
        cyc = m.read(CYCLES)
        if logits != g[n].tolist() or pred != gp[n] or cyc != EXP_CYCLES:
            errors += 1
            print(f"BEDA citra {n}: pred {pred}/{gp[n]} logit {logits}/{g[n].tolist()} siklus {cyc}")
        correct += int(pred == y[n])
    print(f"Akurasi vektor uji: {correct}/{len(x)}")
    t = time.time()
    for _ in range(20):
        dut.infer(x[0])
    print(f"Waktu per inferensi dari Python (termasuk muat citra): {(time.time() - t) / 20 * 1e3:.2f} ms")
    print("LULUS BOARD: semua bit-exact" if errors == 0 else f"GAGAL BOARD: {errors} citra berbeda")

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "quant")
