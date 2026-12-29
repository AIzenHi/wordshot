# -*- coding: utf-8 -*-
"""WordShot 角色语音合成（可选构建脚本；需要本地 TTS 服务）。

读 tools/audio/voice_bank.json（6 角色 × 8 事件 = 48 条），逐条 POST 本地 TTS 服务
（默认 http://127.0.0.1:8080/v1/audio/speech，可用环境变量 TTS_ENDPOINT 覆盖；
voice_id = gw_claude / gw_gpt / gw_ds / gw_gemini / gw_glm / gw_kimi，音色表见 voice_bank.json），把 24 kHz 单声道 16-bit PCM 原始结果写到
--raw 目录（<hero>/<event>.wav）。断点续跑：已有且 > 6000 字节跳过。

用法（在仓库根目录）:
  python -X utf8 tools/audio/gen_voice.py --raw _raw/voice [--only hero/event] [--workers 2] [--seed 42]
"""
import argparse
import concurrent.futures
import io
import json
import os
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


def log(*a, **kw):
    with PRINT_LOCK:
        print(*a, flush=True)


def multipart(fields):
    b = "----ndvoice%d" % int(time.time() * 1000)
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


def run_job(j, raw_dir, seed_base):
    out = os.path.join(raw_dir, j["hero"], j["event"] + ".wav")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if os.path.exists(out) and os.path.getsize(out) > 6000:
        return {"id": j["id"], "ok": 1, "skip": 1}
    err = ""
    for attempt in range(5):
        used_seed = seed_base + attempt
        try:
            raw, dt = post(j["text"], j["voice"], j["instr"], 1.0, used_seed)
            if len(raw) % 2 != 0:
                raw = raw[:-1]
            sec = len(raw) / 2.0 / 24000.0
            if len(raw) < 12000 or sec < 0.6 or sec > 9.0:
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
    return {"id": j["id"], "ok": 0, "err": err[-160:], "voice": j["voice"]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bank", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "voice_bank.json"))
    ap.add_argument("--raw", required=True)
    ap.add_argument("--only", default="")
    ap.add_argument("--workers", type=int, default=2)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--log", default="")
    a = ap.parse_args()
    bank = json.load(open(a.bank, encoding="utf-8"))
    jobs = []
    for ln in bank["lines"]:
        hero = ln["hero"]
        ev = ln["event"]
        if a.only and a.only != hero + "/" + ev:
            continue
        vinfo = bank["voices"][hero]
        instr = "%s%s整条节奏紧凑利落，不要拖长音或长时间空白，像游戏内语音一样干脆。" % (bank["events"][ev], vinfo["tone"])
        jobs.append({"id": hero + "/" + ev, "hero": hero, "event": ev, "text": ln["text"], "voice": vinfo["voice"], "instr": instr})
    N = len(jobs)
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
            log("VOICE", json.dumps(res, ensure_ascii=False))
    summary = "done ok=%d fail=%d total=%d elapsed=%.1fmin" % (ok, fail, N, (time.time() - t_all) / 60.0)
    log("VOICE_FINISHED", summary)
    if a.log:
        open(a.log, "w", encoding="utf-8").write(summary + "\n")
    return 0 if fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
