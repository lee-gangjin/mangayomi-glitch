"""Dump the Nova prefill inputs, rope tables and expected tokens of every text line on a page, replicating the Dart
preprocessing of lib/services/translate/device_ocr_glitch.dart with the ONNX bundle on the ONNX Runtime CPU EP.
The android PageOcrBenchGlitchTest reads this directory from /data/local/tmp/ocr/<name>/.
usage: python3 tool/dump_ocr_inputs_glitch.py <unzipped android-21 dir> <page png> <output dir> [--blocks]
--blocks groups the regions into speech bubbles like groupOcrRectsGlitch and dumps one crop per readable bubble instead of one per line.
needs: pip install onnxruntime numpy pillow scipy
"""
import json
import math
import os
import sys

import numpy as np
import onnxruntime as ort
from PIL import Image
from scipy import ndimage

P, NPATCH, LVIS, CACHE = 16, 256, 128, 256
DET_W, DET_H = 1088, 1536
FREQS = np.array([1 / 10000 ** ((2 * i) / 32) for i in range(16)])


def det_input(img):
    w, h = img.size
    scale = min(DET_W / w, DET_H / h)
    rw = max(32, int(w * scale) // 32 * 32)
    rh = max(32, int(h * scale) // 32 * 32)
    small = np.asarray(img.resize((rw, rh), Image.BILINEAR), dtype=np.float32) / 255
    x = np.ones((1, 3, DET_H, DET_W), np.float32)
    x[0, :, :rh, :rw] = ((small - 0.5) / 0.5).transpose(2, 0, 1)
    return x, rw, rh


def db_boxes(prob, w, h, width, height, thresh=0.3, box_thresh=0.5, unclip=1.6):
    mask = (prob > thresh).astype(np.uint8)
    dil = mask.copy()
    dil[:, 1:] |= mask[:, :-1]
    dil[1:, :] |= mask[:-1, :]
    dil[1:, 1:] |= mask[:-1, :-1]
    lab, _ = ndimage.label(dil, structure=np.ones((3, 3)))
    cores, boxes = [], []
    for sl in ndimage.find_objects(lab):
        y0, y1, x0, x1 = sl[0].start, sl[0].stop - 1, sl[1].start, sl[1].stop - 1
        bw, bh = x1 - x0 + 1.0, y1 - y0 + 1.0
        if min(bw, bh) < 3 or prob[y0:y1 + 1, x0:x1 + 1].mean() < box_thresh:
            continue
        d = bw * bh * unclip / (2 * (bw + bh))
        ex0, ey0, ex1, ey1 = x0 - d, y0 - d, x1 + 1 + d, y1 + 1 + d
        if min(ex1 - ex0, ey1 - ey0) < 5:
            continue
        cores.append([x0, y0, x1 + 1, y1 + 1])
        boxes.append([ex0, ey0, ex1, ey1])
    for i in range(len(boxes)):
        for j in range(i + 1, len(boxes)):
            a, b, ca, cb = boxes[i], boxes[j], cores[i], cores[j]
            if a[0] >= b[2] or b[0] >= a[2] or a[1] >= b[3] or b[1] >= a[3]:
                continue
            for k in range(2):
                o = 1 - k
                if ca[o] >= cb[o + 2] or cb[o] >= ca[o + 2]:
                    continue
                if ca[k + 2] <= cb[k]:
                    mid = (ca[k + 2] + cb[k]) / 2
                    a[k + 2], b[k] = min(a[k + 2], mid), max(b[k], mid)
                elif cb[k + 2] <= ca[k]:
                    mid = (cb[k + 2] + ca[k]) / 2
                    b[k + 2], a[k] = min(b[k + 2], mid), max(a[k], mid)
    sx, sy = width / w, height / h
    out = []
    for ex0, ey0, ex1, ey1 in boxes:
        r = [min(max(ex0 * sx, 0), width), min(max(ey0 * sy, 0), height), min(max(ex1 * sx, 0), width), min(max(ey1 * sy, 0), height)]
        if r[2] - r[0] >= 3 and r[3] - r[1] >= 3:
            out.append(r)
    return out


def naflex(height, width, max_patches=NPATCH, min_patches=64, max_scale=4.0):
    def size(s):
        return max(P, math.ceil(height * s / P) * P), max(P, math.ceil(width * s / P) * P)

    def search(lo, hi, limit):
        while hi - lo >= 1e-5:
            mid = 0.5 * (lo + hi)
            th, tw = size(mid)
            if (th // P) * (tw // P) <= limit:
                lo = mid
            else:
                hi = mid
        return lo

    s = search(1e-5, max_scale, max_patches)
    th, tw = size(s)
    if (th // P) * (tw // P) < min_patches:
        s = search(s, 100.0, min(min_patches, max_patches))
        th, tw = size(s)
    return th, tw, th // P, tw // P


def antialias(out, n):
    scale = n / out
    inv = 1 / scale if scale > 1 else 1.0
    w = np.zeros((out, n), np.float32)
    for i in range(out):
        c = scale * (i + 0.5)
        for j in range(n):
            w[i, j] = max(0.0, 1 - abs(j + 0.5 - c) * inv)
        w[i] /= max(w[i].sum(), 1e-12)
    return w


def pos_embeds(grid, nh, nw):
    side = round(math.sqrt(grid.shape[0]))
    g = grid.reshape(side, side, 768)
    o = np.einsum("jw,iwd->ijd", antialias(nw, side), np.einsum("ih,hwd->iwd", antialias(nh, side), g)).reshape(nh * nw, 768)
    out = np.zeros((NPATCH, 768), np.float32)
    out[:nh * nw] = o
    return out


def prefill_inputs(rgb, nh, nw, grid, bos):
    a = rgb.reshape(nh, P, nw, P, 3).transpose(0, 2, 1, 3, 4).reshape(nh * nw, P * P * 3).astype(np.float32) * (2 / 255) - 1
    pixels = np.zeros((NPATCH, 768), np.float32)
    pixels[:nh * nw] = a
    ho, wo = (nh + 1) // 2, (nw + 1) // 2
    lens = ho * wo
    q = np.arange(LVIS)
    oy, ox = q // max(wo, 1), q % max(wo, 1)
    rank = np.maximum(wo - 1 - ox, 0) * ho + oy
    y0, y1 = np.minimum(oy * 2, nh - 1), np.minimum(oy * 2 + 1, nh - 1)
    x0, x1 = np.minimum(ox * 2, nw - 1), np.minimum(ox * 2 + 1, nw - 1)
    unshuffle = np.stack([y0 * nw + x0, y0 * nw + x1, y1 * nw + x0, y1 * nw + x1], 1).reshape(-1).astype(np.int32)
    sy = np.stack([np.maximum(oy - 1, 0), np.minimum(oy, ho - 1), np.minimum(oy + 1, ho - 1)], 1)
    sx = np.stack([np.maximum(ox - 1, 0), np.minimum(ox, wo - 1), np.minimum(ox + 1, wo - 1)], 1)
    dw9 = np.clip((sy[:, :, None] * max(wo, 1) + sx[:, None, :]).reshape(-1), 0, LVIS - 1).astype(np.int32)
    valid = q < lens
    dec_mask = np.where(valid, 0, -10000).astype(np.float32)
    cos, sin = np.zeros((LVIS, 32), np.float32), np.zeros((LVIS, 32), np.float32)
    ay = np.where(valid[:, None], oy[:, None] * FREQS[None], 0)
    ax = np.where(valid[:, None], ox[:, None] * FREQS[None], 0)
    cos[:, :16], sin[:, :16], cos[:, 16:], sin[:, 16:] = np.cos(ay), np.sin(ay), np.cos(ax), np.sin(ax)
    vq, vk = valid[:, None], valid[None, :]
    horiz = ((q[:, None] >= q[None, :]) & vk) | (~vq & (q[None, :] == 0))
    vert = ((rank[:, None] >= rank[None, :]) & vk) | (~vq & (q[None, :] == 0))
    cf = np.zeros((8, LVIS, LVIS), np.float32)
    cf[:4], cf[4:] = np.where(horiz, 0, -10000), np.where(vert, 0, -10000)
    vis = np.zeros(NPATCH, np.float32)
    vis[nh * nw:] = -10000
    return {
        "pixel_values": pixels[None], "pos_embeds": pos_embeds(grid, nh, nw)[None],
        "bos_ids": np.array([[bos]], np.int32), "vis_attn_mask": vis.reshape(1, 1, 1, -1),
        "unshuffle_idx": unshuffle[None], "dw_idx9": dw9[None], "cf_mask": cf[None],
        "dec_vis_mask": dec_mask.reshape(1, 1, 1, -1), "bos_mask": np.append(dec_mask, 0).astype(np.float32).reshape(1, 1, 1, -1),
        "cos_vis": cos[None], "sin_vis": sin[None],
    }, lens


def group_rects(rects, width, height):
    groups = [(list(r), r[3] - r[1] > (r[2] - r[0]) * 1.5, [i]) for i, r in enumerate(rects)]
    groups.sort(key=lambda g: (0 if g[1] else 1, -g[0][0] if g[1] else g[0][1]))
    changed = True
    while changed:
        changed = False
        for i in range(len(groups)):
            a, vertical, items = groups[i]
            for j in range(i + 1, len(groups)):
                b, other_vertical, other_items = groups[j]
                if vertical != other_vertical:
                    continue
                axis, cross = (1, 0) if vertical else (0, 1)
                overlap = min(a[axis + 2], b[axis + 2]) - max(a[axis], b[axis])
                length = min(a[axis + 2] - a[axis], b[axis + 2] - b[axis])
                thickness = min(rects[k][cross + 2] - rects[k][cross] for k in items + other_items)
                gap = max(a[cross], b[cross]) - min(a[cross + 2], b[cross + 2])
                if overlap < length * 0.6 or gap > thickness * 0.6 or gap < -thickness * 0.5:
                    continue
                merged = [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])]
                if (merged[2] - merged[0]) * (merged[3] - merged[1]) > width * height * 0.12:
                    continue
                groups[i] = (merged, vertical, items + other_items)
                del groups[j]
                changed = True
                break
            if changed:
                break
    out = []
    for r, vertical, items in groups:
        key = (lambda k: (-rects[k][0], rects[k][1])) if vertical else (lambda k: (rects[k][1], rects[k][0]))
        out.append((r, vertical, sorted(items, key=key)))
    return out


def block_readable(vertical, members, max_chars=96):
    chars = 0.0
    for m in members:
        cross = (m[2] - m[0]) if vertical else (m[3] - m[1])
        along = (m[3] - m[1]) if vertical else (m[2] - m[0])
        chars += along / cross
    return chars <= max_chars


def read_units(rects, width, height, blocks):
    if not blocks:
        return rects
    units = []
    for rect, vertical, members in group_rects(rects, width, height):
        if len(members) == 1 or block_readable(vertical, [rects[m] for m in members]):
            units.append(rect)
        else:
            units.extend(rects[m] for m in members)
    return units


def main(bundle, page, out, blocks=False):
    os.makedirs(out, exist_ok=True)
    cfg = json.load(open(f"{bundle}/config.json"))
    grid = np.fromfile(f"{bundle}/pos_embedding.bin", np.float32).reshape(-1, 768)
    so = ort.SessionOptions()
    so.intra_op_num_threads = 4
    det, pre, dec = (ort.InferenceSession(f"{bundle}/{n}.onnx", so) for n in ("det", "nova_prefill", "nova_decode"))
    img = Image.open(page).convert("RGB")
    W, H = img.size
    x, rw, rh = det_input(img)
    prob = det.run(None, {"x": x})[0].reshape(DET_H, DET_W)[:rh, :rw]
    rects = read_units(db_boxes(prob, rw, rh, W, H), W, H, blocks)
    meta = {"lines": [], "bos": cfg["bos"], "eos": cfg["eos"], "pad": cfg["pad"], "rects": rects, "rw": rw, "rh": rh, "width": W, "height": H}
    for li, r in enumerate(rects):
        pad = max(2.0, min(r[2] - r[0], r[3] - r[1]) * 0.08)
        crop = [max(0, math.floor(r[0] - pad)), max(0, math.floor(r[1] - pad)), min(W, math.ceil(r[2] + pad)), min(H, math.ceil(r[3] + pad))]
        th, tw, nh, nw = naflex(round(crop[3] - crop[1]), round(crop[2] - crop[0]))
        rgb = np.asarray(img.crop(crop).resize((tw, th), Image.BILINEAR), np.uint8)
        ins, lens = prefill_inputs(rgb, nh, nw, grid, cfg["bos"])
        for k, v in ins.items():
            if k != "bos_ids":
                np.ascontiguousarray(v).tofile(f"{out}/line{li}_{k}.bin")
        logits, k, v = pre.run(None, ins)
        token = int(np.argmax(logits))
        tokens = [token]
        mask = np.zeros(CACHE, np.float32)
        mask[:lens] = 1
        mask[LVIS] = 1
        for step in range(1, 128):
            if token in (cfg["eos"], cfg["pad"]):
                break
            slot = LVIS + step
            mask[slot] = 1
            tt = step + cfg["text_rope_offset"]
            logits, k, v = dec.run(None, {
                "input_ids": np.array([[token]], np.int32),
                "cos_step": np.tile(np.cos(tt * FREQS), 2).astype(np.float32).reshape(1, 1, 32),
                "sin_step": np.tile(np.sin(tt * FREQS), 2).astype(np.float32).reshape(1, 1, 32),
                "attn_bias": np.where(mask > 0, 0, -10000).astype(np.float32).reshape(1, 1, 1, CACHE),
                "slot": (np.arange(CACHE) == slot).astype(np.float32).reshape(1, 1, CACHE, 1), "k_cache": k, "v_cache": v})
            token = int(np.argmax(logits))
            tokens.append(token)
        meta["lines"].append({"lens": lens, "tokens": tokens})
    for name, fn in (("cos", np.cos), ("sin", np.sin)):
        np.stack([np.tile(fn((s + cfg["text_rope_offset"]) * FREQS), 2) for s in range(128)]).astype(np.float32).tofile(f"{out}/{name}.bin")
    img.save(f"{out}/page.png")
    json.dump(meta, open(f"{out}/meta.json", "w"))
    print(len(rects), "lines dumped to", out)


if __name__ == "__main__":
    main(*sys.argv[1:4], blocks="--blocks" in sys.argv[4:])
