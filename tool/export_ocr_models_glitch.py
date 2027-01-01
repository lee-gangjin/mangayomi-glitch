"""Build the on-device OCR model packages (PP-OCRv5 mobile detector + Hayai OCR v2.7 Supernova).

usage: export_ocr_models_glitch.py <work dir> [--skip-convert] [--onnx-only]
  work/apple-20.zip   det.mlmodelc + nova_prefill.mlmodelc + nova_decode.mlmodelc (fp16, fixed shapes)
  work/android-21.zip det.onnx + nova_prefill.onnx + nova_decode.onnx (fp16 weights, float32 I/O, fixed shapes,
                      HTP-safe: norms square after a per-row max division and the tanh GELU has no x^3, so every
                      tensor stays inside the fp16 range on QNN HTP; no Div with a static operand, which the
                      ONNX Runtime 1.29 QNN EP turns into an fp16 Reciprocal tensor with a float32 buffer)
  --onnx-only         skip the Core ML conversion (no coremltools / xcrun); apple-20 is not rebuilt
  work/catalog.json   entries for lib/services/upscale/model_catalog_glitch.dart
  work/converted/nova_*.mlpackage  specification without weights, copied to assets/ocr_spec_glitch for on-device compilation

Requires: python 3.12, torch, transformers, coremltools>=9, onnx, onnxruntime, onnx2torch, huggingface_hub, xcrun (macOS).
Fixed shapes: 256 patches, 128 vision tokens, 256 KV slots (see lib/services/translate/device_ocr_glitch.dart).
"""
import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

import numpy as np

N_VIS, L_VIS, C = 256, 128, 256
DET_W, DET_H = 1088, 1536
NOVA = "JustANormalTinkerer/hayai-ocr-v2.7-supernova"
DET_URL = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/det/ch_PP-OCRv5_det_mobile.onnx"
DET_SHA256 = "4d97c44a20d30a81aad087d6a396b08f786c4635742afc391f6621f5c6ae78ae"
LICENSE = """PP-OCRv5 mobile text detector: PaddlePaddle/PaddleOCR, Apache License 2.0 (ONNX export by RapidAI/RapidOCR).
Hayai OCR v2.7 Supernova: JustANormalTinkerer/hayai-ocr-v2.7-supernova, Apache License 2.0.
SigLIP2 vision encoder weights: Google, Apache License 2.0.
Converted for Mangayomi Glitch with fixed shapes and fp16 weights; see tool/export_ocr_models_glitch.py.
"""


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fetch_detector(work):
    target = work / "ch_PP-OCRv5_det_mobile.onnx"
    if not target.is_file() or sha256(target) != DET_SHA256:
        with urllib.request.urlopen(DET_URL, timeout=120) as response:
            target.write_bytes(response.read())
        assert sha256(target) == DET_SHA256, "detector checksum mismatch"
    return target


def convert(work, onnx_only=False):
    if not onnx_only:
        import coremltools as ct
        from onnx2torch import convert as onnx_to_torch
    import onnx
    import torch
    import torch.nn.functional as F
    from onnxruntime.transformers.float16 import convert_float_to_float16
    from transformers import AutoModel

    sys.path.insert(0, str(work))
    export_script = work / "export_hayai_onnx.py"
    if not export_script.is_file():
        with urllib.request.urlopen(f"https://huggingface.co/{NOVA}-onnx/resolve/main/export_hayai_onnx.py", timeout=120) as r:
            export_script.write_bytes(r.read())
    import export_hayai_onnx as eh
    from export_hayai_onnx import HayaiDecodeONNX, HayaiPrefillONNX, _onnx_rope_2d

    def _gelu_erf(x):
        return 0.5 * x * (1 + torch.erf(x * 0.7071067811865476))

    class Prefill(torch.nn.Module):
        def __init__(self, inner):
            super().__init__()
            self.inner = inner

        def forward(self, pixel_values, pos_embeds, bos_ids, vis_attn_mask, unshuffle_idx, dw_idx9, cf_mask, dec_vis_mask, bos_mask, cos_vis, sin_vis):
            m = self.inner
            b, n_vis, d_vis = pixel_values.shape
            x_vis = F.linear(pixel_values, m.patch_w, m.patch_b) + pos_embeds
            enc_states = []
            for v_ly in m.vis_layers:
                if m.has_df:
                    enc_states.append(x_vis)
                x_vis = v_ly(x_vis, vis_attn_mask)
            x_vis = eh._onnx_ln(x_vis, m.post_ln_w, m.post_ln_b, m.eps_vis)
            idx4 = unshuffle_idx.unsqueeze(-1).expand(-1, -1, d_vis)
            gathered = torch.gather(x_vis, 1, idx4).view(b, -1, 4, d_vis)
            tokens = gathered.permute(0, 1, 3, 2).reshape(b, -1, d_vis * 4)
            h = eh._onnx_ln(tokens, m.pj_norm_w, m.pj_norm_b, m.pj_norm_eps)
            h = F.linear(_gelu_erf(F.linear(h, m.pj_w1)), m.pj_w2)
            d_mod = h.shape[-1]
            if m.has_dw:
                idx9 = dw_idx9.unsqueeze(-1).expand(-1, -1, d_mod)
                g9 = torch.gather(h, 1, idx9).view(b, -1, 9, d_mod)
                h = g9[:, :, 4, :] + (g9 * m.dw_w[None, None, :, :]).sum(dim=2) + m.dw_b[None, None, :]
            if m.has_cf:
                h_cf = eh._onnx_rms(h, m.cf_norm_w, m.cf_norm_eps)
                qkv = F.linear(h_cf, m.cf_wqkv).view(b, -1, 3, m.cf_n_heads, m.cf_d_head)
                q, k, v = qkv[:, :, 0].transpose(1, 2), qkv[:, :, 1].transpose(1, 2), qkv[:, :, 2].transpose(1, 2)
                s = torch.matmul(q, k.transpose(-1, -2)) * (m.cf_d_head ** -0.5) + cf_mask
                a = torch.matmul(F.softmax(s, dim=-1), v).transpose(1, 2).reshape(b, -1, d_mod)
                h = h + F.linear(a, m.cf_wo_gated)
            vis_emb = eh._onnx_rms(h, m.pj_out_w, m.pj_out_eps)
            depth_res = None
            if m.has_df:
                projected = []
                for s_enc, nw in zip(enc_states, m.df_norms_w):
                    pooled = torch.gather(s_enc, 1, idx4).view(b, -1, 4, d_vis).mean(dim=2)
                    projected.append(F.linear(eh._onnx_rms(pooled, nw, m.df_eps), m.df_wo))
                p_stack = torch.stack(projected, dim=0)
                mixed = torch.einsum("jl,lbmd->jbmd", m.df_alpha, p_stack)
                depth_res = (mixed * m.df_gamma[:, None, None, :]).unbind(0)
            x = torch.cat([vis_emb, F.embedding(bos_ids, m.emb_w)], dim=1)
            cos_bos, sin_bos = m.cos_bos.expand(b, 1, 32), m.sin_bos.expand(b, 1, 32)
            cos_all, sin_all = torch.cat([cos_vis, cos_bos], dim=1), torch.cat([sin_vis, sin_bos], dim=1)
            ks, vs = [], []
            for li, d_ly in enumerate(m.dec_layers):
                if depth_res is not None:
                    x = torch.cat([x[:, :-1] + depth_res[li], x[:, -1:]], dim=1)
                x, k_t, v_t = d_ly.forward_prefill(x, dec_vis_mask, bos_mask, cos_all, sin_all, cos_bos, sin_bos)
                ks.append(k_t)
                vs.append(v_t)
            logits = F.linear(eh._onnx_rms(x[:, :1, :], m.final_norm_w, m.final_norm_eps), m.head_w)[:, 0, :]
            k, v = torch.stack(ks, 0), torch.stack(vs, 0)
            pad = C - k.shape[3]
            return logits, F.pad(k, (0, 0, 0, pad)), F.pad(v, (0, 0, 0, pad))

    class Decode(torch.nn.Module):
        def __init__(self, inner):
            super().__init__()
            self.inner = inner

        def forward(self, input_ids, cos_step, sin_step, attn_bias, slot, k_cache, v_cache):
            m = self.inner
            x = F.embedding(input_ids, m.emb_w)
            ks, vs = [], []
            for li, ly in enumerate(m.dec_layers):
                qd, kvd = ly.hq * ly.dh, ly.hkv * ly.dh
                xn = eh._onnx_rms(x, ly.attn_norm_w, ly.eps_a)
                if ly.is_last:
                    q_raw = F.linear(xn, ly.w_q).view(1, 1, ly.hq, ly.dh)
                    kv = F.linear(xn, ly.w_kv)
                    k_raw = kv[..., :kvd].view(1, 1, ly.hkv, ly.dh)
                    v_cur = kv[..., kvd:].view(1, 1, ly.hkv, ly.dh).transpose(1, 2)
                else:
                    qkv = F.linear(xn, ly.w_qkv)
                    q_raw = qkv[..., :qd].view(1, 1, ly.hq, ly.dh)
                    k_raw = qkv[..., qd:qd + kvd].view(1, 1, ly.hkv, ly.dh)
                    v_cur = qkv[..., qd + kvd:].view(1, 1, ly.hkv, ly.dh).transpose(1, 2)
                q = _onnx_rope_2d(eh._onnx_rms(q_raw, ly.q_norm_w, ly.eps_q), cos_step, sin_step)
                k_cur = _onnx_rope_2d(eh._onnx_rms(k_raw, ly.k_norm_w, ly.eps_k), cos_step, sin_step).transpose(1, 2)
                k_all = k_cache[li] + slot * k_cur
                v_all = v_cache[li] + slot * v_cur
                q_g = q[:, 0].view(1, ly.hkv, ly.g, ly.dh)
                scores = torch.matmul(q_g, k_all.transpose(-1, -2)) * (ly.dh ** -0.5) + attn_bias
                o = torch.matmul(F.softmax(scores, dim=-1), v_all).reshape(1, 1, qd)
                x = ly._ffn(x + F.linear(o, ly.w_o))
                ks.append(k_all)
                vs.append(v_all)
            logits = F.linear(eh._onnx_rms(x, m.final_norm_w, m.final_norm_eps), m.head_w)[:, 0, :]
            return logits, torch.stack(ks, 0), torch.stack(vs, 0)

    def strip_alias(ep):
        g = ep.graph_module.graph
        for node in list(g.nodes):
            if node.op == "call_function" and "alias" in str(node.target):
                node.replace_all_uses_with(node.args[0])
                g.erase_node(node)
        g.lint()
        ep.graph_module.recompile()
        return ep


    def _safe_rms(x, w, eps=1e-6):
        xf = x.float()
        m = (xf.abs().amax(dim=-1, keepdim=True) / 64.0).clamp_min(1.0)
        xs = xf / m
        var = (xs * xs).mean(dim=-1, keepdim=True) + eps * (m * m).pow(-1.0)
        return (xs * var.clamp_min(1e-7).pow(-0.5) * w.float()).to(x.dtype)

    def _safe_ln(x, w, b, eps=1e-6):
        xf = x.float()
        m = (xf.abs().amax(dim=-1, keepdim=True) / 64.0).clamp_min(1.0)
        xs = xf / m
        ds = xs - xs.mean(dim=-1, keepdim=True)
        var = (ds * ds).mean(dim=-1, keepdim=True) + eps * (m * m).pow(-1.0)
        out = ds * var.clamp_min(1e-7).pow(-0.5) * w.float()
        if b is not None:
            out = out + b.float()
        return out.to(x.dtype)

    def _safe_gelu(x):
        xc = x.clamp(-10.0, 10.0)
        return 0.5 * x * (1 + torch.tanh(0.7978845608028654 * xc * (1 + 0.044715 * xc * xc)))

    def _safe_vit_forward(self, x, attn_mask):
        b, _, d = x.shape
        hd = d // self.H
        h = _safe_ln(x, self.ln1_w, self.ln1_b, self.eps)
        qkv = F.linear(h, self.w_qkv, self.b_qkv).view(b, -1, 3, self.H, hd)
        q, k, v = qkv[:, :, 0].transpose(1, 2), qkv[:, :, 1].transpose(1, 2), qkv[:, :, 2].transpose(1, 2)
        scores = torch.matmul(q, k.transpose(-1, -2)) * (hd ** -0.5) + attn_mask
        probs = F.softmax(scores.float(), dim=-1).to(x.dtype)
        a = torch.matmul(probs, v).transpose(1, 2).reshape(b, -1, d)
        x = x + F.linear(a, self.w_o, self.b_o)
        h2 = _safe_ln(x, self.ln2_w, self.ln2_b, self.eps)
        return x + F.linear(_safe_gelu(F.linear(h2, self.fc1_w, self.fc1_b)), self.fc2_w, self.fc2_b)

    def htp_safe():
        eh._onnx_ln, eh._onnx_rms = _safe_ln, _safe_rms
        eh._ViTBlockONNX.forward = _safe_vit_forward

    out = work / "converted"
    out.mkdir(exist_ok=True)
    model = AutoModel.from_pretrained(NOVA, trust_remote_code=True).eval().cpu().float()
    vm = getattr(model.vision_encoder, "vision_model", model.vision_encoder)
    pos = vm.embeddings.position_embedding.weight.detach().cpu().float().numpy().astype(np.float32)
    (out / "pos_embedding.bin").write_bytes(pos.tobytes())
    from transformers import AutoTokenizer
    tokenizer = AutoTokenizer.from_pretrained(NOVA)
    vocab = [""] * len(tokenizer)
    for token, index in tokenizer.get_vocab().items():
        if index < len(vocab):
            vocab[index] = token
    (out / "vocab.json").write_text(json.dumps(vocab, ensure_ascii=False))
    (out / "config.json").write_text(json.dumps({
        "n_vis": N_VIS, "l_vis": L_VIS, "cache": C, "text_rope_offset": float(getattr(model.decoder, "text_rope_offset", 64.0)),
        "bos": tokenizer.bos_token_id, "eos": tokenizer.eos_token_id, "pad": tokenizer.pad_token_id, "det": [DET_W, DET_H],
    }))
    (out / "LICENSE.txt").write_text(LICENSE)

    prefill = Prefill(HayaiPrefillONNX(model).eval()).eval()
    decode = Decode(HayaiDecodeONNX(model).eval()).eval()
    pv, pe = torch.randn(1, N_VIS, 768), torch.randn(1, N_VIS, 768)
    bos = torch.full((1, 1), tokenizer.bos_token_id, dtype=torch.int32)
    pargs = (pv, pe, bos, torch.zeros(1, 1, 1, N_VIS), torch.zeros(1, L_VIS * 4, dtype=torch.int32), torch.zeros(1, L_VIS * 9, dtype=torch.int32),
             torch.zeros(1, 8, L_VIS, L_VIS), torch.zeros(1, 1, 1, L_VIS), torch.zeros(1, 1, 1, L_VIS + 1), torch.zeros(1, L_VIS, 32), torch.zeros(1, L_VIS, 32))
    pnames = ["pixel_values", "pos_embeds", "bos_ids", "vis_attn_mask", "unshuffle_idx", "dw_idx9", "cf_mask", "dec_vis_mask", "bos_mask", "cos_vis", "sin_vis"]
    dargs = (torch.ones(1, 1, dtype=torch.int32), torch.zeros(1, 1, 32), torch.zeros(1, 1, 32), torch.zeros(1, 1, 1, C), torch.zeros(1, 1, C, 1),
             torch.zeros(12, 1, 2, C, 64), torch.zeros(12, 1, 2, C, 64))
    dnames = ["input_ids", "cos_step", "sin_step", "attn_bias", "slot", "k_cache", "v_cache"]

    class IntInputs(torch.nn.Module):
        def __init__(self, inner, ints):
            super().__init__()
            self.inner, self.ints = inner, ints

        def forward(self, *args):
            return self.inner(*[a.long() if i in self.ints else a for i, a in enumerate(args)])

    det = fetch_detector(work)
    shutil.copy(det, out / "det.onnx")
    if not onnx_only:
        with torch.no_grad():
            largs = tuple(a.long() if a.dtype == torch.int32 else a for a in pargs)
            ep = strip_alias(torch.export.export(prefill, largs).run_decompositions({}))
            ml = ct.convert(ep, inputs=[ct.TensorType(name=n, shape=tuple(a.shape), dtype=np.int32 if a.dtype == torch.int64 else np.float32) for n, a in zip(pnames, largs)],
                            outputs=[ct.TensorType(name="logits", dtype=np.float32), ct.TensorType(name="k_cache", dtype=np.float16), ct.TensorType(name="v_cache", dtype=np.float16)],
                            minimum_deployment_target=ct.target.iOS17, compute_precision=ct.precision.FLOAT16, convert_to="mlprogram")
            ml.save(str(out / "nova_prefill.mlpackage"))
            largs = tuple(a.long() if a.dtype == torch.int32 else a for a in dargs)
            ep = strip_alias(torch.export.export(decode, largs).run_decompositions({}))
            ml = ct.convert(ep, inputs=[ct.TensorType(name=n, shape=tuple(a.shape), dtype=np.int32 if a.dtype == torch.int64 else (np.float16 if n.endswith("cache") else np.float32)) for n, a in zip(dnames, largs)],
                            outputs=[ct.TensorType(name="logits", dtype=np.float32), ct.TensorType(name="k_cache_out", dtype=np.float16), ct.TensorType(name="v_cache_out", dtype=np.float16)],
                            minimum_deployment_target=ct.target.iOS17, compute_precision=ct.precision.FLOAT16, convert_to="mlprogram")
            ml.save(str(out / "nova_decode.mlpackage"))
            det_torch = onnx_to_torch(str(det)).eval()
            x = torch.rand(1, 3, DET_H, DET_W)
            ml = ct.convert(torch.jit.trace(det_torch, x), inputs=[ct.TensorType(name="x", shape=(1, 3, DET_H, DET_W), dtype=np.float32)],
                            outputs=[ct.TensorType(name="prob", dtype=np.float32)], minimum_deployment_target=ct.target.iOS17,
                            compute_precision=ct.precision.FLOAT16, convert_to="mlprogram")
            ml.save(str(out / "det.mlpackage"))
    htp_safe()
    with torch.no_grad():
        torch.onnx.export(IntInputs(prefill, {2, 4, 5}), pargs, str(out / "nova_prefill.fp32.onnx"), opset_version=17, dynamo=False,
                          input_names=pnames, output_names=["logits", "k_cache", "v_cache"], do_constant_folding=True)
        torch.onnx.export(IntInputs(decode, {0}), dargs, str(out / "nova_decode.fp32.onnx"), opset_version=17, dynamo=False,
                          input_names=dnames, output_names=["logits", "k_cache_out", "v_cache_out"], do_constant_folding=True)
        for name in ("nova_prefill", "nova_decode"):
            m16 = convert_float_to_float16(onnx.load(str(out / f"{name}.fp32.onnx")), keep_io_types=True,
                                           op_block_list=["Range", "Resize", "Clip", "Where", "Pow", "ReduceMean", "LayerNormalization"])
            onnx.save(m16, str(out / f"{name}.onnx"))
            (out / f"{name}.fp32.onnx").unlink()
    if onnx_only:
        return out
    for name in ("det", "nova_prefill", "nova_decode"):
        compiled = out / f"{name}.mlmodelc"
        shutil.rmtree(compiled, ignore_errors=True)
        subprocess.run(["xcrun", "coremlcompiler", "compile", str(out / f"{name}.mlpackage"), str(out)], check=True)
        shutil.rmtree(out / f"{name}.mlpackage" / "Data" / "com.apple.CoreML" / "weights")
    return out


def package(out, work):
    common = ["config.json", "vocab.json", "pos_embedding.bin", "LICENSE.txt"]
    bundles = {
        "apple-20": common + sorted(str(p.relative_to(out)) for name in ("det", "nova_prefill", "nova_decode") for p in (out / f"{name}.mlmodelc").rglob("*") if p.is_file()),
        "android-21": common + ["det.onnx", "nova_prefill.onnx", "nova_decode.onnx"],
    }
    if not (out / "det.mlmodelc").is_dir():
        del bundles["apple-20"]
    catalog = {}
    for name, files in bundles.items():
        target = work / f"{name}.zip"
        with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for path in sorted(files):
                info = zipfile.ZipInfo(path, (2026, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                archive.writestr(info, (out / path).read_bytes())
        catalog[name] = {
            "size": target.stat().st_size, "sha256": sha256(target),
            "files": {path: {"size": (out / path).stat().st_size, "sha256": sha256(out / path)} for path in sorted(files)},
        }
        print(f"{target.name}: {target.stat().st_size / 1e6:.1f} MB")
    (work / "catalog.json").write_text(json.dumps(catalog, indent=2) + "\n")
    return catalog


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("work", type=Path)
    parser.add_argument("--skip-convert", action="store_true")
    parser.add_argument("--onnx-only", action="store_true")
    args = parser.parse_args()
    args.work.mkdir(parents=True, exist_ok=True)
    out = args.work / "converted" if args.skip_convert else convert(args.work, args.onnx_only)
    package(out, args.work)
