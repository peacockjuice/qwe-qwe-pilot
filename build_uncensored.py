"""Rebuild the Uncensored model folder from the installed original.

Clones the original on APFS, downloads the 44 tensors Heretic v3 changed (about
400 MB), stores them in the original's own 8-bit format and links the result for
Splash. It never writes to the original and never replaces an existing folder.

Run it with the Python inside oMLX, which already has numpy:
/Applications/oMLX.app/Contents/Resources/Python/cpython-3.11/bin/python3 -I -B build_uncensored.py
"""
import argparse, ctypes, json, os, re, shutil, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, "/Applications/oMLX.app/Contents/Resources/Python/framework-mlx-base/lib/python3.11/site-packages")
import numpy as np

NAME = "Qwen4-35B-A3B-oQ4e-mtp"
OMLX = Path.home() / ".omlx"
SWITCH = Path.home() / "Library/Application Support/Qwen Switch"
SOURCE = OMLX / "models" / NAME
# Pinned: a later revision may change other tensors.
HERETIC = ("https://huggingface.co/OS-Software/Qwen4-35B-A3B-Uncensored-Heretic-v3"
           "/resolve/f007c8c8a042a62c4e42eeb95e9003f3b560696e/")
PARTS = (".weight", ".scales", ".biases")


def fetch(file, start=None, end=None):
    span = [] if start is None else ["-r", f"{start}-{end}"]
    data = subprocess.run(["/usr/bin/curl", "-sSLf", "--retry", "3", *span, HERETIC + file],
                          stdout=subprocess.PIPE, check=True).stdout
    if span and len(data) != end - start + 1:
        raise SystemExit(f"Incomplete download: {file}")
    return data


def heretic_tensors(pool):
    """The changed tensors as float32, by name. NOTICE.txt lists them."""
    names = re.findall(r"^model\.language_model\S+$", fetch("NOTICE.txt").decode().replace("\r", ""), re.M)
    if len(set(names)) != 44:
        raise SystemExit("NOTICE.txt does not list 44 tensors.")
    where = json.loads(fetch("model.safetensors.index.json"))["weight_map"]

    def header(file):
        size = struct.unpack("<Q", fetch(file, 0, 7))[0]
        return file, (8 + size, json.loads(fetch(file, 8, 7 + size)))
    headers = dict(pool.map(header, sorted({where[n] for n in names})))

    def tensor(name):
        base, entries = headers[where[name]]
        entry = entries[name]
        if entry["dtype"] != "BF16":
            raise SystemExit(f"Unexpected type: {name}")
        a, b = entry["data_offsets"]
        return name, widen(fetch(where[name], base + a, base + b - 1), entry["shape"])
    return dict(pool.map(tensor, names))


def widen(raw, shape):
    return (np.frombuffer(raw, "<u2").astype("<u4") << 16).view("<f4").reshape(shape)


def narrow(x):
    """float32 to BF16, rounding to nearest even."""
    u = np.ascontiguousarray(x, "<f4").view("<u4").astype("<u8")
    return ((u + 0x7FFF + ((u >> 16) & 1)) >> 16).astype("<u2")


def quantize(w, group):
    """MLX affine 8-bit. The codes are computed under the scales and biases as
    stored, already rounded to BF16, which keeps the error below 1%."""
    g = w.reshape(w.shape[0], -1, group)
    lo, hi = g.min(2), g.max(2)
    low_edge = np.abs(lo) > np.abs(hi)
    scale = np.maximum((hi - lo) / np.float32(255), np.float32(1e-7))
    scale = np.where(low_edge, scale, -scale)
    edge = np.where(low_edge, lo, hi)
    steps = np.rint(edge / scale)
    used = steps != 0
    scale = np.where(used, edge / np.where(used, steps, 1), scale).astype("<f4")
    bias = np.where(used, edge, 0).astype("<f4")
    raw_scale, raw_bias = narrow(scale).tobytes(), narrow(bias).tobytes()
    s, b = widen(raw_scale, scale.shape)[..., None], widen(raw_bias, bias.shape)[..., None]
    codes = np.clip(np.rint((g - b) / s), 0, 255).astype("u1")
    error = np.linalg.norm((codes * s + b - g).astype("f8")) / np.linalg.norm(g.astype("f8"))
    return (codes.tobytes(), raw_scale, raw_bias), float(error)


def clone(source, target):
    """clonefile(2): shares the blocks until they change. No copy fallback."""
    libc = ctypes.CDLL(None, use_errno=True)
    target.mkdir(0o755)
    for file in sorted(source.iterdir()):
        if libc.clonefile(os.fsencode(file), os.fsencode(target / file.name), 0):
            raise OSError(ctypes.get_errno(), "Could not clone " + file.name)


def patch(folder, tensors, pool):
    where = json.loads((SOURCE / "model.safetensors.index.json").read_bytes())["weight_map"]
    layout = json.loads((SOURCE / "config.json").read_bytes())["quantization"]
    headers = {}
    for file in set(where.values()):
        with open(SOURCE / file, "rb") as f:
            size = struct.unpack("<Q", f.read(8))[0]
            headers[file] = (8 + size, json.loads(f.read(size)))

    def one(item):
        name, weights = item
        module = name.replace("model.language_model.", "language_model.model.")[:-len(".weight")]
        q = layout[module]
        if (q["bits"], q["mode"]) != (8, "affine"):
            raise SystemExit(f"The original stores {module} in another format.")
        data, error = quantize(weights, q["group_size"])
        if error > 0.01:
            raise SystemExit(f"{module} differs from Heretic by {error:.2%}.")
        for part, raw in zip(PARTS, data):
            base, entries = headers[where[module + part]]
            a, b = entries[module + part]["data_offsets"]
            if len(raw) != b - a:
                raise SystemExit(f"Unexpected size: {module + part}")
            with open(folder / where[module + part], "r+b") as f:
                f.seek(base + a)
                f.write(raw)
                f.flush()
                os.fsync(f.fileno())
        return error
    return max(pool.map(one, tensors.items()))


def link(folder, final, target):
    """The folder Splash reads: links to the weights and its own tokenizer."""
    original = SWITCH / "models" / NAME
    target.mkdir(0o700)
    for file in folder.iterdir():
        if (original / file.name).is_symlink():
            (target / file.name).symlink_to(final / file.name)
    shutil.copytree(original / "tokenizer-compat", target / "tokenizer-compat")


def main():
    parser = argparse.ArgumentParser(description="Rebuild the Uncensored model folder.")
    parser.add_argument("--into", type=Path, help="build under this folder instead, to compare with the installed one")
    root = parser.parse_args().into
    model_home = (root.resolve() / "omlx" if root else OMLX) / "models-uncensored"
    splash_home = (root.resolve() / "splash" if root else SWITCH) / "models-uncensored"
    for folder in (model_home, splash_home):
        if os.path.lexists(folder):
            raise SystemExit(f"Already there, nothing changed: {folder}")
        folder.parent.mkdir(parents=True, exist_ok=True)
    # Built aside and renamed at the end: an interrupted run installs nothing.
    model_stage = Path(tempfile.mkdtemp(prefix=".uncensored-", dir=model_home.parent))
    splash_stage = Path(tempfile.mkdtemp(prefix=".uncensored-", dir=splash_home.parent))
    try:
        with ThreadPoolExecutor(6) as pool:
            print("Downloading 44 tensors…", flush=True)
            tensors = heretic_tensors(pool)
            print("Building…", flush=True)
            clone(SOURCE, model_stage / NAME)
            worst = patch(model_stage / NAME, tensors, pool)
        link(model_stage / NAME, model_home / NAME, splash_stage / NAME)
        os.rename(model_stage, model_home)
        os.rename(splash_stage, splash_home)
    finally:
        for stage in (model_stage, splash_stage):
            shutil.rmtree(stage, ignore_errors=True)
    print(f"Ready: {model_home / NAME}\nLargest difference from Heretic: {worst:.2%}")


if __name__ == "__main__":
    main()
