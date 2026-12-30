# -*- coding: utf-8 -*-
"""WordShot M2 P1 — assemble logs/quote_voice_hero_report.json from:
  - <raw>/_results_<hero>.json      (gen_quotes_v2.py per-hero state: seed/instr/attempts)
  - <final-report>                 (finalize_voice.py output: raw_sec/sec/peak_db/rms_db/ok)
  - <probe>                        (quote_voice_voices_probe.json: which voices are fallback)
  - generic audio/voice/quotes/<quote_id>.wav durations (for the 0.5x..2x sanity check)
and run the extra random-sample self-check (3 quotes per hero vs generic duration).

Usage (from the repo root):
  python -X utf8 tools/audio/build_quote_voice_report.py \
      --raw _raw/voice_quotes_v2 \
      --final-report logs/quote_voice_hero_finalize.json \
      --probe logs/quote_voice_voices_probe.json \
      --out logs/quote_voice_hero_report.json \
      --out-dir audio/voice/quotes --generic-dir audio/voice/quotes \
      --quotes scripts/quotes_data.gd
"""
import argparse
import io
import json
import os
import random
import re
import sys
import wave

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
HEROES = ["nova", "mira", "blaze", "luna", "volt", "echo"]
DEFAULT_VOICES = {"nova": "gw_gpt", "mira": "gw_gemini", "blaze": "gw_ds", "luna": "gw_kimi", "volt": "gw_glm", "echo": "gw_claude"}
RATIO_MIN, RATIO_MAX = 0.5, 2.0


def load_quote_ids(path):
    s = open(path, encoding="utf-8").read()
    return re.findall(r'\{"id": "([a-z0-9_]+)"', s)


def wav_sec(path):
    try:
        with wave.open(path, "rb") as w:
            return w.getnframes() / float(w.getframerate())
    except Exception:
        return 0.0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True)
    ap.add_argument("--final-report", required=True)
    ap.add_argument("--probe", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--generic-dir", required=True)
    ap.add_argument("--quotes", default="scripts/quotes_data.gd")
    ap.add_argument("--sample-seed", type=int, default=20261229)
    ap.add_argument("--samples-per-hero", type=int, default=3)
    a = ap.parse_args()

    qids = load_quote_ids(a.quotes)
    probe = json.load(open(a.probe, encoding="utf-8"))
    voices = DEFAULT_VOICES.copy()
    probe_fallback = {h: bool(probe.get("voices", {}).get(h, {}).get("fallback", False)) for h in HEROES}
    for h, v in probe.get("voices", {}).items():
        if v.get("voice_id"):
            voices[h] = v["voice_id"]

    fin = json.load(open(a.final_report, encoding="utf-8"))
    fin_map = {}
    for it in fin.get("items", []):
        fin_map[(it.get("hero"), it.get("event"))] = it

    generic_sec = {q: round(wav_sec(os.path.join(a.generic_dir, q + ".wav")), 3) for q in qids}

    items = []
    hero_summary = {}
    rnd = random.Random(a.sample_seed)
    sample_checks = {}
    for hero in HEROES:
        state = {}
        sp = os.path.join(a.raw, "_results_%s.json" % hero)
        if os.path.exists(sp):
            try:
                for r in json.load(open(sp, encoding="utf-8")):
                    state[r.get("quote_id")] = r
            except Exception as e:
                print("WARN bad state", sp, e)
        out_dir = os.path.join(a.out_dir, hero)
        done = failed = 0
        hero_items = []
        for q in qids:
            r = state.get(q, {})
            f = fin_map.get((hero, q))
            gsec = generic_sec.get(q, 0.0)
            raw_ok = bool(r.get("ok"))
            final_ok = bool(f and f.get("ok"))
            ok = bool(raw_ok and final_ok)
            sec = f.get("sec") if f else 0.0
            rec = {
                "hero": hero,
                "quote_id": q,
                "ok": ok,
                "raw_sec": f.get("raw_sec") if f else r.get("raw_sec", 0.0),
                "sec": sec,
                "peak_db": f.get("peak_db") if f else None,
                "rms_db": f.get("rms_db") if f else None,
                "trim_sec": r.get("trim_sec"),
                "generic_sec": gsec,
                "ratio_vs_generic": round(sec / gsec, 3) if (sec and gsec) else None,
                "seed": r.get("seed"),
                "instr_variant": r.get("instr_variant"),
                "attempt": r.get("attempt"),
                "attempts": len(r.get("attempts", [])) if r.get("attempts") else 0,
                "file": "%s/%s.wav" % (hero, q),
                "err": None if ok else (r.get("err") or ("finalize_missing" if raw_ok else "not_generated_or_rejected")),
            }
            hero_items.append(rec)
            items.append(rec)
            if ok:
                done += 1
            else:
                failed += 1
        # actual files on disk in the hero dir
        files = sorted(fn for fn in os.listdir(out_dir) if fn.endswith(".wav")) if os.path.isdir(out_dir) else []
        expected_files = sorted(q + ".wav" for q in qids if any(it["quote_id"] == q and it["ok"] for it in hero_items))
        # sample self-check: pick up to N completed quotes, compare duration to the generic read
        done_ids = [it["quote_id"] for it in hero_items if it["ok"]]
        picks = rnd.sample(done_ids, min(a.samples_per_hero, len(done_ids)))
        checks = []
        for q in picks:
            fp = os.path.join(out_dir, q + ".wav")
            s_hero = wav_sec(fp)
            g = generic_sec.get(q, 0.0)
            ratio = round(s_hero / g, 3) if g > 0 else None
            suspicious = bool(ratio is None or ratio < RATIO_MIN or ratio > RATIO_MAX)
            checks.append({"quote_id": q, "hero_sec": round(s_hero, 3), "generic_sec": round(g, 3), "ratio": ratio, "suspicious": suspicious})
        sample_checks[hero] = {"samples": checks, "any_suspicious": any(c["suspicious"] for c in checks)}
        hero_summary[hero] = {
            "voice_id": voices.get(hero, ""),
            "probe_ok": bool(probe.get("voices", {}).get(hero, {}).get("ok", False)),
            "fallback": bool(probe_fallback.get(hero, False) or len(files) == 0),
            "probe_fallback": probe_fallback.get(hero, False),
            "done": done,
            "failed": failed,
            "total": len(qids),
            "files_on_disk": len(files),
            "files_match_expected": files == expected_files,
            "out_dir": "audio/voice/quotes/%s" % hero,
            "sample_check": sample_checks[hero],
        }

    done_total = sum(1 for it in items if it["ok"])
    any_suspicious = {h: hero_summary[h]["sample_check"]["any_suspicious"] for h in HEROES}
    report = {
        "version": 2,
        "generated_by": "tools/audio/build_quote_voice_report.py",
        "expected_total": len(HEROES) * len(qids),
        "done_total": done_total,
        "failed_total": len(items) - done_total,
        "target_peak_db": -1.5,
        "criteria": {
            "trim_sec": [0.6, 5.0],
            "raw_sec_hard": [0.6, 7.5],
            "sec_ratio_vs_generic": [RATIO_MIN, RATIO_MAX],
            "trim_rms_db_min": -34.0,
            "trim_active_ratio_min": 0.40,
            "trim_silence_ratio_max": 0.50,
            "finalize_ok": "0.35 <= sec <= 5.0 and |peak_db - (-1.5)| <= 0.6 (finalize_voice.py)",
            "max_attempts": 5,
            "instruction_variants": ["en", "zh", "en_persona"],
            "note": "Each line is retried up to 5 times with rotated seed/instruction. A line is only written when it passes; only complete raw files are passed to finalize_voice.py, and only finalized files appear in audio/voice/quotes/{hero}/. Missing lines fall back to the generic audio/voice/quotes/{quote_id}.wav at runtime.",
        },
        "fallback": {h: hero_summary[h]["fallback"] for h in HEROES},
        "summary": {
            "heroes": hero_summary,
            "done_total": done_total,
            "failed_total": len(items) - done_total,
            "fallback": {h: hero_summary[h]["fallback"] for h in HEROES},
            "sample_check_any_suspicious": any_suspicious,
        },
        "generic_sec": generic_sec,
        "items": items,
    }
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    io.open(a.out, "w", encoding="utf-8").write(json.dumps(report, ensure_ascii=False, indent=1))
    for h in HEROES:
        s = hero_summary[h]
        print("HERO %-6s done=%2d failed=%2d files=%2d match=%s fallback=%s samples_suspicious=%s" % (h, s["done"], s["failed"], s["files_on_disk"], s["files_match_expected"], s["fallback"], s["sample_check"]["any_suspicious"]))
    print("QUOTE_HERO_REPORT done=%d failed=%d total=%d fallback=%s" % (done_total, len(items) - done_total, len(items), json.dumps(report["fallback"])), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
