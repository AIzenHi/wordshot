# -*- coding: utf-8 -*-
"""WORD SHOT — synthesize the 3 BGM loops with numpy only (optional build script; needs numpy + ffmpeg on PATH).

  bgm_title.ogg  — dreamy half-time synthwave loop for the title / select / collection screens (96 BPM, 8 bars)
  bgm_play.ogg   — driving synthwave/electro loop for gameplay (132 BPM, 16 bars)
  bgm_result.ogg — warm triumphant loop for the result screen (108 BPM, 8 bars)

Renders 44.1 kHz stereo 16-bit WAV (tail wrapped back into the loop start for a seamless loop)
then encodes to OGG Vorbis with ffmpeg. Fully deterministic.
"""
import argparse
import math
import os
import subprocess
import sys
import wave

import numpy as np

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
SR = 44100
FFMPEG = os.environ.get("FFMPEG", "ffmpeg")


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

    def add(self, start_sec, sig_l, sig_r=None, gain=1.0):
        if sig_r is None:
            sig_r = sig_l
        start = int(round(start_sec * SR))
        # wrap around the loop end so tails ring into the loop start
        n = len(sig_l)
        idx = (start + np.arange(n)) % self.n
        np.add.at(self.buf[:, 0], idx, sig_l * gain)
        np.add.at(self.buf[:, 1], idx, sig_r * gain)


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


def kick(dur=0.32, f0=150.0, f1=44.0, decay=13.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t * 28.0)
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(phase) * np.exp(-t * decay)
    click = np.exp(-t * 260.0) * 0.35 * np.sin(2 * np.pi * 2100.0 * t)
    return body + click


def snare(dur=0.22, seed=3):
    n = int(dur * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (1600.0 / np.maximum(freqs, 1.0)) ** 2) * 1.0 / (1.0 + (freqs / 7000.0) ** 2)
    nz = np.fft.irfft(X, n)
    return nz * np.exp(-t * 19.0) * 0.7 + np.sin(2 * np.pi * 190.0 * t) * np.exp(-t * 26.0) * 0.45


def hat(dur=0.05, seed=5, open_=False):
    n = int((0.16 if open_ else dur) * SR)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    X *= 1.0 / (1.0 + (7000.0 / np.maximum(freqs, 1.0)) ** 4)
    nz = np.fft.irfft(X, n)
    return nz * np.exp(-t * (14.0 if open_ else 85.0)) * 0.42


def pad(freqs, dur, gain=1.0, seed=1, bright=1200.0, sweep_rate=0.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    l = np.zeros(n)
    r = np.zeros(n)
    for i, f in enumerate(freqs):
        a = saw(f, dur, 10, bright, detune=-8.0) * 0.6
        b = saw(f, dur, 10, bright, detune=8.0) * 0.6
        c = np.sin(2 * np.pi * f * t) * 0.5
        l += a + c
        r += b + c
    e = env_adsr(n, a=min(0.6, dur * 0.35), d=0.3, s=0.75, r=min(0.7, dur * 0.4)) * gain / max(len(freqs), 1)
    if sweep_rate > 0.0:
        e *= 0.8 + 0.2 * np.sin(2 * np.pi * sweep_rate * t)
    return l * e, r * e


def bass(freq, dur, gain=1.0, bright=420.0):
    n = int(dur * SR)
    s = saw(freq, dur, 10, bright, square=False) + 0.5 * np.sin(2 * np.pi * freq * np.arange(n) / SR)
    return s * env_adsr(n, 0.005, 0.09, 0.72, 0.05) * gain


def pluck(freq, dur, gain=1.0, bright=2400.0, square=False):
    n = int(dur * SR)
    s = saw(freq, dur, 12, bright, square=square)
    t = np.arange(n) / SR
    return s * np.exp(-t * 7.5) * gain


def bell(freq, dur, gain=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = (np.sin(2 * np.pi * freq * t) + 0.4 * np.sin(2 * np.pi * freq * 2.0 * t) * np.exp(-t * 3) + 0.18 * np.sin(2 * np.pi * freq * 3.01 * t) * np.exp(-t * 5))
    return s * np.exp(-t * 3.2) * env_adsr(n, 0.004, 0.05, 1.0, 0.2) * gain


def soft_lead(freq, dur, gain=1.0, vib=0.006):
    n = int(dur * SR)
    s = saw(freq, dur, 8, 1700.0, vib=vib)
    return s * env_adsr(n, 0.03, 0.12, 0.72, 0.16) * gain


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


def encode(track, wav_path, ogg_path):
    write_wav(wav_path, track.buf)
    os.makedirs(os.path.dirname(ogg_path), exist_ok=True)
    cmd = [FFMPEG, "-y", "-v", "error", "-i", wav_path, "-c:a", "libvorbis", "-q:a", "5", "-ar", "44100", "-ac", "2", ogg_path]
    subprocess.run(cmd, check=True)
    try:
        os.remove(wav_path)
    except OSError:
        pass
    print("BGM %s wav=%.1fs ogg_bytes=%d" % (os.path.basename(ogg_path), track.n / float(SR), os.path.getsize(ogg_path)), flush=True)
    return track.n / float(SR)


# ------------------------------------------------------------------ title: dreamy synthwave

def build_title():
    tr = Track(96.0, 8)
    b = tr.beat
    # Am - F - C - G (x2), warm pads + arps + soft kick
    chords = [
        ([57, 60, 64, 69], 45),  # Am
        ([53, 57, 60, 65], 41),  # F
        ([48, 55, 60, 64], 36),  # C
        ([55, 59, 62, 67], 43),  # G
    ]
    for bar in range(8):
        root, bass_m = chords[bar % 4]
        t0 = bar * tr.bar
        # pad (2 bars long, overlapping)
        if bar % 2 == 0:
            l, r = pad([midi_f(m) for m in root], tr.bar * 2.05, gain=0.55, bright=900.0)
            tr.add(t0, l, r)
        # bass: gentle pulse on each beat
        for k in range(4):
            bd = b * (0.9 if k < 3 else 1.4)
            tr.add(t0 + k * b, bass(midi_f(bass_m), bd, 0.45, 380.0), bass(midi_f(bass_m), bd, 0.45, 380.0))
        # arp: 16th-note plucks cycling the chord tones
        notes = [root[0] + 12, root[2] + 12, root[1] + 12, root[3] + 12]
        for step in range(8):
            m = notes[step % 4]
            t = t0 + step * b * 0.5 + 0.25 * (step % 2)
            tr.add(t, pluck(midi_f(m), b * 0.6, 0.22, 2200.0), pluck(midi_f(m), b * 0.6, 0.22, 2200.0), 0.9)
        # soft kick on 1 and 3, rim on 3
        tr.add(t0, kick(0.34, 120.0, 46.0, 15.0), None, 0.55)
        tr.add(t0 + b * 2.0, kick(0.34, 120.0, 46.0, 15.0), None, 0.45)
        tr.add(t0 + b * 2.0, snare(0.2, 3 + bar), None, 0.28)
        for h in range(8):
            tr.add(t0 + h * b * 0.5 + b * 0.25, hat(0.04, 5 + h + bar), None, 0.30 if h % 2 == 0 else 0.20)
    # simple bell melody over the second half
    melody = [(0, 76, 1.0), (1.0, 72, 0.5), (1.5, 74, 0.5), (2.0, 76, 1.0), (3.0, 79, 0.8),
              (4.0, 76, 0.8), (5.0, 72, 1.0), (6.0, 69, 1.4),
              (8.0, 72, 1.0), (9.0, 76, 0.5), (9.5, 74, 0.5), (10.0, 72, 1.0), (11.0, 67, 1.0),
              (12.0, 69, 1.0), (13.0, 71, 0.5), (13.5, 72, 0.5), (14.0, 74, 1.6)]
    for beat_pos, m, dur_beats in melody:
        tr.add(beat_pos * b + tr.bar * 2, bell(midi_f(m), dur_beats * b + 0.4, 0.34), bell(midi_f(m), dur_beats * b + 0.4, 0.34), 0.8)
    return tr


# ------------------------------------------------------------------ play: driving synthwave

def build_play():
    tr = Track(132.0, 16)
    b = tr.beat
    # E minor progression: Em - C - G - D (x4), 16 bars
    prog = [
        ([52, 55, 59, 64], 40),   # Em
        ([48, 52, 55, 60], 36),   # C
        ([55, 59, 62, 67], 43),   # G
        ([50, 54, 57, 62], 38),   # D
    ]
    for bar in range(16):
        root, bass_m = prog[bar % 4]
        t0 = bar * b * 4.0
        # kick on every beat
        for k in range(4):
            tr.add(t0 + k * b, kick(0.30, 160.0, 48.0, 12.0), None, 0.95)
        # snare on 2 and 4
        tr.add(t0 + b, snare(0.2, 13 + bar), None, 0.55)
        tr.add(t0 + 3 * b, snare(0.2, 17 + bar), None, 0.55)
        # 16th hats with accents
        for h in range(16):
            tr.add(t0 + h * b * 0.25, hat(0.03, 30 + h, open_=(h % 8 == 6)), None, 0.30 if h % 4 == 0 else 0.17)
        # bass: rolling 8th-note octave pattern
        for e in range(8):
            m = bass_m + (12 if e in (3, 7) else 0)
            tr.add(t0 + e * b * 0.5, bass(midi_f(m), b * 0.46, 0.62, 520.0), bass(midi_f(m), b * 0.46, 0.62, 520.0), 0.9)
        # pad stab chord on the downbeat
        l, r = pad([midi_f(m) for m in root], tr.bar * 0.95, gain=0.38, bright=1400.0, sweep_rate=0.0)
        tr.add(t0, l, r)
        # arp / lead hook: 16th pluck pattern
        pat = [0, 2, 1, 3, 2, 1, 3, 0, 2, 3, 1, 2, 0, 3, 1, 2]
        for s in range(16):
            m = root[pat[s]] + 12
            pan = 0.35 if s % 2 == 0 else -0.35
            gl = pluck(midi_f(m), b * 0.42, 0.30, 2800.0, square=False)
            gr = pluck(midi_f(m), b * 0.42, 0.30, 2800.0, square=True) * 0.5
            tr.add(t0 + s * b * 0.25, gl * (1.0 - pan * 0.5), gr * (1.0 + pan * 0.5))
        # second half: brighter lead melody
        if bar >= 8:
            mel = [64, 67, 71, 76, 74, 71, 67, 71] if bar % 4 == 0 else (
                [72, 76, 79, 76, 72, 67, 64, 67] if bar % 4 == 1 else (
                [67, 71, 74, 79, 76, 74, 71, 74] if bar % 4 == 2 else
                [74, 78, 81, 78, 74, 69, 66, 69]))
            for e in range(8):
                tr.add(t0 + e * b * 0.5, soft_lead(midi_f(mel[e]), b * 0.55, 0.24), soft_lead(midi_f(mel[e]), b * 0.55, 0.24), 0.9)
        # crash-ish open hat on the first beat of every 4th bar
        if bar % 4 == 0:
            tr.add(t0, hat(0.05, 90 + bar, open_=True), None, 0.5)
    return tr


# ------------------------------------------------------------------ result: warm victory loop

def build_result():
    tr = Track(108.0, 8)
    b = tr.beat
    # C - G/B - Am - F (x2)
    prog = [
        ([60, 64, 67, 72], 36),   # C
        ([59, 62, 67, 71], 35),   # G/B
        ([57, 60, 64, 69], 33),   # Am
        ([53, 57, 60, 65], 29),   # F
    ]
    for bar in range(8):
        root, bass_m = prog[bar % 4]
        t0 = bar * tr.bar
        l, r = pad([midi_f(m) for m in root], tr.bar * 1.02, gain=0.52, bright=1100.0)
        tr.add(t0, l, r)
        # half-time drums
        tr.add(t0, kick(0.34, 130.0, 46.0, 14.0), None, 0.72)
        tr.add(t0 + 2.5 * b, kick(0.32, 120.0, 46.0, 15.0), None, 0.40)
        tr.add(t0 + 2.0 * b, snare(0.22, 23 + bar), None, 0.45)
        for h in range(8):
            tr.add(t0 + h * b * 0.5, hat(0.035, 40 + h + bar), None, 0.26 if h % 2 == 0 else 0.16)
        for q in range(4):
            m = bass_m
            tr.add(t0 + q * b, bass(midi_f(m), b * 0.9, 0.55, 420.0), bass(midi_f(m), b * 0.9, 0.55, 420.0), 0.9)
        # bright major plucks on the off-beats
        for s in range(8):
            m = root[s % 4] + 12
            tr.add(t0 + s * b * 0.5 + b * 0.25, pluck(midi_f(m), b * 0.5, 0.22, 2600.0), pluck(midi_f(m), b * 0.5, 0.22, 2600.0), 0.9)
    melody = [(0, 76, 1.5), (1.5, 79, 0.5), (2.0, 76, 1.0), (3.0, 72, 1.0),
              (4.0, 74, 1.0), (5.0, 71, 0.5), (5.5, 74, 0.5), (6.0, 79, 1.6),
              (8.0, 81, 1.0), (9.0, 79, 0.5), (9.5, 76, 0.5), (10.0, 72, 1.0), (11.0, 76, 1.0),
              (12.0, 77, 1.0), (13.0, 76, 0.5), (13.5, 74, 0.5), (14.0, 72, 1.8),
              (16.0, 79, 1.0), (17.0, 76, 1.0), (18.0, 72, 1.0), (19.0, 76, 1.0),
              (20.0, 74, 1.0), (21.0, 74, 0.5), (21.5, 76, 0.5), (22.0, 79, 1.0), (23.0, 76, 1.0),
              (24.0, 81, 1.0), (25.0, 79, 0.5), (25.5, 81, 0.5), (26.0, 84, 1.5), (27.5, 79, 0.5),
              (28.0, 77, 1.0), (29.0, 74, 1.0), (30.0, 72, 2.0)]
    for beat_pos, m, dur_beats in melody:
        tr.add(beat_pos * b, soft_lead(midi_f(m), dur_beats * b, 0.26), soft_lead(midi_f(m), dur_beats * b, 0.26), 0.85)
    return tr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "audio", "music"))
    ap.add_argument("--raw", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "audio", "_raw_bgm"))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    os.makedirs(a.raw, exist_ok=True)
    lens = {}
    for name, fn in (("bgm_title", build_title), ("bgm_play", build_play), ("bgm_result", build_result)):
        tr = fn()
        wav = os.path.join(a.raw, name + ".wav")
        ogg = os.path.join(a.out, name + ".ogg")
        lens[name] = encode(tr, wav, ogg)
    print("BGM_SYNTH_DONE " + " ".join("%s=%.2fs" % (k, v) for k, v in lens.items()), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
