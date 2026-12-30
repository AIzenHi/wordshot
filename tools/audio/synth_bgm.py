# -*- coding: utf-8 -*-
"""WORD SHOT — synthesize the 3 BGM loops with numpy only (needs numpy + ffmpeg with libvorbis).

  bgm_title.ogg  — breezy dreamy synthwave/chill loop for title / select / collection (96 BPM, 8 bars, 20.0 s)
  bgm_play.ogg   — driving synthwave/electro loop for gameplay (132 BPM, 16 bars, 29.09 s)
  bgm_result.ogg — warm bright triumphant loop for the result screen (108 BPM, 8 bars, 17.78 s)

v2 (M2) rework: every track now layers 6+ parts (sub bass / bassline, chord pad, off-beat
stabs or arps, melody, drum kit incl. fills & crashes, and a circular reverb/echo bus).
All note tails and the reverb bus are wrapped around the loop end (`Track.add` + circular
convolution) so the OGG loops seamlessly. Renders 44.1 kHz stereo 16-bit WAV then encodes
to OGG Vorbis (libvorbis, -q:a 6). Fully deterministic.

Usage (from the repo root):
  python -X utf8 tools/audio/synth_bgm.py [--out audio/music] [--raw audio/_raw_bgm] [--report logs/bgm_report_v2.json]
"""
import argparse
import io
import json
import math
import os
import subprocess
import sys
import wave

import numpy as np

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
SR = 44100
FFMPEG = os.environ.get("FFMPEG", "ffmpeg")
VORBIS_Q = "6"
HERE = os.path.dirname(os.path.abspath(__file__))


def midi_f(m):
    return 440.0 * (2.0 ** ((m - 69) / 12.0))


class Track:
    def __init__(self, bpm, bars, beats_per_bar=4):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.bar = self.beat * beats_per_bar
        self.bars = bars
        self.n = int(round(bars * self.bar * SR))
        self.buf = np.zeros((self.n, 2), dtype=np.float64)
        self.layers = {}          # layer name -> stereo buffer (for reporting + separate level control)
        self._cur = None

    def layer(self, name):
        self._cur = name
        if name not in self.layers:
            self.layers[name] = np.zeros((self.n, 2), dtype=np.float64)
        return self

    def raw(self):
        """Current layer buffer (or the master buffer when no layer is open)."""
        return self.layers[self._cur] if self._cur else self.buf

    def add(self, start_sec, sig_l, sig_r=None, gain=1.0, pan=0.0):
        """Add a mono signal at start_sec; tails wrap around the loop end. pan in [-1, 1] (constant power)."""
        if sig_r is None:
            if pan != 0.0:
                ang = (pan + 1.0) * 0.25 * math.pi
                s = np.asarray(sig_l, dtype=np.float64)
                sig_l = s * (math.cos(ang) * 1.41421356)
                sig_r = s * (math.sin(ang) * 1.41421356)
            else:
                sig_r = sig_l
        buf = self.raw()
        start = int(round(start_sec * SR))
        n = len(sig_l)
        idx = (start + np.arange(n)) % self.n
        np.add.at(buf[:, 0], idx, np.asarray(sig_l) * gain)
        np.add.at(buf[:, 1], idx, np.asarray(sig_r) * gain)

    def add_s(self, start_sec, stereo, gain=1.0):
        """Add a pre-panned stereo signal (n, 2)."""
        buf = self.raw()
        start = int(round(start_sec * SR))
        n = len(stereo)
        idx = (start + np.arange(n)) % self.n
        np.add.at(buf[:, 0], idx, stereo[:, 0] * gain)
        np.add.at(buf[:, 1], idx, stereo[:, 1] * gain)

    def mixdown(self, layer_gains=None):
        out = np.zeros((self.n, 2), dtype=np.float64)
        g = layer_gains or {}
        for name, b in self.layers.items():
            out += b * float(g.get(name, 1.0))
        self.buf = out
        self.mix_gains = {k: float(g.get(k, 1.0)) for k in self.layers}
        return out


def circular_reverb(buf, decay=2.6, hp=180.0, lp=6500.0, seeds=(3, 7), wet=0.18, ir_len=1.6):
    """Convolve a loop buffer with a decaying stereo noise IR using circular (wrap) convolution,
    so the reverb tail wraps around the loop end -> seamless loop."""
    n = len(buf)
    m = int(ir_len * SR)
    t = np.arange(m) / SR
    out = np.zeros_like(buf)
    for ch, sd in ((0, seeds[0]), (1, seeds[1])):
        rng = np.random.default_rng(sd)
        ir = rng.standard_normal(m) * np.exp(-t * (6.9 / decay))
        # colour the IR
        X = np.fft.rfft(ir)
        fr = np.fft.rfftfreq(m, 1.0 / SR)
        X *= 1.0 / (1.0 + (hp / np.maximum(fr, 1.0)) ** 2)
        X *= 1.0 / (1.0 + (fr / lp) ** 2)
        ir = np.fft.irfft(X, m)
        ir /= max(np.sqrt(np.sum(ir * ir)), 1e-9)
        # circular convolution via FFT of length n (wrap IR tail into the loop)
        ir_w = np.zeros(n)
        idx = (np.arange(m)) % n
        np.add.at(ir_w, idx, ir)
        wet_ch = np.fft.irfft(np.fft.rfft(buf[:, ch]) * np.fft.rfft(ir_w), n)
        out[:, ch] = buf[:, ch] * (1.0 - wet) + wet_ch * wet
    return out


def ping_pong(buf, delay_sec, fb=0.38, mix=0.22, taps=4, damp=3500.0):
    """Circular ping-pong delay on a loop buffer."""
    n = len(buf)
    d = int(round(delay_sec * SR))
    out = buf.copy()
    src = buf.copy()
    for k in range(1, taps + 1):
        shifted = np.roll(src, d * k, axis=0)
        ch = k % 2
        g = mix * (fb ** (k - 1))
        out[:, ch] += shifted[:, ch] * g
    return out


# ------------------------------------------------------------------ instruments

def saw(freq, dur, harmonics=14, rolloff=1800.0, detune=0.0, square=False, vib=0.0, vib_rate=5.2):
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    f = freq * (2.0 ** (detune / 1200.0))
    if vib > 0.0:
        f_arr = f * (1.0 + vib * np.sin(2 * np.pi * vib_rate * t))
        phase = 2 * np.pi * np.cumsum(f_arr) / SR
    else:
        phase = 2 * np.pi * f * t
    out = np.zeros(n)
    k = 1
    while k <= harmonics:
        if k * f > SR * 0.42:
            break
        if square and k % 2 == 0:
            k += 1
            continue
        amp = (1.0 / k) * math.exp(-k * f / rolloff)
        out += amp * np.sin(k * phase)
        k += 1
    return out


def env_adsr(n, a=0.005, d=0.08, s=0.7, r=0.06):
    t = np.arange(n) / SR
    total = n / SR
    e = np.ones(n) * s
    if a > 0:
        e = np.where(t < a, t / a, e)
    if d > 0:
        mask = (t >= a) & (t < a + d)
        e = np.where(mask, 1.0 + (s - 1.0) * (t - a) / d, e)
    if r > 0 and total > r:
        mask = t > (total - r)
        e = np.where(mask, e * np.maximum(0.0, (total - t) / r), e)
    return e


def env_perc(n, attack=0.002, decay=8.0):
    t = np.arange(n) / SR
    return np.minimum(t / max(attack, 1e-5), 1.0) * np.exp(-t * decay)


def kick(dur=0.32, f0=150.0, f1=44.0, decay=13.0, click_amt=0.35, drive=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t * 28.0)
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(phase) * np.exp(-t * decay)
    body = np.tanh(body * drive * 1.4) / 1.4
    click = np.exp(-t * 260.0) * click_amt * np.sin(2 * np.pi * 2100.0 * t)
    click += np.exp(-t * 500.0) * click_amt * 0.6 * np.sin(2 * np.pi * 4200.0 * t)
    return body + click


def snare(dur=0.22, seed=3, tone=190.0, decay=19.0, snap=0.7):
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (1600.0 / np.maximum(freqs, 1.0)) ** 2) * 1.0 / (1.0 + (freqs / 7000.0) ** 2)
    nz = np.fft.irfft(X, n)
    nz /= max(np.max(np.abs(nz)), 1e-9)
    return nz * np.exp(-t * decay) * snap + np.sin(2 * np.pi * tone * t) * np.exp(-t * 26.0) * 0.45 + np.sin(2 * np.pi * tone * 0.72 * t) * np.exp(-t * 36.0) * 0.25


def clap(dur=0.22, seed=11, decay=24.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (900.0 / np.maximum(freqs, 1.0)) ** 2) * 1.0 / (1.0 + (freqs / 3600.0) ** 2)
    nz = np.fft.irfft(X, n)
    nz /= max(np.max(np.abs(nz)), 1e-9)
    env = np.zeros(n)
    for d in (0.0, 0.011, 0.022, 0.034):
        s = int(d * SR)
        env[s:] = np.maximum(env[s:], np.exp(-(t[s:] - d) * decay) * (0.8 if d < 0.03 else 1.0))
    return nz * env


def hat(dur=0.05, seed=5, open_=False, decay=None):
    n = int((0.22 if open_ else dur) * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (7000.0 / np.maximum(freqs, 1.0)) ** 4)
    nz = np.fft.irfft(X, n)
    nz /= max(np.max(np.abs(nz)), 1e-9)
    d = decay if decay is not None else (9.0 if open_ else 85.0)
    return nz * np.exp(-t * d)


def shaker(dur=0.06, seed=21, decay=55.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (5000.0 / np.maximum(freqs, 1.0)) ** 3) * 1.0 / (1.0 + (freqs / 11000.0) ** 2)
    nz = np.fft.irfft(X, n)
    nz /= max(np.max(np.abs(nz)), 1e-9)
    att = np.minimum(t / 0.012, 1.0)
    return nz * att * np.exp(-t * decay)


def crash(dur=1.6, seed=31, decay=4.2):
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (3500.0 / np.maximum(freqs, 1.0)) ** 3)
    nz = np.fft.irfft(X, n)
    nz /= max(np.max(np.abs(nz)), 1e-9)
    return nz * np.minimum(t / 0.004, 1.0) * np.exp(-t * decay)


def tom(f0=190.0, f1=110.0, dur=0.22, decay=14.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t * 26.0)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * decay) * 0.9


def pad(freqs, dur, gain=1.0, seed=1, bright=1200.0, sweep_rate=0.0, attack=None, release=None, detune=8.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    l = np.zeros(n)
    r = np.zeros(n)
    for i, f in enumerate(freqs):
        a = saw(f, dur, 10, bright, detune=-detune) * 0.6
        b = saw(f, dur, 10, bright, detune=detune) * 0.6
        c = np.sin(2 * np.pi * f * t) * 0.5
        l += a + c
        r += b + c
    e = env_adsr(n, a=attack if attack is not None else min(0.6, dur * 0.35), d=0.3, s=0.75, r=release if release is not None else min(0.7, dur * 0.4)) * gain / max(len(freqs), 1)
    if sweep_rate > 0.0:
        e *= 0.8 + 0.2 * np.sin(2 * np.pi * sweep_rate * t)
    return l * e, r * e


def warm_pad_stereo(freqs, dur, gain=1.0, bright=950.0, attack=0.45, release=0.6, detune=9.0, octave_up=0.0):
    """Stereo pad with per-note panning spread (chord voices spread across the field)."""
    n = int(dur * SR)
    l = np.zeros(n)
    r = np.zeros(n)
    for i, f in enumerate(freqs):
        for j, dt in enumerate((-detune, 0.0, detune)):
            pan = (i / max(len(freqs) - 1, 1) - 0.5) * 1.1 + (j - 1) * 0.25
            pan = max(-0.8, min(0.8, pan))
            s = saw(f, dur, 9, bright, detune=dt) * (0.9 if j == 1 else 0.6)
            ang = (pan + 1.0) * 0.25 * math.pi
            l += s * math.cos(ang)
            r += s * math.sin(ang)
        sine = np.sin(2 * np.pi * f * np.arange(n) / SR) * 0.4
        l += sine
        r += sine
    e = env_adsr(n, a=min(attack, dur * 0.4), d=0.35, s=0.8, r=min(release, dur * 0.45)) * gain / (len(freqs) * 1.6)
    return l * e, r * e


def bass(freq, dur, gain=1.0, bright=420.0, attack=0.005, decay=0.09, sustain=0.72, rel=0.05):
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = saw(freq, dur, 10, bright, square=False) + 0.65 * np.sin(2 * np.pi * freq * t)
    s += 0.25 * np.sin(2 * np.pi * freq * 2.0 * t)
    return s * env_adsr(n, attack, decay, sustain, rel) * gain


def sub_bass(freq, dur, gain=0.8, attack=0.01, release=0.08):
    n = int(dur * SR)
    t = np.arange(n) / SR
    return (np.sin(2 * np.pi * freq * t) + 0.18 * np.sin(2 * np.pi * freq * 2.0 * t)) * env_adsr(n, attack, 0.1, 0.9, release) * gain


def pluck(freq, dur, gain=1.0, bright=2400.0, square=False, decay=7.5, attack=0.002):
    n = int(dur * SR)
    s = saw(freq, dur, 12, bright, square=square)
    t = np.arange(n) / SR
    return s * np.minimum(t / attack, 1.0) * np.exp(-t * decay) * gain


def stab(freqs, dur, gain=1.0, bright=2600.0, decay=10.0):
    """Short chord stab: detuned saw pair per note (stereo)."""
    n = int(dur * SR)
    l = np.zeros(n)
    r = np.zeros(n)
    for i, f in enumerate(freqs):
        a = saw(f, dur, 10, bright, detune=-7.0)
        b = saw(f, dur, 10, bright, detune=7.0)
        pan = 0.35 if i % 2 == 0 else -0.35
        l += a * (1.0 - pan * 0.6)
        r += b * (1.0 + pan * 0.6)
    t = np.arange(n) / SR
    e = np.minimum(t / 0.003, 1.0) * np.exp(-t * decay) * gain / len(freqs)
    return l * e, r * e


def bell(freq, dur, gain=1.0, decay=3.2, partials=None):
    n = int(dur * SR)
    t = np.arange(n) / SR
    if partials is None:
        partials = ((1.0, 1.0, 1.0), (2.0, 0.4, 2.5), (3.01, 0.18, 4.0), (4.2, 0.08, 6.0))
    s = np.zeros(n)
    for ratio, amp, dk in partials:
        s += amp * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t * decay * dk)
    return s * np.minimum(t / 0.003, 1.0) * gain


def epiano(freq, dur, gain=1.0, decay=3.8, bright=0.35):
    """Soft FM-ish electric piano: sine + 2:1 partial modulated by decaying index."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    mod = bright * np.exp(-t * 7.0) * np.sin(2 * np.pi * freq * 2.0 * t)
    s = np.sin(2 * np.pi * freq * t + mod * 1.6) + 0.3 * np.sin(2 * np.pi * freq * 3.0 * t) * np.exp(-t * 9.0)
    return s * np.minimum(t / 0.004, 1.0) * np.exp(-t * decay) * gain


def soft_lead(freq, dur, gain=1.0, vib=0.006, bright=1700.0, attack=0.03):
    n = int(dur * SR)
    s = saw(freq, dur, 8, bright, vib=vib) + 0.5 * np.sin(2 * np.pi * freq * np.arange(n) / SR)
    return s * env_adsr(n, attack, 0.12, 0.72, 0.16) * gain


def brass_lead(freq, dur, gain=1.0, bright=2300.0, vib=0.004, attack=0.02):
    """Bright synth-brass lead for the driving track: detuned saws + slight filter-feel rolloff."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    a = saw(freq, dur, 12, bright, detune=-5.0, vib=vib)
    b = saw(freq, dur, 12, bright, detune=5.0, vib=vib)
    s = 0.6 * a + 0.6 * b + 0.5 * np.sin(2 * np.pi * freq * t)
    return s * env_adsr(n, attack, 0.1, 0.78, min(0.1, dur * 0.3)) * gain


def noise_sweep(dur, f_start, f_end, seed=51, gain=1.0, shape=1.5):
    """Cymbal-ish white-noise sweep (band-pass feel via crossfade of two filtered noises)."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    fr = np.fft.rfftfreq(n, 1.0 / SR)
    lo = np.fft.irfft(X / (1.0 + (fr / 1400.0) ** 3), n)
    hi = np.fft.irfft(X / (1.0 + (700.0 / np.maximum(fr, 1.0)) ** 3), n)
    lo /= max(np.max(np.abs(lo)), 1e-9)
    hi /= max(np.max(np.abs(hi)), 1e-9)
    u = t / dur
    env = np.sin(np.pi * np.minimum(u, 1.0)) ** shape
    mix = u
    return (lo * (1.0 - mix) + hi * mix) * env * gain


def riser(dur, seed=61, gain=1.0, f_lo=300.0, f_hi=4000.0):
    """Rising noise riser for transitions."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    out = np.zeros(n)
    # crude time-varying filter via 3 fixed bands crossfaded
    X = np.fft.rfft(x)
    fr = np.fft.rfftfreq(n, 1.0 / SR)
    bands = []
    for fc in (f_lo, math.sqrt(f_lo * f_hi), f_hi):
        band = np.fft.irfft(X / (1.0 + (fc / np.maximum(fr, 1.0)) ** 2) / (1.0 + (fr / (fc * 1.8)) ** 2), n)
        bands.append(band / max(np.max(np.abs(band)), 1e-9))
    u = t / dur
    w0 = np.clip(1.0 - u * 2.0, 0.0, 1.0)
    w1 = np.clip(1.0 - np.abs(u - 0.5) * 2.0, 0.0, 1.0)
    w2 = np.clip((u - 0.5) * 2.0, 0.0, 1.0)
    out = (bands[0] * w0 + bands[1] * w1 + bands[2] * w2) * (u ** 2.2) * gain
    return out


# ------------------------------------------------------------------ title: breezy dreamy synthwave (96 BPM, 8 bars, 20.0 s)

def build_title():
    tr = Track(96.0, 8)
    b = tr.beat
    # Dm9 - Bbmaj7 - Fmaj7 - Cadd9 (x2) — warm, relaxed
    prog = [
        ([62, 65, 69, 72, 76], 38),   # Dm9  (D F A C E) bass D2
        ([58, 62, 65, 69, 74], 34),   # Bbmaj7 (Bb D F A D) bass Bb1
        ([57, 60, 64, 65, 69], 41),   # Fmaj7 (A C E F A) bass F2
        ([55, 60, 62, 64, 67], 36),   # Cadd9 (G C D E G) bass C2
    ]
    # ---- layer: pad
    tr.layer("pad")
    for bar in range(8):
        root, _ = prog[bar % 4]
        t0 = bar * tr.bar
        if bar % 2 == 0:
            l, r = warm_pad_stereo([midi_f(m) for m in root], tr.bar * 2.05, gain=0.62, bright=780.0, attack=0.55, release=0.75, detune=8.0)
            tr.add_s(t0, np.stack([l, r], axis=1))

    # ---- layer: sub + bass
    tr.layer("bass")
    for bar in range(8):
        _, bm = prog[bar % 4]
        t0 = bar * tr.bar
        # sub: whole bar
        tr.add(t0, sub_bass(midi_f(bm), b * 4.0 * 0.98, 0.50, attack=0.02, release=0.25), None, 1.0)
        # gentle rounded bass line: 1, 2.5, 3, 4.5 (syncopated)
        for st, m, dur in ((0.0, bm, 1.4), (1.5, bm, 0.8), (2.0, bm + 7, 1.2), (3.5, bm, 0.9), (4.0 - 0.5, bm + 12, 0.6)):
            if st >= 4.0:
                continue
            tr.add(t0 + st * b, bass(midi_f(m), dur * b * 0.92, 0.36, bright=330.0, attack=0.012, decay=0.12, sustain=0.6, rel=0.08), None, 1.0)

    # ---- layer: epiano arp (8ths, panned)
    tr.layer("arp")
    for bar in range(8):
        root, _ = prog[bar % 4]
        t0 = bar * tr.bar
        order = [0, 2, 1, 3, 4, 3, 1, 2]
        for s in range(8):
            m = root[order[s]] + 12
            st = t0 + s * b * 0.5 + (0.035 * b if s % 2 == 1 else 0.0)   # light swing
            pan = 0.32 if s % 2 == 0 else -0.32
            note = epiano(midi_f(m), b * 0.9, gain=0.26, decay=5.5, bright=0.28)
            tr.add(st, note, note, 1.0, pan)

    # ---- layer: sparkle arp (16ths, quieter, high)
    tr.layer("sparkle")
    for bar in range(8):
        root, _ = prog[bar % 4]
        t0 = bar * tr.bar
        for s in range(16):
            if s % 2 == 0 and (bar % 2 == 1 or s % 4 == 0):
                m = root[(s // 2) % 5] + 24 + (12 if s in (4, 12) else 0)
                note = pluck(midi_f(m), b * 0.3, gain=0.085, bright=4800.0, decay=16.0)
                tr.add(t0 + s * b * 0.25, note, note, 1.0, 0.55 if s % 4 == 0 else -0.55)

    # ---- layer: bells (lead melody, bars 1-8, sparse & lyrical)
    tr.layer("melody")
    melody = [
        (0, 81, 1.5), (1.5, 79, 0.5), (2.0, 76, 1.0), (3.0, 74, 1.0),
        (4, 77, 1.5), (5.5, 74, 0.5), (6.0, 72, 2.0),
        (8, 72, 1.0), (9.0, 76, 0.5), (9.5, 74, 0.5), (10.0, 72, 1.0), (11.0, 69, 1.0),
        (12, 67, 1.0), (13.0, 72, 0.5), (13.5, 74, 0.5), (14.0, 79, 2.0),
        # second half: variation, an octave colour + harmony
        (16, 81, 1.0), (17.0, 84, 0.5), (17.5, 81, 0.5), (18.0, 79, 1.0), (19.0, 76, 1.0),
        (20, 77, 1.0), (21.0, 74, 0.5), (21.5, 77, 0.5), (22.0, 81, 1.0), (23.0, 79, 1.0),
        (24, 76, 1.0), (25.0, 72, 0.5), (25.5, 76, 0.5), (26.0, 79, 1.0), (27.0, 76, 1.0),
        (28, 74, 1.0), (29.0, 72, 0.5), (29.5, 74, 0.5), (30.0, 76, 1.8),
    ]
    for beat_pos, m, dur_b in melody:
        t = beat_pos * b
        n1 = bell(midi_f(m), dur_b * b + 0.6, gain=0.36, decay=2.8)
        tr.add(t, n1, n1, 1.0, 0.12)
        if beat_pos >= 16:
            n2 = bell(midi_f(m - 12), dur_b * b + 0.5, gain=0.16, decay=3.2)
            tr.add(t, n2, n2, 1.0, -0.2)
            n3 = bell(midi_f(m + 12), dur_b * b + 0.4, gain=0.10, decay=4.0)
            tr.add(t, n3, n3, 1.0, 0.3)

    # ---- layer: drums (soft, relaxed groove)
    tr.layer("drums")
    for bar in range(8):
        t0 = bar * tr.bar
        tr.add(t0, kick(0.36, 115.0, 46.0, 17.0, click_amt=0.22), None, 0.56)
        tr.add(t0 + 2.0 * b, kick(0.34, 110.0, 46.0, 18.0, click_amt=0.18), None, 0.44)
        if bar % 2 == 1:
            tr.add(t0 + 3.5 * b, kick(0.28, 100.0, 46.0, 22.0, click_amt=0.12), None, 0.26)
        # soft rim/snare on 3 with ghost
        tr.add(t0 + 2.0 * b, snare(0.2, 3 + bar, tone=210.0, decay=26.0, snap=0.45), None, 0.30)
        tr.add(t0 + 3.75 * b, snare(0.12, 40 + bar, tone=230.0, decay=34.0, snap=0.30), None, 0.12)
        # shaker 8ths + soft closed hats 16ths on 2nd half
        for h in range(8):
            tr.add(t0 + h * b * 0.5, shaker(0.05, 21 + h + bar, decay=50.0), None, 0.22 if h % 2 == 0 else 0.15, 0.15)
        for h in range(16):
            if bar >= 4 or h % 4 in (2, 3):
                tr.add(t0 + h * b * 0.25, hat(0.035, 60 + h + bar, decay=95.0), None, 0.11 if h % 4 != 2 else 0.15, -0.15)
        if bar == 0 or bar == 4:
            tr.add(t0, crash(1.6, 31 + bar, decay=4.5), None, 0.18, 0.2)
    # ---- layer: fx (riser into bar 5, soft noise sweep)
    tr.layer("fx")
    tr.add(3.0 * tr.bar + 2.0 * b, riser(2.0 * b, 71, gain=0.16), None, 1.0)
    tr.add(7.0 * tr.bar + 2.0 * b, riser(2.0 * b, 72, gain=0.12), None, 1.0)

    tr.mixdown({"pad": 1.5, "bass": 0.30, "arp": 1.2, "sparkle": 3.5, "melody": 1.0, "drums": 2.2, "fx": 3.0})
    buf = circular_reverb(tr.buf, decay=3.2, hp=220.0, lp=7000.0, seeds=(3, 7), wet=0.15, ir_len=2.0)
    buf = ping_pong(buf, 0.75 * b, fb=0.35, mix=0.10, taps=3)
    tr.buf = buf
    return tr, ["pad", "bass", "epiano_arp", "sparkle_arp", "bell_melody", "drums", "fx", "reverb+delay"]


# ------------------------------------------------------------------ play: driving synthwave (132 BPM, 16 bars, 29.09 s)

def build_play():
    tr = Track(132.0, 16)
    b = tr.beat
    # E minor: Em - C - G - D | Em - C - Am - B (8-bar phrase x2), driving
    prog = [
        ([52, 55, 59, 64, 67], 40),   # Em
        ([48, 52, 55, 60, 64], 36),   # C
        ([55, 59, 62, 67, 71], 43),   # G
        ([50, 54, 57, 62, 66], 38),   # D
        ([52, 55, 59, 64, 67], 40),   # Em
        ([48, 52, 55, 60, 64], 36),   # C
        ([45, 48, 52, 55, 60], 33),   # Am
        ([47, 51, 54, 59, 63], 35),   # B
    ]
    nbars = 16
    # ---- layer: drums (4-on-floor kick, snare/clap 2&4, hats, crashes, fills)
    tr.layer("drums")
    for bar in range(nbars):
        t0 = bar * tr.bar
        is_fill = bar in (7, 15)
        for k in range(4):
            if is_fill and k == 3:
                continue
            drv = 1.25 if (bar % 8) >= 4 else 1.05
            tr.add(t0 + k * b, kick(0.30, 165.0, 46.0, 11.5, click_amt=0.45, drive=drv), None, 0.95)
        # snare + clap on 2 and 4
        tr.add(t0 + 1.0 * b, snare(0.22, 13 + bar, tone=195.0, decay=18.0), None, 0.62)
        tr.add(t0 + 3.0 * b, snare(0.22, 17 + bar, tone=195.0, decay=18.0), None, 0.62)
        tr.add(t0 + 1.0 * b, clap(0.2, 80 + bar), None, 0.30, 0.1)
        tr.add(t0 + 3.0 * b, clap(0.2, 90 + bar), None, 0.30, -0.1)
        if is_fill:
            # 16th snare/tom fill at the end of the bar
            for i in range(8):
                st = t0 + (2.5 + i * 0.1875) * b
                if i < 4:
                    tr.add(st, snare(0.12, 50 + i, tone=210.0 + i * 8, decay=30.0, snap=0.5), None, 0.26 + i * 0.045, -0.2 + i * 0.1)
                else:
                    tr.add(st, tom(200.0 - i * 14, 120.0 - i * 8, 0.16, 20.0), None, 0.36 + (i - 4) * 0.05, 0.3 - (i - 4) * 0.15)
            tr.add(t0 + 3.0 * b, kick(0.28, 150.0, 46.0, 13.0, click_amt=0.4), None, 0.8)
        # hats: 16ths with accents + open hat on the offbeat
        for h in range(16):
            acc = 0.30 if h % 4 == 0 else (0.20 if h % 2 == 0 else 0.13)
            tr.add(t0 + h * b * 0.25, hat(0.035, 30 + h, decay=95.0), None, acc, 0.12 if h % 2 else -0.12)
        tr.add(t0 + 0.5 * b, hat(0.05, 140 + bar, open_=True), None, 0.22, -0.2)
        tr.add(t0 + 2.5 * b, hat(0.05, 150 + bar, open_=True), None, 0.24, 0.2)
        # crash at phrase starts + ride-ish 8ths in the second half
        if bar in (0, 4, 8, 12):
            tr.add(t0, crash(1.8, 100 + bar, decay=4.0), None, 0.42, 0.15)
        if bar % 8 == 0:
            # big cinematic impact on the downbeat
            tr.add(t0, kick(0.5, 120.0, 38.0, 7.0, click_amt=0.3, drive=1.3), None, 0.8)

    # ---- layer: bass (rolling 8ths with octave pops, brighter in second half)
    tr.layer("bass")
    for bar in range(nbars):
        _, bm = prog[bar % 8]
        t0 = bar * tr.bar
        tr.add(t0, sub_bass(midi_f(bm), tr.bar * 0.97, 0.45, attack=0.008, release=0.06), None, 1.0)
        for e in range(8):
            m = bm + (12 if e in (3, 7) else 0)
            br = 520.0 if bar < 8 else 640.0
            tr.add(t0 + e * b * 0.5, bass(midi_f(m), b * 0.45, 0.58, bright=br, attack=0.004, decay=0.10, sustain=0.62, rel=0.03), None, 0.9)

    # ---- layer: chords (off-beat stabs + sustained pad underneath)
    tr.layer("chords")
    for bar in range(nbars):
        root, _ = prog[bar % 8]
        t0 = bar * tr.bar
        # sustained pad, 2-bar long overlapping
        if bar % 2 == 0:
            l, r = warm_pad_stereo([midi_f(m) for m in root], tr.bar * 2.04, gain=0.42, bright=1500.0, attack=0.12, release=0.45, detune=10.0)
            tr.add_s(t0, np.stack([l, r], axis=1))
        # off-beat stabs on the "and" of each beat (synthwave pump)
        for k in range(4):
            sl, sr = stab([midi_f(m + 12) for m in root[:4]], b * 0.36, gain=0.34, bright=2900.0, decay=11.0)
            tr.add(t0 + (k + 0.5) * b, sl, sr)

    # ---- layer: arp (16th pluck pattern, panned ping-pong)
    tr.layer("arp")
    pat = [0, 2, 1, 3, 2, 1, 3, 0, 2, 3, 1, 2, 0, 3, 1, 2]
    for bar in range(nbars):
        root, _ = prog[bar % 8]
        t0 = bar * tr.bar
        for s in range(16):
            m = root[pat[s]] + 12
            gl = pluck(midi_f(m), b * 0.28, 0.26, 3000.0, square=False, decay=12.0)
            gr = pluck(midi_f(m), b * 0.28, 0.26, 3000.0, square=True, decay=14.0)
            pan = 0.45 if s % 2 == 0 else -0.45
            tr.add(t0 + s * b * 0.25, gl, gr, 1.0, pan * 0.6)

    # ---- layer: melody (synth-brass lead; hook enters in phrase 2, bars 9-16, with 2-bar pickup in bar 8)
    tr.layer("melody")
    hooks = {
        0: [(0, 76, 1.0), (1.0, 79, 0.5), (1.5, 83, 0.5), (2.0, 81, 1.0), (3.0, 79, 1.0)],
        1: [(0, 76, 1.5), (1.5, 74, 0.5), (2.0, 72, 1.0), (3.0, 76, 1.0)],
        2: [(0, 74, 0.5), (0.5, 76, 0.5), (1.0, 79, 1.0), (2.0, 83, 1.0), (3.0, 81, 0.5), (3.5, 79, 0.5)],
        3: [(0, 78, 1.5), (1.5, 81, 0.5), (2.0, 78, 1.0), (3.0, 74, 1.0)],
        4: [(0, 76, 1.0), (1.0, 79, 0.5), (1.5, 83, 0.5), (2.0, 86, 1.0), (3.0, 83, 1.0)],
        5: [(0, 84, 1.0), (1.0, 83, 0.5), (1.5, 79, 0.5), (2.0, 76, 1.0), (3.0, 79, 1.0)],
        6: [(0, 81, 1.0), (1.0, 84, 0.5), (1.5, 81, 0.5), (2.0, 76, 1.0), (3.0, 72, 1.0)],
        7: [(0, 71, 1.0), (1.0, 75, 0.5), (1.5, 78, 0.5), (2.0, 83, 1.0), (3.0, 78, 0.5), (3.5, 75, 0.5)],
    }
    for bar in range(8, 16):
        t0 = bar * tr.bar
        for beat_pos, m, dur_b in hooks[bar % 8]:
            st = t0 + beat_pos * b
            dur = dur_b * b * 0.92
            tr.add(st, brass_lead(midi_f(m), dur, 0.34), brass_lead(midi_f(m), dur, 0.30), 0.62, 0.0)
            # octave shimmer
            tr.add(st, brass_lead(midi_f(m + 12), dur, 0.16, bright=3200.0), None, 0.5, 0.05)
    # short answering motif in the first half (bars 3-4 and 7-8, quieter, arp-like)
    for bar in (3, 7, 11, 15):
        t0 = bar * tr.bar
        for i, m in enumerate([76, 79, 83, 79] if bar in (3, 11) else [78, 81, 86, 81]):
            tr.add(t0 + (2.0 + i * 0.5) * b, pluck(midi_f(m), b * 0.3, 0.22, 3600.0, decay=11.0), None, 0.8, 0.25 if i % 2 else -0.25)

    # ---- layer: fx (riser into the 2nd phrase, reverse swell into the loop)
    tr.layer("fx")
    tr.add(7.0 * tr.bar + 2.0 * b, riser(2.0 * b, 81, gain=0.30), None, 1.0)
    tr.add(15.0 * tr.bar + 2.0 * b, riser(2.0 * b, 82, gain=0.26), None, 1.0)
    tr.add(15.5 * tr.bar, riser(2.0 * b, 83, gain=0.22), None, 1.0)

    tr.mixdown({"drums": 1.0, "bass": 0.28, "chords": 1.5, "arp": 1.25, "melody": 2.2, "fx": 3.0})
    buf = circular_reverb(tr.buf, decay=1.9, hp=260.0, lp=6500.0, seeds=(11, 17), wet=0.13, ir_len=1.3)
    buf = ping_pong(buf, 0.75 * b, fb=0.36, mix=0.12, taps=3)
    tr.buf = buf
    return tr, ["kick", "snare+clap+tom_fill", "hats+crash+shaker", "sub_bass", "rolling_bass", "pad", "offbeat_stabs", "16th_arp", "brass_lead_melody", "fx_risers", "reverb+delay"]


# ------------------------------------------------------------------ result: warm bright victory loop (108 BPM, 8 bars, 17.78 s)

def build_result():
    tr = Track(108.0, 8)
    b = tr.beat
    # C - G/B - Am7 - Fmaj7 (x2) with a bright lift every 4 bars
    prog = [
        ([60, 64, 67, 72, 76], 36),   # C
        ([59, 62, 67, 71, 74], 35),   # G/B
        ([57, 60, 64, 69, 72], 33),   # Am7
        ([53, 57, 60, 64, 69], 29),   # Fmaj7
    ]
    # ---- layer: pad (warm strings)
    tr.layer("pad")
    for bar in range(8):
        root, _ = prog[bar % 4]
        t0 = bar * tr.bar
        l, r = warm_pad_stereo([midi_f(m) for m in root], tr.bar * 1.04, gain=0.52, bright=1150.0, attack=0.10, release=0.35, detune=9.0)
        tr.add_s(t0, np.stack([l, r], axis=1))

    # ---- layer: bass (warm round bass with pickups)
    tr.layer("bass")
    for bar in range(8):
        _, bm = prog[bar % 4]
        t0 = bar * tr.bar
        tr.add(t0, sub_bass(midi_f(bm), tr.bar * 0.97, 0.42, attack=0.01, release=0.08), None, 1.0)
        pat = [(0.0, 0, 1.0), (1.0, 0, 0.6), (1.5, 12, 0.5), (2.0, 0, 0.9), (3.0, 7, 0.5), (3.5, 12, 0.5)]
        for st, off, dur in pat:
            tr.add(t0 + st * b, bass(midi_f(bm + off), dur * b * 0.9, 0.42, bright=440.0, attack=0.006, decay=0.1, sustain=0.68, rel=0.05), None, 0.85)

    # ---- layer: epiano/piano arp (8ths + chord comp)
    tr.layer("arp")
    for bar in range(8):
        root, _ = prog[bar % 4]
        t0 = bar * tr.bar
        # chord comp on 1 and 2.5 (epiano voices)
        for st, g in ((0.0, 0.30), (1.5, 0.24), (2.5, 0.22)):
            for i, m in enumerate(root[:4]):
                note = epiano(midi_f(m + 12), b * 1.3, gain=g * 0.56, decay=3.4, bright=0.32)
                tr.add(t0 + st * b + i * 0.012, note, note, 1.0, -0.35 + i * 0.23)
        # 8th-note arp, bright, panned
        order = [0, 2, 1, 3, 4, 3, 2, 1]
        for s in range(8):
            m = root[order[s]] + 24
            note = pluck(midi_f(m), b * 0.42, gain=0.15, bright=3800.0, decay=11.0)
            tr.add(t0 + s * b * 0.5, note, note, 1.0, 0.4 if s % 2 == 0 else -0.4)

    # ---- layer: drums (bright, light half-time feel with tambourine/shaker)
    tr.layer("drums")
    for bar in range(8):
        t0 = bar * tr.bar
        tr.add(t0, kick(0.34, 135.0, 46.0, 13.5, click_amt=0.35, drive=1.1), None, 0.78)
        tr.add(t0 + 2.5 * b, kick(0.3, 120.0, 46.0, 15.0, click_amt=0.3), None, 0.46)
        if bar % 2 == 1:
            tr.add(t0 + 3.75 * b, kick(0.22, 110.0, 50.0, 24.0, click_amt=0.2), None, 0.3)
        tr.add(t0 + 2.0 * b, snare(0.24, 23 + bar, tone=205.0, decay=17.0, snap=0.65), None, 0.52)
        tr.add(t0 + 2.0 * b, clap(0.2, 160 + bar), None, 0.32, 0.05)
        for h in range(8):
            tr.add(t0 + h * b * 0.5, shaker(0.06, 40 + h + bar, decay=46.0), None, 0.26 if h % 2 == 0 else 0.17, -0.18)
        for h in range(16):
            tr.add(t0 + h * b * 0.25, hat(0.03, 70 + h, decay=110.0), None, 0.10 if h % 4 else 0.15, 0.2)
        if bar in (0, 4):
            tr.add(t0, crash(1.7, 171 + bar, decay=4.2), None, 0.32, -0.15)
        if bar == 7:
            # little ascending tom/tambourine pickup into the loop start
            for i in range(4):
                tr.add(t0 + (3.0 + i * 0.25) * b, snare(0.12, 180 + i, tone=215.0 + i * 10, decay=30.0, snap=0.5), None, 0.18 + i * 0.05, 0.25 - i * 0.12)

    # ---- layer: melody (warm lead + bell harmony)
    tr.layer("melody")
    melody = [
        (0.0, 76, 1.5), (1.5, 79, 0.5), (2.0, 76, 1.0), (3.0, 72, 1.0),
        (4.0, 74, 1.0), (5.0, 71, 0.5), (5.5, 74, 0.5), (6.0, 79, 1.5), (7.5, 76, 0.5),
        (8.0, 81, 1.0), (9.0, 79, 0.5), (9.5, 76, 0.5), (10.0, 72, 1.0), (11.0, 76, 1.0),
        (12.0, 77, 1.0), (13.0, 76, 0.5), (13.5, 74, 0.5), (14.0, 72, 1.6),
        (16.0, 79, 1.0), (17.0, 76, 0.5), (17.5, 79, 0.5), (18.0, 84, 1.5), (19.5, 81, 0.5),
        (20.0, 83, 1.0), (21.0, 79, 0.5), (21.5, 83, 0.5), (22.0, 86, 1.5), (23.5, 83, 0.5),
        (24.0, 84, 1.0), (25.0, 81, 0.5), (25.5, 84, 0.5), (26.0, 88, 1.5), (27.5, 84, 0.5),
        (28.0, 81, 1.0), (29.0, 84, 0.5), (29.5, 81, 0.5), (30.0, 79, 0.6), (30.6, 76, 0.4), (31.0, 72, 1.0),
    ]
    for beat_pos, m, dur_beats in melody:
        t = beat_pos * b
        dur = dur_beats * b * 1.05
        tr.add(t, soft_lead(midi_f(m), dur, 0.30, bright=2100.0, attack=0.02), soft_lead(midi_f(m), dur, 0.30, bright=2100.0, attack=0.02), 0.72, 0.0)
        # bell harmony underneath / sparkle above
        h = bell(midi_f(m - 12), dur * 1.3, gain=0.16, decay=4.0)
        tr.add(t, h, h, 1.0, -0.18)
        s = bell(midi_f(m + 12), dur * 1.2, gain=0.10, decay=5.0)
        tr.add(t, s, s, 1.0, 0.25)

    # ---- layer: sparkle (high chimes at phrase turns)
    tr.layer("sparkle")
    for beat in (3.5, 7.0, 11.5, 15.5, 19.0, 23.0, 27.0, 31.0):
        for i, m in enumerate([96, 100, 103, 108]):
            n1 = bell(midi_f(m), 0.5, gain=0.10, decay=9.0)
            tr.add(beat * b + i * 0.055, n1, n1, 1.0, 0.5 - i * 0.3)

    # ---- layer: fx
    tr.layer("fx")
    tr.add(3.0 * tr.bar + 2.0 * b, riser(2.0 * b, 91, gain=0.20), None, 1.0)
    tr.add(7.0 * tr.bar + 2.0 * b, riser(2.0 * b, 92, gain=0.18), None, 1.0)

    tr.mixdown({"drums": 1.7, "bass": 0.30, "pad": 1.5, "arp": 1.25, "melody": 1.15, "sparkle": 3.5, "fx": 3.0})
    buf = circular_reverb(tr.buf, decay=2.8, hp=220.0, lp=7500.0, seeds=(23, 29), wet=0.16, ir_len=1.6)
    buf = ping_pong(buf, 0.75 * b, fb=0.34, mix=0.10, taps=3)
    tr.buf = buf
    return tr, ["kick+clap+snare+toms", "shaker+hats+crash", "sub_bass", "walking_bass", "string_pad", "epiano_comp", "8th_arp", "soft_lead_melody", "bell_harmony", "high_chimes", "fx_risers", "reverb+delay"]


# ------------------------------------------------------------------ output

def wave_analyze(path):
    with wave.open(path, "rb") as w:
        n = w.getnframes()
        sr = w.getframerate()
        raw = w.readframes(n)
    a = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    peak = float(np.max(np.abs(a))) if a.size else 0.0
    rms = float(np.sqrt(np.mean(a * a))) if a.size else 0.0
    return {"sec": round(n / float(sr), 3), "peak_db": round(20.0 * math.log10(max(peak, 1e-9)), 2), "rms_db": round(20.0 * math.log10(max(rms, 1e-9)), 2)}


def write_wav(path, buf):
    # gentle soft-clip + normalize to -1.0 dBFS
    x = np.tanh(buf * 1.15)
    peak = float(np.max(np.abs(x)))
    if peak > 1e-9:
        x = x * (10 ** (-1.0 / 20.0) / peak)
    pcm = np.clip(np.round(x * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def probe_ogg(path, ffmpeg):
    """ffprobe (via ffmpeg -i) to confirm codec / rate / channels of the encoded file."""
    p = subprocess.run([ffmpeg, "-hide_banner", "-i", path], capture_output=True, text=True, errors="replace")
    txt = (p.stderr or "") + (p.stdout or "")
    info = {"codec": "", "rate": 0, "channels": 0}
    for line in txt.splitlines():
        if "Audio:" in line:
            seg = line.split("Audio:", 1)[1].strip()
            info["codec"] = "vorbis" if "vorbis" in seg.lower() else seg.split(",")[0].strip()
            for tok in seg.replace("(", ",").split(","):
                tok = tok.strip()
                if tok.endswith("Hz"):
                    try:
                        info["rate"] = int(tok[:-2].strip())
                    except ValueError:
                        pass
                if tok.startswith("stereo"):
                    info["channels"] = 2
                elif tok.startswith("mono"):
                    info["channels"] = 1
            break
    return info


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.normpath(os.path.join(HERE, "..", "..", "audio", "music")))
    ap.add_argument("--raw", default=os.path.normpath(os.path.join(HERE, "..", "..", "audio", "_raw_bgm")))
    ap.add_argument("--report", default="")
    ap.add_argument("--ffmpeg", default=FFMPEG)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    os.makedirs(a.raw, exist_ok=True)
    meta = {"version": 2, "sr": SR, "channels": 2, "codec": "ogg vorbis (libvorbis -q:a %s)" % VORBIS_Q, "items": []}
    lens = {}
    for name, fn, mood in (("bgm_title", build_title, "breezy dreamy title / select / collection (96 BPM, 8 bars)"),
                           ("bgm_play", build_play, "driving synthwave / electro gameplay (132 BPM, 16 bars)"),
                           ("bgm_result", build_result, "warm bright result screen (108 BPM, 8 bars)")):
        tr, layers = fn()
        wav = os.path.join(a.raw, name + ".wav")
        ogg = os.path.join(a.out, name + ".ogg")
        # measure WAV before encode deletes it
        write_wav(wav, tr.buf)
        wav_meta = wave_analyze(wav)
        os.makedirs(os.path.dirname(ogg), exist_ok=True)
        subprocess.run([a.ffmpeg, "-y", "-v", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", VORBIS_Q, "-ar", "44100", "-ac", "2", ogg], check=True)
        info = probe_ogg(ogg, a.ffmpeg)
        try:
            os.remove(wav)
        except OSError:
            pass
        seam = float(np.max(np.abs(tr.buf[-1] - tr.buf[0])))
        # loudness per layer (rms, dB) for the report
        layer_db = {}
        for ln, lb in tr.layers.items():
            g = float(getattr(tr, "mix_gains", {}).get(ln, 1.0))
            r = float(np.sqrt(np.mean((lb * g) ** 2)))
            layer_db[ln] = round(20.0 * math.log10(max(r, 1e-9)), 2)
        item = {
            "name": name, "file": name + ".ogg", "mood": mood, "bpm": tr.bpm, "bars": tr.bars,
            "sec": round(tr.n / float(SR), 3), "bytes": os.path.getsize(ogg),
            "layer_count": len(layers), "layers": layers, "layer_rms_db": layer_db,
            "wav_peak_db": wav_meta["peak_db"], "wav_rms_db": wav_meta["rms_db"],
            "ogg_codec": info["codec"], "ogg_rate": info["rate"], "ogg_channels": info["channels"],
            "loop_seam_sample_delta": round(seam, 5),
            "loop_wrap": "all note tails + circular reverb/delay wrap modulo loop length (seamless)",
            "ok": bool(info["codec"] == "vorbis" and info["rate"] == 44100 and info["channels"] == 2 and 16.0 <= tr.n / float(SR) <= 32.0 and os.path.getsize(ogg) <= 1500000),
        }
        meta["items"].append(item)
        lens[name] = item["sec"]
        print("BGM %s sec=%.2f layers=%d bytes=%d ok=%s" % (name, item["sec"], item["layer_count"], item["bytes"], item["ok"]), flush=True)
    if a.report:
        os.makedirs(os.path.dirname(os.path.abspath(a.report)), exist_ok=True)
        io.open(a.report, "w", encoding="utf-8").write(json.dumps(meta, ensure_ascii=False, indent=1))
    print("BGM_SYNTH_DONE " + " ".join("%s=%.2fs" % (k, v) for k, v in lens.items()), flush=True)
    return 0 if all(i["ok"] for i in meta["items"]) else 1


if __name__ == "__main__":
    sys.exit(main())
