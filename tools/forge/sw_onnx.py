"""BS-RoFormer SW for the graphics card.

`export` rewrites the network so that an integrated GPU can run it through ONNX Runtime WebGPU
(Vulkan, Direct3D 12 or Metal): bands of equal width run as one batch, layers run in small slices
so that queued work never holds much memory, and weights are half precision. The maths is that of
the original network. `main` is the worker process, started under gpu_guard:

    sw_onnx.py MODEL.onnx MIX.npy OUT_DIR SIZE FADE

It writes one NNN.npy per chunk, so a run that is cut short keeps what it has done.
"""

import json
import os
import sys
from pathlib import Path

import numpy as np

SIZE = 588800  # samples per chunk
FFT, HOP = 2048, 512
FRAMES = SIZE // HOP + 1
STEMS = 6


def export(model, path):
    import torch
    from bs_roformer import attend

    class Rot(torch.nn.Module):
        """Rotary embedding as constants for one sequence length."""

        def __init__(s, freqs, n):
            super().__init__()
            a = torch.outer(torch.arange(n).float(), freqs.detach().float()).repeat_interleave(2, -1)
            s.register_buffer("c", a.cos(), persistent=False)
            s.register_buffer("s", a.sin(), persistent=False)

        def rotate_queries_or_keys(s, x):
            y = x.reshape(*x.shape[:-1], x.shape[-1] // 2, 2)
            y = torch.stack((-y[..., 1], y[..., 0]), -1).reshape(x.shape)
            return x * s.c + y * s.s

    SPLIT = 4

    def split_attend(self, q, k, v):
        n = q.shape[0]
        size = SPLIT if q.shape[2] > 200 else n
        o = [
            ((q[i : i + size] * q.shape[-1] ** -0.5) @ k[i : i + size].transpose(-1, -2)).softmax(-1) @ v[i : i + size]
            for i in range(0, n, size)
        ]
        while len(o) > 1:
            o = [torch.cat(o[i : i + 4]) if len(o[i : i + 4]) > 1 else o[i] for i in range(0, len(o), 4)]
        return o[0]

    def norm(self, x):  # squares overflow half precision
        y = x.double()
        y = y / ((y * y).sum(-1, keepdim=True).sqrt() + 1e-12) * (self.scale * self.gamma.double())
        return y.to(x.dtype)

    def slices(f, x, size):
        o = [f(x[i : i + size])[0] for i in range(0, x.shape[0], size)]
        while len(o) > 1:
            o = [torch.cat(o[i : i + 4]) if len(o[i : i + 4]) > 1 else o[i] for i in range(0, len(o), 4)]
        return o[0]

    def groups(dims):
        g = []
        at = 0
        for i, d in enumerate(dims):
            if g and g[-1][0] == d:
                g[-1][2] += 1
            else:
                g.append([d, i, 1, at])
            at += d
        return g  # width, first band, bands, first input

    class Core(torch.nn.Module):
        """[1,T,F*c] spectrum -> [1,stems,T,F*c] masks. Bands of equal width run as one batch."""

        def __init__(s, m, T):
            super().__init__()
            attend.Attend.forward = split_attend
            type(m.final_norm).forward = norm
            dims = [int(d) for d in m.band_split.dim_inputs]
            s.g = groups(dims)
            s.T = T
            s.B = len(dims)
            s.layers = m.layers
            s.final_norm = m.final_norm
            for tt, ft in m.layers:
                for tr, n in ((tt, T), (ft, s.B)):
                    for a, _ in tr.layers:
                        a.rotary_embed = Rot(a.rotary_embed.freqs, n)
            P = lambda name, x: s.register_buffer(name, x.detach().clone())
            S = len(m.mask_estimators)
            s.S = S
            for gi, (d, b, n, _) in enumerate(s.g):
                f = m.band_split.to_features[b : b + n]
                P(f"n{gi}", torch.stack([x[0].gamma for x in f])[:, None] * d**0.5)
                P(f"w{gi}", torch.stack([x[1].weight.T for x in f]))
                P(f"b{gi}", torch.stack([x[1].bias for x in f])[:, None])
                e = [m.mask_estimators[k].to_freqs[j][0] for k in range(S) for j in range(b, b + n)]  # MLP = linear, tanh, linear
                for q, l in ((1, 0), (2, 2)):
                    P(f"mw{q}_{gi}", torch.stack([x[l].weight.T for x in e]).reshape(S, n, *e[0][l].weight.T.shape))
                    P(f"mb{q}_{gi}", torch.stack([x[l].bias for x in e]).reshape(S, n, 1, -1))

        def forward(s, x):
            o = []
            for gi, (d, b, n, at) in enumerate(s.g):
                y = x[0, :, at : at + n * d].reshape(s.T, n, d).transpose(0, 1)
                y = y / ((y * y).sum(-1, keepdim=True).sqrt() + 1e-12) * getattr(s, f"n{gi}").double()
                y = y.to(getattr(s, f"w{gi}").dtype)
                o.append(y @ getattr(s, f"w{gi}") + getattr(s, f"b{gi}"))
            x = torch.cat([torch.cat(o[:4]), torch.cat(o[4:])])  # bands,T,d
            for tt, ft in s.layers:
                x = slices(tt, x, 8)
                x = slices(ft, x.transpose(0, 1), s.T // 4 + 1).transpose(0, 1)
            x = s.final_norm(x)
            stems = []
            for k in range(s.S):  # one stem at a time: this is where memory would peak
                o = []
                for gi, (d, b, n, _) in enumerate(s.g):
                    y = (
                        torch.tanh(x[b : b + n] @ getattr(s, f"mw1_{gi}")[k] + getattr(s, f"mb1_{gi}")[k]) @ getattr(s, f"mw2_{gi}")[k]
                        + getattr(s, f"mb2_{gi}")[k]
                    )
                    o.append((y[..., :d] * torch.sigmoid(y[..., d:])).transpose(0, 1).reshape(s.T, n * d))
                stems.append(torch.cat([torch.cat(o[:4], -1), torch.cat(o[4:], -1)], -1))
            return torch.stack([torch.stack(stems[:3]), torch.stack(stems[3:])]).reshape(1, s.S, s.T, -1)

    norm_class = type(model.final_norm)
    before = attend.Attend.forward, norm_class.forward
    core = Core(model, FRAMES).eval()
    x = torch.zeros(1, FRAMES, (FFT // 2 + 1) * 4, dtype=torch.float64)
    tmp = Path(str(path) + ".fp32")
    with torch.no_grad():
        torch.onnx.export(core, (x,), str(tmp), dynamo=False, opset_version=17, input_names=["x"], output_names=["mask"])
    attend.Attend.forward, norm_class.forward = before
    lower(tmp, path)
    tmp.unlink()


def lower(src, dst):
    """fp32 -> fp16, fp64 -> fp32, everywhere in the graph."""
    import onnx, numpy as np
    from onnx import numpy_helper as nh, TensorProto as TP

    m = onnx.load(str(src))
    g = m.graph
    to = {TP.FLOAT: TP.FLOAT16, TP.DOUBLE: TP.FLOAT}

    def low(t):
        if t.data_type in to:
            a = nh.to_array(t)
            a = np.clip(a, -65504, 65504).astype(np.float16) if t.data_type == TP.FLOAT else a.astype(np.float32)
            t.CopyFrom(nh.from_array(a, t.name))

    for t in g.initializer:
        low(t)
    for n in g.node:
        for a in n.attribute:
            if a.type == onnx.AttributeProto.TENSOR:
                low(a.t)
            if n.op_type == "Cast" and a.name == "to" and a.i in to:
                a.i = to[a.i]
    for v in list(g.input) + list(g.output):
        t = v.type.tensor_type
        t.elem_type = to.get(t.elem_type, t.elem_type)
    del g.value_info[:]
    part = str(dst) + ".part"
    onnx.save(m, part)
    os.replace(part, dst)


def main():
    import onnxruntime as ort
    import torch

    model, mix, out, size, fade = sys.argv[1], np.load(sys.argv[2], mmap_mode="r"), Path(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
    opt = ort.SessionOptions()
    opt.log_severity_level = 3
    opt.enable_cpu_mem_arena = False
    s = ort.InferenceSession(
        model, opt, providers=[("WebGpuExecutionProvider", {"storageBufferCacheMode": "bucket"}), "CPUExecutionProvider"]
    )
    if s.get_providers()[0] != "WebGpuExecutionProvider":
        sys.exit(2)
    w = torch.hann_window(FFT)
    n = mix.shape[1]
    starts = list(range(0, max(n - fade, 1), size - fade))
    for k, at in enumerate(starts):
        part = np.array(mix[:, at : at + size])
        length = part.shape[1]
        part = torch.from_numpy(np.pad(part, ((0, 0), (0, size - length))))
        X = torch.stft(part, FFT, HOP, FFT, window=w, return_complex=True)  # [2, f, t]
        x = torch.view_as_real(X).permute(2, 1, 0, 3).reshape(1, FRAMES, -1)
        y = s.run(None, {"x": x.numpy()})[0].astype(np.float32)
        if not np.isfinite(y).all():
            sys.exit(3)  # a driver that computes nonsense: the CPU takes over
        M = torch.view_as_complex(torch.from_numpy(y.reshape(STEMS, FRAMES, FFT // 2 + 1, 2, 2)).permute(0, 3, 2, 1, 4).contiguous())
        r = torch.istft((X * M).reshape(STEMS * 2, FFT // 2 + 1, -1), FFT, HOP, FFT, window=w, length=size).reshape(STEMS, 2, -1)
        tmp = out / ("%03d.part.npy" % k)
        np.save(tmp, r[..., :length].numpy())
        os.replace(tmp, out / ("%03d.npy" % k))
        print(
            json.dumps({"step": "voice", "state": "run", "p": round((k + 1) / len(starts), 3), "msg": "Taking the voice out"}),
            flush=True,
        )


if __name__ == "__main__":
    main()
