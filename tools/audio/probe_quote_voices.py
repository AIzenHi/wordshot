# -*- coding: utf-8 -*-
"""WordShot M2 P1 — probe the 6 hero voices (gw_*) with one English movie line.

For each hero voice (voice_bank.json `voices` mapping) this POSTs the English line
"May the Force be with you." (star_wars_force) to the local Breeze TTS service with an
English-reading instruction and checks the raw result numerically. Because the game always
trims/normalises voice clips (finalize_voice.py: 20 ms RMS gate at peak-38 dB), the verdict
is computed on the trimmed signal; raw statistics are kept alongside.

Up to 3 instruction/seed variants are tried per voice; a voice whose results all look
abnormal is marked `fallback: true` (that hero gets no per-hero quote files).

Raw 24 kHz mono 16-bit WAVs are written to <out>/<hero>/try<N>.wav (resumable: an existing
raw file is re-analysed, not re-synthesised, unless --force is given).

Usage (from the repo root):
  python -X utf8 tools/audio/probe_quote_voices.py --out _raw/voice_probe \
      --report logs/quote_voice_voices_probe.json --generic audio/voice/quotes/star_wars_force.wav
"""
import argparse
import datetime
import io
import json
import math
import os
import sys
import threading
import time
import urllib.error
import urllib.request
import wave

import numpy as np

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
PRINT_LOCK = threading.Lock()
ENDPOINT = os.environ.get("TTS_ENDPOINT", "http://127.0.0.1:8080/v1/audio/speech")
RAW_SR = 24000
PROBE_QUOTE = "star_wars_force"
PROBE_TEXT = "May the Force be with you."
HEROES = ["nova", "mira", "blaze", "luna", "volt", "echo"]
DEFAULT_VOICES = {"nova": "gw_gpt", "mira": "gw_gemini", "blaze": "gw_ds", "luna": "gw_kimi", "volt": "gw_glm", "echo": "gw_claude"}

# (variant tag, instruction)
INSTR_VARIANTS = [
    ("en", "Read this English movie quote clearly and naturally, like a film line. Moderate pace, crisp pronunciation, natural emotion."),
    ("zh", "英文电影台词朗读：清晰自然、有电影对白的画面感，语速适中，吐字清楚，句尾干脆，不要拖长音。"),
    ("en_persona", "You are a lively anime girl voice actress. Read this English movie quote clearly and naturally like a film line, moderate pace, crisp and expressive."),
]
SEED_BASE = 142


def log(*a, **kw):
    with PRINT_LOCK:
        print(*a, flush=True)


def multipart(fields):
    b = "----wsprobe%d" % int(time.time() * 1000)
    parts = []
    for k, v in fields.items():
        parts.append(('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n' % (b, k, v)).encode("utf-8"))
    parts.append(("--%s--\r\n" % b).encode("utf-8"))
    return b"".join(parts), "multipart/form-data; boundary=%s" % b


def post(text, voice, instr, cfg, seed, timeout=300):
    f = {"text": text, "voice_id": voice, "cfg_scale": str(cfg), "seed": str(seed)}
    if instr:
        f["instruction"] = instr
    body, ctype = multipart(f)
    req = urllib.request.Request(ENDPOINT, data=body, headers={"Content-Type": ctype})
    t0 = time.time()
    with OPENER.open(req, timeout=timeout) as r:
        raw = r.read()
    return raw, time.time() - t0


def read_wav_mono(path):
    with wave.open(path, "rb") as w:
        ch, sw, sr, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    a = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    if ch > 1:
        a = a.reshape(-1, ch).mean(axis=1)
    return a, sr


def stats_of(x, sr):
    m = x.size
    if m == 0:
        return {"sec": 0.0, "peak_db": -120.0, "rms_db": -120.0, "silence_ratio": 1.0, "active_ratio": 0.0, "centroid_hz": 0.0, "env_peak_sec": 0.0}
    s_ = m / float(sr)
    peak = float(np.max(np.abs(x)))
    rms = float(np.sqrt(np.mean(x * x)))
    win = max(1, int(sr * 0.020))
    nw = max(1, m // win)
    seg = x[: nw * win].reshape(nw, win)
    wrms = np.sqrt(np.mean(seg * seg, axis=1))
    wdb = 20.0 * np.log10(np.maximum(wrms, 1e-9))
    silence_ratio = float(np.mean(wdb < -45.0))
    act_thr = max(-55.0, float(np.max(wdb)) - 30.0)
    active_ratio = float(np.mean(wdb >= act_thr))
    env_peak_sec = float((int(np.argmax(wrms)) + 0.5) * win / sr)
    w = np.hanning(m)
    spec = np.abs(np.fft.rfft(x * w)) ** 2
    freqs = np.fft.rfftfreq(m, 1.0 / sr)
    tot = float(spec.sum())
    centroid = float((spec * freqs).sum() / tot) if tot > 1e-12 else 0.0
    return {
        "sec": round(s_, 3),
        "peak_db": round(20.0 * math.log10(max(peak, 1e-9)), 2),
        "rms_db": round(20.0 * math.log10(max(rms, 1e-9)), 2),
        "silence_ratio": round(silence_ratio, 3),
        "active_ratio": round(active_ratio, 3),
        "centroid_hz": round(centroid, 1),
        "env_peak_sec": round(env_peak_sec, 2),
    }


def trim_like_finalize(a, sr):
    """Same gate as finalize_voice.trim (20 ms RMS, peak-38 dB, 15 ms pre / 50 ms post pad)."""
    if a.size == 0:
        return a
    win = max(1, int(sr * 0.020))
    nw = a.size // win
    if nw <= 0:
        return a
    rms = np.sqrt(np.mean(a[: nw * win].reshape(nw, win) ** 2, axis=1))
    peak = float(np.max(np.abs(a)))
    gate = max(peak * (10 ** (-38.0 / 20.0)), 1e-4)
    idx = np.where(rms >= gate)[0]
    if idx.size == 0:
        return a
    return a[max(0, idx[0] * win - int(sr * 0.015)): min(a.size, (idx[-1] + 1) * win + int(sr * 0.050))]


def analyze(a, sr):
    return {"raw": stats_of(a, sr), "trim": stats_of(trim_like_finalize(a, sr), sr)}


def judge(st, ref_sec):
    """Judge on TRIMMED stats. Returns (ok, reasons, info). Bounds tuned against the v1 generic gw_gpt read (~1.5 s)."""
    reasons = []
    info = {}
    sec = st["sec"]
    if sec < 0.7:
        reasons.append("too_short(%.2fs<0.70s)" % sec)
    if sec > 3.6:
        reasons.append("too_long(%.2fs>3.60s)" % sec)
    if ref_sec and ref_sec > 0:
        ratio = sec / ref_sec
        info["sec_ratio_vs_generic"] = round(ratio, 3)
        if ratio < 0.5:
            reasons.append("ratio_vs_generic_too_short(%.2fx<0.5x)" % ratio)
        if ratio > 2.2:
            reasons.append("ratio_vs_generic_too_long(%.2fx>2.2x)" % ratio)
    if st["rms_db"] < -30.0:
        reasons.append("low_rms(%.1fdB<-30dB)" % st["rms_db"])
    if st["peak_db"] < -23.0:
        reasons.append("very_low_peak(%.1fdB)" % st["peak_db"])
    if st["silence_ratio"] > 0.35:
        reasons.append("has_gaps(%.2f>0.35)" % st["silence_ratio"])
    if st["active_ratio"] < 0.55:
        reasons.append("too_sparse(active=%.2f<0.55)" % st["active_ratio"])
    if st["centroid_hz"] < 200.0 or st["centroid_hz"] > 5200.0:
        reasons.append("weird_spectrum(centroid=%.0fHz)" % st["centroid_hz"])
    return (len(reasons) == 0), reasons, info


def synth_one(hero, voice, out_path, instr, seed, force=False):
    if (not force) and os.path.exists(out_path) and os.path.getsize(out_path) > 6000:
        return {"cached": True, "dt": 0.0, "bytes": os.path.getsize(out_path)}
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    last = ""
    for attempt in range(4):
        try:
            raw, dt = post(PROBE_TEXT, voice, instr, 1.0, seed)
            if len(raw) % 2 != 0:
                raw = raw[:-1]
            if len(raw) < 8000:
                last = "too_few_bytes %d" % len(raw)
                time.sleep(2.0)
                continue
            with wave.open(out_path, "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(2)
                w.setframerate(RAW_SR)
                w.writeframes(raw)
            return {"cached": False, "dt": round(dt, 2), "bytes": len(raw)}
        except urllib.error.HTTPError as e:
            try:
                body = e.read()[:120].decode("utf-8", "replace")
            except Exception:
                body = ""
            last = "HTTP %s %s" % (e.code, body)
            time.sleep(10.0)
        except Exception as e:
            last = "%s: %s" % (type(e).__name__, str(e)[:100])
            time.sleep(10.0)
    raise RuntimeError("TTS failed for %s: %s" % (hero, last))


def main():
    ap = argparse.ArgumentParser()
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--bank", default=os.path.join(here, "voice_bank.json"))
    ap.add_argument("--out", required=True, help="raw probe output dir (24k mono wavs)")
    ap.add_argument("--report", required=True)
    ap.add_argument("--generic", default=os.path.join(here, "..", "..", "audio", "voice", "quotes", PROBE_QUOTE + ".wav"))
    ap.add_argument("--heroes", default=",".join(HEROES))
    ap.add_argument("--force", action="store_true")
    a = ap.parse_args()

    bank = json.load(open(a.bank, encoding="utf-8"))
    voices = DEFAULT_VOICES.copy()
    for h, v in bank.get("voices", {}).items():
        if isinstance(v, dict) and v.get("voice"):
            voices[h] = v["voice"]

    ref_sec = 0.0
    ref_centroid = 0.0
    ref = {}
    if os.path.exists(a.generic):
        ga, gsr = read_wav_mono(a.generic)
        t = analyze(ga, gsr)["trim"]
        ref_sec = t["sec"]
        ref_centroid = t["centroid_hz"]
        ref = {"file": os.path.basename(a.generic), "sec": ref_sec, "centroid_hz": ref_centroid, "rms_db": t["rms_db"], "peak_db": t["peak_db"]}

    heroes = [h.strip() for h in a.heroes.split(",") if h.strip()]
    report = {
        "generated_at": datetime.datetime.now().isoformat(timespec="seconds"),
        "quote_id": PROBE_QUOTE,
        "text": PROBE_TEXT,
        "raw_sr": RAW_SR,
        "endpoint": "http://127.0.0.1:8080/v1/audio/speech (local Breeze, read-only POST)",
        "criteria": {
            "basis": "verdict uses trimmed stats (same 20 ms RMS gate as finalize_voice.py); raw stats kept in each attempt",
            "trim_sec": [0.7, 3.6],
            "trim_sec_ratio_vs_generic": [0.5, 2.2],
            "trim_rms_db_min": -30.0,
            "trim_peak_db_min": -23.0,
            "trim_silence_ratio_max": 0.35,
            "trim_active_ratio_min": 0.55,
            "centroid_hz": [200.0, 5200.0],
            "max_attempts": len(INSTR_VARIANTS),
            "note": "No human listening was possible; verdicts rely on duration / energy / silence / spectral-centroid statistics plus retries. Voice timbre differs by design, so spectral centroid is only range-checked. A voice is usable if any of the up-to-3 instruction/seed variants passes.",
        },
        "generic_ref": ref,
        "voices": {},
        "summary": {},
    }

    ok_list, weak_list = [], []
    for hero in heroes:
        voice = voices.get(hero, "")
        rec = {"hero": hero, "voice_id": voice, "ok": False, "fallback": False, "attempts": [], "selected": None, "reason": ""}
        ref_sec_h = ref_sec if ref_sec > 0 else 0.0
        for i, (tag, instr) in enumerate(INSTR_VARIANTS):
            seed = SEED_BASE + i
            out_path = os.path.join(a.out, hero, "try%d.wav" % (i + 1))
            att = {"attempt": i + 1, "instr_variant": tag, "seed": seed, "file": out_path.replace("\\", "/"), "instruction": instr}
            try:
                meta = synth_one(hero, voice, out_path, instr, seed, force=a.force)
                att.update(meta)
                arr, sr = read_wav_mono(out_path)
                st = analyze(arr, sr)
                att["raw"] = st["raw"]
                att["trim"] = st["trim"]
                att.update(st["trim"])  # top-level = trimmed stats (what the game actually plays)
                if ref_centroid > 0:
                    att["centroid_ratio_vs_generic"] = round(st["trim"]["centroid_hz"] / ref_centroid, 3)
                ok, reasons, info = judge(st["trim"], ref_sec_h)
                att.update(info)
                att["ok"] = bool(ok)
                att["reasons"] = reasons
            except Exception as e:
                att["ok"] = False
                att["reasons"] = ["tts_error: %s" % str(e)[:160]]
            rec["attempts"].append(att)
            log("PROBE", hero, json.dumps({k: att.get(k) for k in ("attempt", "instr_variant", "seed", "sec", "peak_db", "rms_db", "silence_ratio", "active_ratio", "centroid_hz", "centroid_ratio_vs_generic", "sec_ratio_vs_generic", "ok", "reasons")}, ensure_ascii=False))
            if att["ok"]:
                rec["ok"] = True
                rec["selected"] = {k: att.get(k) for k in ("attempt", "instr_variant", "seed", "file", "sec", "peak_db", "rms_db", "silence_ratio", "active_ratio", "centroid_hz", "sec_ratio_vs_generic", "centroid_ratio_vs_generic")}
                rec["reason"] = "ok: variant=%s seed=%d trimmed %.2fs rms %.1fdB silence %.2f active %.2f" % (tag, seed, att.get("sec", 0), att.get("rms_db", 0), att.get("silence_ratio", 0), att.get("active_ratio", 0))
                break
            time.sleep(0.5)
        if not rec["ok"]:
            last = rec["attempts"][-1] if rec["attempts"] else {}
            rec["fallback"] = True
            rec["reason"] = "weak after %d attempts: %s" % (len(rec["attempts"]), "; ".join(last.get("reasons", ["unknown"])))
            weak_list.append(hero)
        else:
            ok_list.append(hero)
        report["voices"][hero] = rec
        report["summary"] = {"ok": ok_list, "weak": weak_list, "ok_count": len(ok_list), "weak_count": len(weak_list), "fallback": {h: (h in weak_list) for h in heroes}}
        os.makedirs(os.path.dirname(os.path.abspath(a.report)), exist_ok=True)
        io.open(a.report, "w", encoding="utf-8").write(json.dumps(report, ensure_ascii=False, indent=1))

    print("PROBE_DONE ok=%d weak=%d ok=%s weak=%s" % (len(ok_list), len(weak_list), ",".join(ok_list), ",".join(weak_list)), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
