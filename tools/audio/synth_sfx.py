# -*- coding: utf-8 -*-
"""WORD SHOT — synthesize all 14 SFX with numpy only (optional build script; needs numpy).

Output: audio/sfx/<name>.wav — 48 kHz / stereo / 16-bit PCM, peak normalized to -1.5 dBFS,
short fade-in to avoid clicks. Fully deterministic (seeded).

Usage (from the repo root):
  python -X utf8 tools/audio/synth_sfx.py --out audio/sfx --report logs/sfx_report.json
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

SR = 48000
TARGET_PEAK_DB = -1.5


def t_axis(dur):
    return np.arange(int(dur * SR), dtype=np.float64) / SR


def env_ad(t, attack, decay, hold=0.0):
    e = np.where(t < attack, t / max(attack, 1e-6), np.exp(-(t - attack - hold) * decay / max(attack + hold, 1e-6) * 0.0 + 0.0))
    e = np.minimum(t / max(attack, 1e-6), 1.0) * np.exp(-np.maximum(t - attack, 0.0) * decay)
    return e


def adsr(t, a, d, s, r, dur):
    e = np.ones_like(t)
    e = np.where(t < a, t / max(a, 1e-6), e)
    dec = (t >= a) & (t < a + d)
    e = np.where(dec, 1.0 - (1.0 - s) * (t - a) / max(d, 1e-6), e)
    e = np.where(t >= a + d, s, e)
    rel = t > (dur - r)
    e = np.where(rel, e * np.maximum(0.0, (dur - t) / max(r, 1e-6)), e)
    return e


def sine(f, t, phase=0.0):
    return np.sin(2.0 * np.pi * f * t + phase)


def sweep(f0, f1, t, curve=1.0):
    # frequency glide f0 -> f1 over the signal duration
    u = (t / max(t[-1], 1e-6)) ** curve
    f = f0 + (f1 - f0) * u
    return np.sin(2.0 * np.pi * np.cumsum(f) / SR)


def square(f, t, duty=0.5):
    return np.where((f * t) % 1.0 < duty, 1.0, -1.0)


def saw(f, t, harmonics=16, rolloff=2400.0):
    out = np.zeros_like(t)
    for k in range(1, harmonics + 1):
        if k * f > SR * 0.42:
            break
        out += (1.0 / k) * math.exp(-k * f / rolloff) * np.sin(2.0 * np.pi * k * f * t)
    return out


def noise(n, seed, highpass=0.0, lowpass=0.0):
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    if highpass > 0:
        X *= 1.0 / (1.0 + (highpass / np.maximum(freqs, 1.0)) ** 4)
    if lowpass > 0:
        X *= 1.0 / (1.0 + (freqs / lowpass) ** 4)
    return np.fft.irfft(X, n)


def pad_to(sig, dur):
    n = int(dur * SR)
    out = np.zeros(n)
    m = min(n, len(sig))
    out[:m] = sig[:m]
    return out


def blend(out, sig, start_sec, gain=1.0):
    s = int(start_sec * SR)
    m = min(len(sig), len(out) - s)
    if m > 0:
        out[s:s + m] += sig[:m] * gain


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    return out


def stereo(sig_l, sig_r=None, width=0.0, delay_ms=0.0):
    if sig_r is None:
        sig_r = sig_l
    if width > 0.0:
        # simple Haas/pan shimmer: blend a slightly delayed, inverted blend of the other channel
        d = int(SR * delay_ms / 1000.0)
        a = np.concatenate([np.zeros(d), sig_l])[:len(sig_l)] if d > 0 else sig_l
        sig_l2 = (1.0 - width) * sig_l + width * a
        sig_r2 = (1.0 - width) * sig_r - width * 0.6 * a
        return np.stack([sig_l2, sig_r2], axis=1)
    return np.stack([sig_l, sig_r], axis=1)


# ------------------------------------------------------------------ individual SFX

def sfx_shot():
    t = t_axis(0.32)
    body = sweep(1250.0, 140.0, t, curve=0.35) * np.exp(-t * 13.0) * 0.9
    click = noise(len(t), 11, highpass=2200.0) * np.exp(-t * 180.0) * 0.8
    zap = np.sin(2 * np.pi * 2200.0 * t) * np.exp(-t * 42.0) * 0.35
    sub = sweep(160.0, 48.0, t, curve=0.5) * np.exp(-t * 9.0) * 0.6
    return mix(body, click, zap, sub)


def sfx_hit_correct():
    # bright ascending 3-note arp + sparkle
    parts = []
    for i, f in enumerate([784.0, 1046.5, 1318.5]):
        t = t_axis(0.45)
        e = np.exp(-t * 7.0)
        tone = (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * f * 2.0 * t) + 0.18 * np.sin(2 * np.pi * f * 3.0 * t)) * e
        parts.append(pad_to(np.concatenate([np.zeros(int(i * 0.055 * SR)), tone]), 0.55))
    spark = noise(int(0.25 * SR), 21, highpass=6000.0) * np.exp(-t_axis(0.25) * 22.0) * 0.20
    return mix(*parts, pad_to(spark, 0.55))


def sfx_wrong():
    t = t_axis(0.42)
    # buzzy descending double tone
    a = square(196.0, t, 0.5) * 0.35 + np.sin(2 * np.pi * 196.0 * t) * 0.5
    a *= np.exp(-t * 8.5)
    b = square(146.8, t, 0.5) * 0.35 + np.sin(2 * np.pi * 146.8 * t) * 0.5
    b *= np.exp(-t * 7.5)
    gate = (np.floor(t * 26.0) % 2 == 0).astype(np.float64)
    body = a * gate
    second = np.concatenate([np.zeros(int(0.16 * SR)), b])[:len(t)]
    thud = sweep(120.0, 55.0, t, 0.5) * np.exp(-t * 16.0) * 0.6
    return pad_to(mix(body, second * 0.9, thud), 0.5)


def sfx_damage():
    t = t_axis(0.75)
    boom = sweep(150.0, 38.0, t, 0.5) * np.exp(-t * 6.5) * 1.0
    crunch = noise(len(t), 31, lowpass=1800.0) * np.exp(-t * 12.0) * 0.85
    alarm = (square(880.0, t, 0.5) * 0.25 + square(660.0, t, 0.5) * 0.22) * np.exp(-t * 5.0) * (np.sin(2 * np.pi * 11.0 * t) > -0.2)
    return mix(boom, crunch, alarm * 0.8)


def sfx_reload():
    # two mechanical clicks + rising servo
    def click(seed, f):
        t = t_axis(0.09)
        return noise(len(t), seed, highpass=1500.0) * np.exp(-t * 70.0) * 0.9 + np.sin(2 * np.pi * f * t) * np.exp(-t * 55.0) * 0.7
    t3 = t_axis(0.36)
    servo = sweep(240.0, 720.0, t3, 0.8) * adsr(t3, 0.02, 0.05, 0.7, 0.12, 0.36) * 0.35
    servo += np.sin(2 * np.pi * 180.0 * t3) * adsr(t3, 0.01, 0.05, 0.5, 0.1, 0.36) * 0.22
    out = np.zeros(int(0.62 * SR))
    c1 = click(41, 1900.0)
    c2 = click(43, 1300.0)
    out[:len(c1)] += c1
    blend(out, c1, 0.06, 0.55)
    blend(out, servo, 0.24, 1.0)
    blend(out, c2, 0.50, 1.0)
    return out


def sfx_round_start():
    # two-tone sonar ping + whoosh
    out = np.zeros(int(0.8 * SR))
    for i, f in enumerate([660.0, 990.0]):
        t = t_axis(0.5)
        tone = (np.sin(2 * np.pi * f * t) + 0.3 * np.sin(2 * np.pi * f * 2.0 * t)) * np.exp(-t * 9.0)
        blend(out, tone, i * 0.14, 0.8 if i == 0 else 1.0)
    t_w = t_axis(0.45)
    whoosh = noise(len(t_w), 51, highpass=500.0, lowpass=5200.0) * np.sin(np.pi * t_w / 0.45) ** 2 * 0.22
    out[:len(whoosh)] += whoosh
    return out


def sfx_combo():
    # short rising 4-step chime
    out = np.zeros(int(0.5 * SR))
    for i, f in enumerate([1046.5, 1174.7, 1318.5, 1568.0]):
        t = t_axis(0.22)
        tone = (np.sin(2 * np.pi * f * t) + 0.25 * np.sin(2 * np.pi * f * 2.0 * t)) * np.exp(-t * 16.0)
        blend(out, tone, i * 0.055, 0.8)
    return out


def sfx_perfect():
    # triumphant chord sparkle: C-E-G-C + airy shimmer
    out = np.zeros(int(1.1 * SR))
    for f, amp in [(523.25, 0.55), (659.25, 0.5), (783.99, 0.5), (1046.5, 0.6)]:
        t = t_axis(0.9)
        tone = (np.sin(2 * np.pi * f * t) + 0.3 * np.sin(2 * np.pi * f * 2.0 * t) + 0.2 * np.sin(2 * np.pi * f * 3.0 * t)) * np.exp(-t * 5.0)
        out[:len(tone)] += tone * amp * 0.55
    t = t_axis(1.0)
    sh = noise(len(t), 61, highpass=7000.0) * np.exp(-t * 8.0) * (0.5 + 0.5 * np.sin(2 * np.pi * 18.0 * t)) * 0.18
    out[:len(sh)] += sh
    return out


def sfx_record():
    # fanfare arpeggio + bell
    out = np.zeros(int(1.2 * SR))
    for i, f in enumerate([523.25, 659.25, 783.99, 1046.5, 1318.5]):
        t = t_axis(0.32)
        tone = (np.sin(2 * np.pi * f * t) + 0.4 * np.sin(2 * np.pi * f * 2.0 * t) + 0.2 * np.sin(2 * np.pi * f * 3.0 * t)) * np.exp(-t * 10.0)
        blend(out, tone, i * 0.085, 0.75)
    t_b = t_axis(0.8)
    bell = (np.sin(2 * np.pi * 1568.0 * t_b) + 0.5 * np.sin(2 * np.pi * 2349.0 * t_b)) * np.exp(-t_b * 5.0)
    blend(out, bell, 0.42, 0.45)
    return out


def sfx_ui_move():
    t = t_axis(0.11)
    return (np.sin(2 * np.pi * 880.0 * t) + 0.3 * np.sin(2 * np.pi * 1320.0 * t)) * np.exp(-t * 38.0)


def sfx_ui_confirm():
    out = np.zeros(int(0.34 * SR))
    for i, f in enumerate([659.25, 987.77]):
        t = t_axis(0.22)
        tone = (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * f * 2.0 * t)) * np.exp(-t * 15.0)
        blend(out, tone, i * 0.075, 0.9)
    return out


def sfx_game_over():
    # descending minor phrase
    out = np.zeros(int(1.7 * SR))
    for i, (f, d) in enumerate([(392.0, 0.42), (349.23, 0.42), (311.13, 0.42), (261.63, 0.9)]):
        t = t_axis(d)
        tone = (saw(f, t, 8, 1400.0) * 0.6 + np.sin(2 * np.pi * f * t) * 0.6) * adsr(t, 0.015, 0.12, 0.55, 0.18, d)
        blend(out, tone, i * 0.30, 0.6)
    return out


def sfx_shield_break():
    # glassy shatter + shimmering downward sweep
    t = t_axis(0.6)
    glass = noise(len(t), 71, highpass=3500.0) * np.exp(-t * 16.0) * 0.7
    shim = sweep(2400.0, 520.0, t, 0.7) * np.exp(-t * 7.5) * 0.6
    ping = np.sin(2 * np.pi * 1760.0 * t) * np.exp(-t * 18.0) * 0.5
    return mix(glass, shim, ping)


def sfx_word_whoosh():
    t = t_axis(0.42)
    n = noise(len(t), 81, highpass=350.0, lowpass=4200.0)
    env = np.sin(np.pi * np.minimum(t / 0.42, 1.0)) ** 1.5
    return n * env * 0.8


SFX = [
    ("shot", sfx_shot, 0.32, 0.05),
    ("hit_correct", sfx_hit_correct, 0.55, 0.06),
    ("wrong", sfx_wrong, 0.5, 0.04),
    ("damage", sfx_damage, 0.75, 0.05),
    ("reload", sfx_reload, 0.62, 0.03),
    ("round_start", sfx_round_start, 0.8, 0.05),
    ("combo", sfx_combo, 0.5, 0.05),
    ("perfect", sfx_perfect, 1.1, 0.06),
    ("record", sfx_record, 1.2, 0.06),
    ("ui_move", sfx_ui_move, 0.11, 0.0),
    ("ui_confirm", sfx_ui_confirm, 0.34, 0.05),
    ("game_over", sfx_game_over, 1.7, 0.06),
    ("shield_break", sfx_shield_break, 0.6, 0.05),
    ("word_whoosh", sfx_word_whoosh, 0.42, 0.0),
]


def write_wav(path, x, sr=SR):
    x = np.clip(x, -1.0, 1.0)
    pcm = np.round(x * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(x.shape[1])
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "audio", "sfx"))
    ap.add_argument("--report", default="")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    rep = []
    for name, fn, dur, fade_in in SFX:
        sig = fn()
        n = max(len(sig), int(dur * SR))
        x = np.zeros(n)
        x[:len(sig)] = sig[:n]
        # 3 ms fade-in, 15 ms fade-out
        ni = max(1, int(0.003 * SR))
        no = max(1, int(0.015 * SR))
        x[:ni] *= np.linspace(0.0, 1.0, ni)
        x[-no:] *= np.linspace(1.0, 0.0, no)
        ch = stereo(x, np.roll(x, int(0.0025 * SR)), width=0.22, delay_ms=0.0)
        peak = float(np.max(np.abs(ch)))
        if peak > 1e-9:
            ch = ch * (10 ** (TARGET_PEAK_DB / 20.0) / peak)
        path = os.path.join(a.out, name + ".wav")
        write_wav(path, ch)
        sec = len(ch) / float(SR)
        rep.append({"name": name, "sec": round(sec, 3), "peak_db": TARGET_PEAK_DB, "bytes": os.path.getsize(path)})
        print("SFX %-14s %.3fs peak=%.1fdB bytes=%d" % (name, sec, TARGET_PEAK_DB, os.path.getsize(path)), flush=True)
    if a.report:
        os.makedirs(os.path.dirname(a.report), exist_ok=True)
        io.open(a.report, "w", encoding="utf-8").write(json.dumps({"sr": SR, "target_peak_db": TARGET_PEAK_DB, "items": rep}, ensure_ascii=False, indent=1))
    print("SFX_SYNTH_DONE count=%d" % len(rep), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
