# -*- coding: utf-8 -*-
"""WordShot 角色语音后处理（可选构建脚本，把 TTS 原始输出转成游戏用语音）。

输入：gen_voice.py 产出的 24 kHz 单声道 16-bit WAV（<raw>/<hero>/<event>.wav）
输出：audio/voice/<hero>/<event>.wav —— 48 kHz / 立体声 / 16-bit PCM，去首尾静音（20 ms 窗口 RMS 门限），
      峰值归一到 -1.5 dBFS（硬限幅保护），首尾 4 ms / 12 ms 淡入淡出；同时写 report JSON。

用法（在仓库根目录）:
  python -X utf8 tools/audio/finalize_voice.py --raw _raw/voice --out audio/voice --report logs/voice_report.json
"""
import argparse
import io
import json
import math
import os
import sys
import wave

import numpy as np

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

TARGET_PEAK_DB = -1.5
OUT_RATE = 48000
SILENCE_REL_DB = -38.0   # 20 ms RMS below (peak - 38 dB) counts as silence
WIN = 0.020
MAX_DUR = 5.5


def read_wav(path):
    with wave.open(path, "rb") as w:
        ch, sw, sr, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    if sw != 2:
        raise ValueError("expected 16-bit PCM: %s" % path)
    a = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    if ch > 1:
        a = a.reshape(-1, ch).mean(axis=1)
    return a, sr


def trim(a, sr):
    if a.size == 0:
        return a
    win = max(1, int(sr * WIN))
    nwin = a.size // win
    if nwin > 0:
        rms = np.sqrt(np.mean(a[: nwin * win].reshape(nwin, win) ** 2, axis=1))
        peak = float(np.max(np.abs(a)))
        gate = max(peak * (10 ** (SILENCE_REL_DB / 20.0)), 1e-4)
        idx = np.where(rms >= gate)[0]
        if idx.size > 0:
            a = a[max(0, idx[0] * win - int(sr * 0.015)): min(a.size, (idx[-1] + 1) * win + int(sr * 0.050))]
    return a


def resample_to(a, sr_in, sr_out):
    # 24 kHz -> 48 kHz: exact 2x polyphase interpolation with a 31-tap windowed-sinc low-pass
    # (signal is band-limited to 12 kHz, so half-band filtering at the new rate is clean).
    if sr_in == sr_out or a.size == 0:
        return a
    ratio = float(sr_out) / float(sr_in)
    if abs(ratio - 2.0) < 1e-6:
        z = np.zeros(a.size * 2, dtype=np.float64)
        z[0::2] = a
        n = np.arange(-32, 33)
        h = np.sinc(n * 0.5) * np.hanning(65)
        h /= h.sum()
        return np.convolve(z, h, mode="same") * 2.0
    n_out = int(round(a.size * ratio))
    x_old = np.linspace(0.0, 1.0, a.size, endpoint=False)
    x_new = np.linspace(0.0, 1.0, n_out, endpoint=False)
    return np.interp(x_new, x_old, a)


def process(a, sr):
    a = trim(a, sr)
    a = resample_to(a, sr, OUT_RATE)
    if a.size > int(OUT_RATE * MAX_DUR):
        a = a[: int(OUT_RATE * MAX_DUR)]
    peak = float(np.max(np.abs(a))) if a.size else 0.0
    if peak > 1e-9:
        a = a * (10 ** (TARGET_PEAK_DB / 20.0) / peak)
    # fades: 4 ms in / 12 ms out
    n_in = min(a.size, int(OUT_RATE * 0.004))
    n_out = min(a.size, int(OUT_RATE * 0.012))
    if n_in > 0:
        a[:n_in] *= np.linspace(0.0, 1.0, n_in)
    if n_out > 0:
        a[-n_out:] *= np.linspace(1.0, 0.0, n_out)
    # hard ceiling at -1.0 dBFS (safety; target peak already -1.5 dBFS)
    ceil = 10 ** (-1.0 / 20.0)
    a = np.clip(a, -ceil, ceil)
    return a


def write_wav(path, a, sr):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    stereo = np.empty(a.size * 2, dtype=np.float64)
    stereo[0::2] = a
    stereo[1::2] = a
    pcm = np.clip(np.round(stereo * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--report", default="")
    args = ap.parse_args()
    rep = []
    bad = []
    for hero in sorted(os.listdir(args.raw)):
        hd = os.path.join(args.raw, hero)
        if not os.path.isdir(hd):
            continue
        for fn in sorted(os.listdir(hd)):
            if not fn.endswith(".wav"):
                continue
            ev = fn[:-4]
            a, sr = read_wav(os.path.join(hd, fn))
            raw_sec = a.size / float(sr) if sr else 0.0
            b = process(a, sr)
            outp = os.path.join(args.out, hero, fn)
            write_wav(outp, b, OUT_RATE)
            peak_db = 20 * math.log10(max(float(np.max(np.abs(b))) if b.size else 0.0, 1e-9))
            rms_db = 20 * math.log10(max(float(np.sqrt(np.mean(b * b))) if b.size else 0.0, 1e-9))
            sec = b.size / float(OUT_RATE)
            ok = 0.35 <= sec <= 5.0 and abs(peak_db - TARGET_PEAK_DB) <= 0.6
            if not ok:
                bad.append("%s/%s" % (hero, ev))
            rep.append({"hero": hero, "event": ev, "raw_sec": round(raw_sec, 2), "sec": round(sec, 3), "peak_db": round(peak_db, 2), "rms_db": round(rms_db, 2), "ok": ok})
    if args.report:
        os.makedirs(os.path.dirname(args.report), exist_ok=True)
        io.open(args.report, "w", encoding="utf-8").write(json.dumps({"target_peak_db": TARGET_PEAK_DB, "items": rep, "bad": bad}, ensure_ascii=False, indent=1))
    print("FINALIZE_VOICE count=%d bad=%d" % (len(rep), len(bad)), flush=True)
    for r in rep:
        print("  %-8s %-12s raw=%5.2fs out=%5.3fs peak=%6.2fdB rms=%6.2fdB %s" % (r["hero"], r["event"], r["raw_sec"], r["sec"], r["peak_db"], r["rms_db"], "" if r["ok"] else "BAD"), flush=True)
    return 0 if len(bad) == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
