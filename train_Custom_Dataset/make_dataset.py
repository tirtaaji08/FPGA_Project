"""Buat split train/val/test tanpa kebocoran dari folder Dataset/<kelas>/*.
Gambar yang nyaris sama (frame kamera jebak, salinan) dimasukkan ke SATU kelompok, dan satu
kelompok hanya boleh berada di satu split.
Pakai: python make_dataset.py <folder_Dataset>
Keluaran: custom_split.npz (x_train,y_train,x_val,y_val,x_test,y_test) dan test_set.npz (untuk eval_board.py)."""
import collections, glob, os, re, sys
import cv2
import numpy as np

CLASSES = ['cat', 'deer', 'dog', 'horse']
RATIO = (0.70, 0.15, 0.15)
SIM_TH, SEED = 0.92, 42

files = sorted(f for c in CLASSES for f in glob.glob(os.path.join(sys.argv[1], c, '*')))
X, Y, T, stem, kept = [], [], [], [], []
for f in files:
    im = cv2.imread(f)
    if im is None:
        print('dilewati:', f); continue
    h, w = im.shape[:2]; s = min(h, w); y0, x0 = (h - s) // 2, (w - s) // 2
    small = cv2.resize(im[y0:y0 + s, x0:x0 + s], (32, 32), interpolation=cv2.INTER_AREA)  # sama dengan live_camera.py
    X.append(cv2.cvtColor(small, cv2.COLOR_BGR2RGB))
    Y.append(CLASSES.index(os.path.basename(os.path.dirname(f))))
    t = cv2.resize(cv2.cvtColor(im, cv2.COLOR_BGR2GRAY), (16, 16), interpolation=cv2.INTER_AREA).astype(np.float32).ravel()
    t -= t.mean(); T.append(t / (np.linalg.norm(t) + 1e-9))
    stem.append(re.split(r'\.rf\.', os.path.basename(f))[0]); kept.append(f)
X = np.array(X, np.uint8); Y = np.array(Y, np.uint8); T = np.array(T, np.float32)

parent = list(range(len(Y)))
def find(a):
    while parent[a] != a:
        parent[a] = parent[parent[a]]; a = parent[a]
    return a
for i in range(0, len(Y), 2000):                       # gambar mirip
    for a, b in zip(*np.nonzero(T[i:i + 2000] @ T.T > SIM_TH)):
        parent[find(i + a)] = find(b)
first = {}
for i, s in enumerate(stem):                           # nama sumber Roboflow sama
    if len(re.sub(r'(_jpg|_jpeg|_png|[^A-Za-z0-9])', '', s)) < 4:
        continue
    key = (Y[i], s)
    if key in first: parent[find(i)] = find(first[key])
    else: first[key] = i
group = np.array([find(i) for i in range(len(Y))])

rng = np.random.RandomState(SEED)
ids = np.unique(group); rng.shuffle(ids)
size = collections.Counter(group)
ids = sorted(ids, key=lambda k: -size[k])
target = np.outer(RATIO, np.bincount(Y, minlength=4)); have = np.zeros((3, 4))
part = np.zeros(len(Y), int)
for k in ids:
    m = np.where(group == k)[0]; cnt = np.bincount(Y[m], minlength=4); c = cnt.argmax()
    p = int(np.argmax((target[:, c] - have[:, c]) / target[:, c])); part[m] = p; have[p] += cnt

out = {}
for p, name in enumerate(('train', 'val', 'test')):
    idx = np.where(part == p)[0]; rng.shuffle(idx)
    out[f'x_{name}'], out[f'y_{name}'] = X[idx], Y[idx]
    print(f'{name:5s}: {len(idx)} gambar, per kelas {np.bincount(Y[idx], minlength=4).tolist()}')
assert not (set(group[part == 0]) & set(group[part != 0])) and not (set(group[part == 1]) & set(group[part == 2]))
np.savez_compressed('custom_split.npz', **out)
np.savez('test_set.npz', x_custom=out['x_test'], y_custom=out['y_test'])
print(f'{len(Y)} gambar, {len(ids)} kelompok')
