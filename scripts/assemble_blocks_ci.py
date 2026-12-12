# -*- coding: utf-8 -*-
"""
Runs on GitHub Actions macOS runner:
Takes bundled `AKTBiletter/Resources/audio/qa/*.mp3` + `AKTBiletter/Resources/data/tickets.json`,
generates chimes + 10s silence, assembles all 9 Courier Mode `audio/blocks/block_1..9.mp3`,
and updates exact chapter timestamps in `tickets.json` right before xcodebuild.
"""

import json
import subprocess
from pathlib import Path

RES = Path("AKTBiletter/BundleData")
QA_DIR = RES / "audio" / "qa"
BLK_DIR = RES / "audio" / "blocks"
TMP_DIR = Path("/tmp/akt_fx")
TICKETS_JSON = RES / "data" / "tickets.json"

BLK_DIR.mkdir(parents=True, exist_ok=True)
TMP_DIR.mkdir(parents=True, exist_ok=True)
BITRATE = "64k"


def run_ffmpeg(args):
    subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", *args], check=True)


def get_dur(p: Path) -> float:
    out = subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "default=noprint_wrappers=1:nokey=1", str(p)],
        text=True,
    )
    return round(float(out.strip()), 3)


def make_fx():
    ct = TMP_DIR / "chime_think.mp3"
    ca = TMP_DIR / "chime_answer.mp3"
    s04 = TMP_DIR / "sil_04.mp3"
    s10 = TMP_DIR / "sil_10.mp3"
    s15 = TMP_DIR / "sil_15.mp3"

    run_ffmpeg([
        "-f", "lavfi", "-i",
        "aevalsrc='0.18*sin(2*PI*523.25*t)*exp(-9*t)*(lt(t,0.16)) + 0.18*sin(2*PI*659.25*(t-0.14))*exp(-8*(t-0.14))*(gte(t,0.14))':s=24000:d=0.45",
        "-ac", "1", "-ar", "24000", "-b:a", BITRATE, str(ct),
    ])
    run_ffmpeg([
        "-f", "lavfi", "-i",
        "aevalsrc='0.18*sin(2*PI*659.25*t)*exp(-9*t)*(lt(t,0.16)) + 0.18*sin(2*PI*783.99*(t-0.14))*exp(-8*(t-0.14))*(gte(t,0.14))':s=24000:d=0.45",
        "-ac", "1", "-ar", "24000", "-b:a", BITRATE, str(ca),
    ])
    for p, d in ((s04, "0.4"), (s10, "10.0"), (s15, "1.5")):
        run_ffmpeg(["-f", "lavfi", "-i", "anullsrc=r=24000:cl=mono", "-t", d, "-ac", "1", "-ar", "24000", "-b:a", BITRATE, str(p)])
    return {"ct": ct, "ca": ca, "s04": s04, "s10": s10, "s15": s15}


def main():
    fx = make_fx()
    d_ct, d_ca, d_04, d_10, d_15 = (get_dur(fx[k]) for k in ("ct", "ca", "s04", "s10", "s15"))

    data = json.loads(TICKETS_JSON.read_text(encoding="utf-8"))
    for blk in data["blocks"]:
        bid = blk["id"]
        qids = blk["qaIds"]
        out_mp3 = BLK_DIR / f"block_{bid}.mp3"
        clist = TMP_DIR / f"concat_{bid}.txt"
        lines = []
        chapters = []
        cur = 0.0

        def add(p: Path):
            lines.append(f"file '{p.resolve().as_posix()}'")

        for idx, qid in enumerate(qids):
            qp = QA_DIR / f"{qid}_q.mp3"
            ap = QA_DIR / f"{qid}_a.mp3"
            qd, ad = get_dur(qp), get_dur(ap)

            qs = round(cur, 3); add(qp); cur += qd; qe = round(cur, 3)
            add(fx["s04"]); cur += d_04
            add(fx["ct"]); cur += d_ct
            ts = round(cur, 3); add(fx["s10"]); cur += d_10; te = round(cur, 3)
            add(fx["ca"]); cur += d_ca
            add(fx["s04"]); cur += d_04
            a_s = round(cur, 3); add(ap); cur += ad; a_e = round(cur, 3)
            if idx < len(qids) - 1:
                add(fx["s15"]); cur += d_15

            chapters.append({
                "qaId": qid, "qStart": qs, "qEnd": qe,
                "thinkStart": ts, "thinkEnd": te,
                "aStart": a_s, "aEnd": a_e, "end": round(cur, 3),
            })

        clist.write_text("\n".join(lines), encoding="utf-8")
        run_ffmpeg(["-f", "concat", "-safe", "0", "-i", str(clist), "-ac", "1", "-ar", "24000", "-b:a", BITRATE, "-write_xing", "1", str(out_mp3)])
        blk["duration"] = get_dur(out_mp3)
        blk["chapters"] = chapters
        print(f"Built Block {bid}: {blk['duration']:.1f}s ({out_mp3.stat().st_size // 1024} KB)")

    TICKETS_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    print("All 9 Courier Mode blocks assembled and tickets.json synced!")


if __name__ == "__main__":
    main()
