# -*- coding: utf-8 -*-
"""WordShot — P1: synthesize the 36 English quote lines with the local TTS service.

Reads scripts/quotes_data.gd, fills each line's ___ with the answer, and POSTs the full
English sentence to the local TTS service (default http://127.0.0.1:8080, override with
TTS_ENDPOINT) with the single clear voice `gw_gpt`.
Writes 24 kHz mono raw WAVs to <raw>/quotes/<quote_id>.wav (resumable: existing files
> 6000 bytes are skipped), then finalize_voice.py converts them to 48 kHz stereo -1.5 dBFS
in audio/voice/quotes/<quote_id>.wav.

Usage (from the repo root):
  python -X utf8 tools/audio/gen_quotes.py --raw _raw/voice_quotes [--workers 3]
"""
import argparse
import concurrent.futures
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.request
import wave

sys.stdout.reconfigure(encoding="utf-8", errors="replace")
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
PRINT_LOCK = threading.Lock()
ENDPOINT = os.environ.get("TTS_ENDPOINT", "http://127.0.0.1:8080/v1/audio/speech")
VOICE = "gw_gpt"
INSTR = "英文电影台词朗读：清晰自然、有电影对白的画面感，语速适中偏慢，吐字清楚，句尾干脆，不要拖长音。"


def log(*a, **kw):
    with PRINT_LOCK:
        print(*a, flush=True)


def multipart(fields):
    b = "----wsquote%d" % int(time.time() * 1000)
    parts = []
    for k, v in fields.items():
        parts.append(('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n' % (b, k, v)).encode("utf-8"))
    parts.append(("--%s--\r\n" % b).encode("utf-8"))
    return b"".join(parts), "multipart/form-data; boundary=%s" % b


def post(text, voice, instr, cfg, seed, timeout=300):
    f = {"text": text, "voice_id": voice, "cfg_scale": str(cfg), "seed": str(seed), "instruction": instr}
    body, ctype = multipart(f)
    req = urllib.request.Request(ENDPOINT, data=body, headers={"Content-Type": ctype})
    t0 = time.time()
    with OPENER.open(req, timeout=timeout) as r:
        raw = r.read()
    return raw, time.time() - t0


def load_quotes(path):
    s = open(path, encoding="utf-8").read()
    out = []
    for m in re.finditer(r'\{"id": "([a-z0-9_]+)".*?"line": "([^"]+)".*?"answer": "([^"]+)"', s, flags=re.S):
        qid, line, ans = m.group(1), m.group(2), m.group(3)
        out.append({"id": qid, "text": line.replace("___", ans), "answer": ans})
    return out


def run_job(j, raw_dir, seed_base):
    out = os.path.join(raw_dir, "quotes", j["id"] + ".wav")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if os.path.exists(out) and os.path.getsize(out) > 6000:
        return {"id": j["id"], "ok": 1, "skip": 1}
    err = ""
    for attempt in range(5):
        used_seed = seed_base + attempt
        try:
            raw, dt = post(j["text"], VOICE, INSTR, 1.0, used_seed)
            if len(raw) % 2 != 0:
                raw = raw[:-1]
            sec = len(raw) / 2.0 / 24000.0
            if len(raw) < 12000 or sec < 1.0 or sec > 12.0:
                err = "bad_len %.2fs %d bytes seed=%d" % (sec, len(raw), used_seed)
                time.sleep(1.0)
                continue
            with wave.open(out, "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(2)
                w.setframerate(24000)
                w.writeframes(raw)
            return {"id": j["id"], "ok": 1, "sec": round(sec, 2), "dt": round(dt, 1), "seed": used_seed}
        except urllib.error.HTTPError as e:
            try:
                body = e.read()[:160].decode("utf-8", "replace")
            except Exception:
                body = ""
            err = "HTTP %s %s" % (e.code, body)
            time.sleep(2.0 + attempt * 2)
        except Exception as e:
            err = "%s: %s" % (type(e).__name__, str(e)[:120])
            time.sleep(2.0 + attempt * 2)
    return {"id": j["id"], "ok": 0, "err": err[-160:]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quotes", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scripts", "quotes_data.gd"))
    ap.add_argument("--raw", required=True)
    ap.add_argument("--only", default="")
    ap.add_argument("--workers", type=int, default=3)
    ap.add_argument("--seed", type=int, default=142)
    ap.add_argument("--log", default="")
    a = ap.parse_args()
    jobs = [q for q in load_quotes(a.quotes) if (not a.only or a.only == q["id"])]
    ok = fail = 0
    t_all = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, a.workers)) as ex:
        futs = [ex.submit(run_job, j, a.raw, a.seed) for j in jobs]
        for fut in concurrent.futures.as_completed(futs):
            res = fut.result()
            if res.get("ok"):
                ok += 1
            else:
                fail += 1
            log("QUOTE", res)
    summary = "done ok=%d fail=%d total=%d elapsed=%.1fmin" % (ok, fail, len(jobs), (time.time() - t_all) / 60.0)
    log("QUOTES_FINISHED", summary)
    if a.log:
        open(a.log, "w", encoding="utf-8").write(summary + "\n")
    return 0 if fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
