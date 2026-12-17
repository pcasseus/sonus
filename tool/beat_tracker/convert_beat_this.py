"""Convert a Beat This! checkpoint (CPJKU, MIT) to Sonus's beat-tracker
weights file, and optionally dump PyTorch reference tensors for the port.

Research tooling (runs in research/fusion-eval/venv); nothing here ships.

usage: convert_beat_this.py <checkpoint> <out.sbtw> [--f16]
       [--reference <audio.wav> <ref_dir>]

Format (little endian): b"SBTW", u32 version=1, u32 tensor count, then per
tensor: u32 name length, name (utf-8), u32 type (0 f32, 1 f16), u32 dims,
dims x i64 sizes in ggml order (fastest first), raw data.

Also holds "mel.fb", the front end's mel filterbank (513 x 128).

Batch norms after convolutions are folded into the convolution (weight and
a new bias). The input batch norm (per mel band) is kept as scale/shift:
the stem pads time with zeros after it, so folding it would be inexact.
"""
import struct
import sys
from pathlib import Path

import numpy as np
import torch

EPS = 1e-5


def fold_conv_bn(w, bn):
    scale = bn["weight"] / torch.sqrt(bn["running_var"] + EPS)
    return w * scale[:, None, None, None], bn["bias"] - bn["running_mean"] * scale


def tensors(sd):
    out = {}

    def sub(prefix):
        return {k[len(prefix):]: v for k, v in sd.items() if k.startswith(prefix)}

    bn1 = sub("frontend.stem.bn1d.")
    s = bn1["weight"] / torch.sqrt(bn1["running_var"] + EPS)
    out["stem.in_scale"] = s
    out["stem.in_shift"] = bn1["bias"] - bn1["running_mean"] * s
    w, b = fold_conv_bn(sd["frontend.stem.conv2d.weight"], sub("frontend.stem.bn2d."))
    out["stem.conv.w"], out["stem.conv.b"] = w, b
    freqs = None
    for i in range(3):
        p = f"frontend.blocks.{i}."
        for part in ("F", "T"):
            a = f"{p}partial.attn{part}."
            f = f"{p}partial.ff{part}."
            out[f"block{i}.attn{part}.norm"] = sd[a + "norm.gamma"]
            out[f"block{i}.attn{part}.qkv"] = sd[a + "to_qkv.weight"]
            out[f"block{i}.attn{part}.gates.w"] = sd[a + "to_gates.weight"]
            out[f"block{i}.attn{part}.gates.b"] = sd[a + "to_gates.bias"]
            out[f"block{i}.attn{part}.out"] = sd[a + "to_out.0.weight"]
            out[f"block{i}.ff{part}.norm"] = sd[f + "net.0.gamma"]
            out[f"block{i}.ff{part}.w1"] = sd[f + "net.1.weight"]
            out[f"block{i}.ff{part}.b1"] = sd[f + "net.1.bias"]
            out[f"block{i}.ff{part}.w2"] = sd[f + "net.4.weight"]
            out[f"block{i}.ff{part}.b2"] = sd[f + "net.4.bias"]
            freqs = sd[a + "rotary_embed.freqs"]
        w, b = fold_conv_bn(sd[p + "conv2d.weight"], sub(p + "norm."))
        out[f"block{i}.conv.w"], out[f"block{i}.conv.b"] = w, b
    out["frontend.linear.w"] = sd["frontend.linear.weight"]
    out["frontend.linear.b"] = sd["frontend.linear.bias"]
    layer = 0
    while f"transformer_blocks.layers.{layer}.0.to_qkv.weight" in sd:
        a = f"transformer_blocks.layers.{layer}.0."
        f = f"transformer_blocks.layers.{layer}.1."
        out[f"layer{layer}.attn.norm"] = sd[a + "norm.gamma"]
        out[f"layer{layer}.attn.qkv"] = sd[a + "to_qkv.weight"]
        out[f"layer{layer}.attn.gates.w"] = sd[a + "to_gates.weight"]
        out[f"layer{layer}.attn.gates.b"] = sd[a + "to_gates.bias"]
        out[f"layer{layer}.attn.out"] = sd[a + "to_out.0.weight"]
        out[f"layer{layer}.ff.norm"] = sd[f + "net.0.gamma"]
        out[f"layer{layer}.ff.w1"] = sd[f + "net.1.weight"]
        out[f"layer{layer}.ff.b1"] = sd[f + "net.1.bias"]
        out[f"layer{layer}.ff.w2"] = sd[f + "net.4.weight"]
        out[f"layer{layer}.ff.b2"] = sd[f + "net.4.bias"]
        layer += 1
    out["norm"] = sd["transformer_blocks.norm.gamma"]
    # The front end's exact mel filterbank (torchaudio, Slaney scale, no
    # area normalisation, 30 Hz-11 kHz, 513 bins x 128 bands): shipped with
    # the weights so the device computes the very spectrogram it was
    # trained on.
    from beat_this.preprocessing import LogMelSpect
    out["mel.fb"] = LogMelSpect().spect_class.mel_scale.fb
    out["head.w"] = sd["task_heads.beat_downbeat_lin.weight"]
    out["head.b"] = sd["task_heads.beat_downbeat_lin.bias"]
    expected = 10000.0 ** (-torch.arange(0, 32, 2).float() / 32)
    assert torch.allclose(freqs, expected, rtol=1e-6), "rotary is not base 10000"
    return out, layer


def write(path, ts, f16):
    with open(path, "wb") as fh:
        fh.write(b"SBTW" + struct.pack("<II", 1, len(ts)))
        for name, t in ts.items():
            a = t.detach().float().numpy()
            # 2-D+ weights may be f16; vectors (norms, biases, scales) and the
            # filterbank (read on the CPU as float) stay f32.
            half = f16 and a.ndim >= 2 and name != "mel.fb"
            a = a.astype("<f2" if half else "<f4")
            dims = a.shape[::-1]  # ggml order: fastest dimension first
            nb = name.encode()
            fh.write(struct.pack("<I", len(nb)) + nb)
            fh.write(struct.pack("<II", 1 if half else 0, len(dims)))
            fh.write(struct.pack(f"<{len(dims)}q", *dims))
            fh.write(np.ascontiguousarray(a).tobytes())


def reference(model, wav, ref_dir):
    import soundfile as sf
    from beat_this.preprocessing import LogMelSpect
    ref = Path(ref_dir); ref.mkdir(parents=True, exist_ok=True)
    sig, sr = sf.read(wav, dtype="float32")
    assert sr == 22050
    spect = LogMelSpect()(torch.tensor(sig))[:1500]
    spect.numpy().astype("<f4").tofile(ref / "spect.f32")
    acts = {}
    fe = model.frontend
    with torch.inference_mode():
        x = spect[None]
        x = fe.stem(x); acts["stem"] = x
        for i, blk in enumerate(fe.blocks):
            x = blk.partial(x); acts[f"block{i}.partial"] = x
            x = blk.activation(blk.norm(blk.conv2d(x))); acts[f"block{i}"] = x
        x = fe.linear(fe.concat(x)); acts["frontend"] = x
        x = model.transformer_blocks(x); acts["transformer"] = x
        y = model.task_heads(x)
    acts["beat"], acts["downbeat"] = y["beat"], y["downbeat"]
    for k, v in acts.items():
        v[0].float().numpy().astype("<f4").tofile(ref / f"{k}.f32")
        print(k, tuple(v[0].shape))


def main(argv):
    from beat_this.inference import load_model
    ckpt, out = argv[0], argv[1]
    model = load_model(ckpt).eval()
    ts, layers = tensors(model.state_dict())
    write(out, ts, "--f16" in argv)
    print(f"{len(ts)} tensors, {layers} layers -> {out} ({Path(out).stat().st_size} bytes)")
    if "--reference" in argv:
        i = argv.index("--reference")
        reference(model, argv[i + 1], argv[i + 2])


if __name__ == "__main__":
    main(sys.argv[1:])
