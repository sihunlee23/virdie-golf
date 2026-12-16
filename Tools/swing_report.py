#!/usr/bin/env python3
"""
Virdie 자동 감지 정확도 분석 + 회귀 검사 (개발자용)

두 가지를 합니다.
  1) 실제 기록 분석 — 워치가 남긴 events.jsonl로 "+1?" 제안이 얼마나 맞았는지, 몇 번 놓쳤는지 계산
  2) 다시 돌려 보기(리플레이) — 지금 코드의 감지 규칙을 이 스크립트로 옮겨 와 motion.bin에 다시 적용.
     실제로 맞았던 스윙(수락·직접 +)은 계속 잡는지, 틀렸던 것(아니요)은 걸러지는지 확인
     → 감지 기준을 바꿀 때마다 돌리면 "예전보다 나빠졌는지" 자동으로 알 수 있음 (--check)

데이터 위치 (여러 개 가능, 폴더·zip 모두 가능)
  - download_swing_data.py로 받은 SwingDownloads/ (기본값)
  - 테스터가 공유한 Virdie-SwingData.zip

실행
  python3 swing_report.py                         # SwingDownloads 분석
  python3 swing_report.py ~/Downloads/*.zip        # zip들 분석
  python3 swing_report.py --csv report.csv         # 이벤트별 상세를 CSV로 (엑셀에서 열기)
  python3 swing_report.py --check                  # 회귀 검사: 기준 미달이면 종료 코드 1
  python3 swing_report.py --rot 11 --acc 3.5       # 기준을 바꿔 보면 어떻게 되는지 미리 보기

⚠️ 워치 코드(VirdieWatch Watch App/MotionRecorder.swift)의 SwingDetector·PuttDetector를 바꾸면
   아래 두 클래스도 똑같이 고칠 것. 그다음 --check 로 예전보다 나빠지지 않았는지 확인.
   (DETECTOR_VERSION 숫자를 맞춰 두면 헷갈리지 않음)
"""
import argparse
import csv
import json
import math
import os
import sys
import tempfile
import zipfile
from collections import Counter, defaultdict

import numpy as np

DETECTOR_VERSION = {"swing": 3, "putt": 2}
HERE = os.path.dirname(os.path.abspath(__file__))

# ── 회귀 검사 기준 (--check) ───────────────────────────
CHECK_TRUE_RECALL_MIN = 0.90      # 맞았던 스윙·퍼트 중 이만큼 이상은 계속 잡아야 함
CHECK_FALSE_KEPT_MAX = 0.50       # 틀렸던(아니요) 감지 중 이만큼 이하만 남아야 함


# ════════════════════════════════════════════════════════
#  워치 감지기 (MotionRecorder.swift와 똑같이 유지)
# ════════════════════════════════════════════════════════

class SwingDetector:
    """SwingDetector v3: 회전 + 가속도 + 걷기 필터"""
    rot_threshold = 10.0
    acc_threshold = 3.0
    acc_window = 0.3
    refractory = 5.0
    walk_pre = (-3.0, -0.9)
    walk_post = (1.0, 3.0)
    walk_rot_peak = 5.0
    walk_rot_peaks_before = 4      # 앞 구간 회전 봉우리
    walk_rot_peaks_after = 5       # 뒤 구간 (12/10: 4→5, 연습 스윙 많던 실제 스윙 살림)
    walk_step_acc = 0.15
    walk_steps_needed = 2

    def run(self, t, rot, acc, vert):
        """반환: [(최대 회전 시점, 최대 회전, 최대 가속도, 걷기로 버림 여부)]"""
        out = []
        last = -1e9
        n = len(t)
        i = 0
        while i < n:
            if rot[i] >= self.rot_threshold and t[i] - last >= self.refractory:
                start = t[i]
                w = (t >= start - self.acc_window) & (t <= start + self.acc_window)
                if acc[w].max() >= self.acc_threshold:
                    seg = np.where((t >= start) & (t <= start + self.acc_window))[0]
                    peak = seg[np.argmax(rot[seg])]
                    last = start
                    walking = self._walking(t, rot, vert, start)
                    out.append((float(t[peak]), float(rot[seg].max()), float(acc[w].max()), walking))
                    i = seg[-1] + 1
                    continue
            i += 1
        return out

    def _rhythm(self, t, rot, vert, a, b):
        w = (t >= a) & (t < b)
        r, v, tt = rot[w], vert[w], t[w]
        if len(r) < 3:
            return 0, 0
        rp = int(np.sum((r[1:-1] > self.walk_rot_peak) & (r[1:-1] >= r[:-2]) & (r[1:-1] > r[2:])))
        steps = []
        for k in range(1, len(v) - 1):
            if v[k] > self.walk_step_acc and v[k] >= v[k - 1] and v[k] > v[k + 1]:
                if not steps or tt[k] - steps[-1] > 0.3:
                    steps.append(tt[k])
        iv = np.diff(steps)
        return rp, int(np.sum((iv >= 0.35) & (iv <= 0.8)))

    def _walking(self, t, rot, vert, peak):
        br, bs = self._rhythm(t, rot, vert, peak + self.walk_pre[0], peak + self.walk_pre[1])
        ar, as_ = self._rhythm(t, rot, vert, peak + self.walk_post[0], peak + self.walk_post[1])
        return (br >= self.walk_rot_peaks_before and ar >= self.walk_rot_peaks_after) or \
               (bs >= self.walk_steps_needed and as_ >= self.walk_steps_needed)


class PuttDetector:
    """PuttDetector v2: y축 왕복(백스트로크 → 포워드)"""
    lobe_threshold = 0.6
    max_gap = 0.25
    back_duration = (0.15, 0.9)
    through_duration = (0.12, 0.7)
    peak_range = (1.3, 8.0)
    min_through_peak = 2.5
    through_ratio = 1.2
    max_rotation = 9.0
    max_acceleration = 4.0
    min_gravity_x = 0.55
    max_recent_lobes = 5
    walk_gravity_x = 0.6
    refractory = 3.0

    def __init__(self, back_sign=1.0):
        self.back_sign = back_sign

    def run(self, t, ry, rot, acc, gx):
        out, lobes, cur, last = [], [], None, -1e9
        for k in range(len(t)):
            sign = 1 if ry[k] >= self.lobe_threshold else (-1 if ry[k] <= -self.lobe_threshold else 0)
            if cur is not None and sign != cur["sign"]:
                cur["end"] = t[k]
                lobes.append(cur)
                cur = None
                lobes = lobes[-12:]
                hit = self._evaluate(lobes, last)
                if hit:
                    last = hit[0]
                    out.append(hit)
            if sign != 0:
                if cur is not None:
                    cur["peak"] = max(cur["peak"], abs(ry[k]))
                    cur["rot"] = max(cur["rot"], rot[k])
                    cur["acc"] = max(cur["acc"], acc[k])
                else:
                    cur = dict(sign=sign, start=t[k], end=t[k], peak=abs(ry[k]), rot=rot[k], acc=acc[k], gx=abs(gx[k]))
        return out

    def _evaluate(self, lobes, last):
        if len(lobes) < 2:
            return None
        b, th = lobes[-2], lobes[-1]
        ok = (b["sign"] != th["sign"] and th["start"] - b["end"] <= self.max_gap
              and th["end"] - last >= self.refractory
              and self.back_duration[0] <= b["end"] - b["start"] <= self.back_duration[1]
              and self.through_duration[0] <= th["end"] - th["start"] <= self.through_duration[1]
              and self.peak_range[0] <= max(b["peak"], th["peak"]) <= self.peak_range[1]
              and th["peak"] >= b["peak"] * self.through_ratio
              and th["peak"] >= self.min_through_peak
              and b["sign"] == self.back_sign
              and max(b["rot"], th["rot"]) < self.max_rotation
              and max(b["acc"], th["acc"]) < self.max_acceleration
              and b["gx"] >= self.min_gravity_x)
        if not ok:
            return None
        recent = [l for l in lobes[:-2] if b["start"] - l["end"] < 3.0 and l["gx"] >= self.walk_gravity_x]
        if len(recent) >= self.max_recent_lobes:
            return None
        return (float(th["end"]), float(b["peak"]), float(th["peak"]))


# ════════════════════════════════════════════════════════
#  데이터 읽기
# ════════════════════════════════════════════════════════

SAMPLE = np.dtype([("t", "<f4"), ("v", "<i2", (9,))])


def find_sessions(paths):
    """폴더·zip 안에서 motion.bin + events.jsonl 이 있는 세션 폴더를 모두 찾음 (같은 세션은 한 번만)"""
    found, tmp = {}, []
    for p in paths:
        p = os.path.expanduser(p)
        if p.endswith(".zip") and os.path.isfile(p):
            d = tempfile.mkdtemp(prefix="virdie_")
            tmp.append(d)
            with zipfile.ZipFile(p) as z:
                z.extractall(d)
            p = d
        for root, _, files in os.walk(p):
            if "events.jsonl" in files:
                name = os.path.basename(root)
                found.setdefault(name, root)
    return [found[k] for k in sorted(found)]


def load_session(folder):
    events = []
    with open(os.path.join(folder, "events.jsonl"), encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                try:
                    events.append(json.loads(line))
                except json.JSONDecodeError:
                    pass
    meta = {}
    if os.path.exists(os.path.join(folder, "meta.json")):
        with open(os.path.join(folder, "meta.json"), encoding="utf-8") as f:
            meta = json.load(f)
    motion = None
    mp = os.path.join(folder, "motion.bin")
    if os.path.exists(mp) and os.path.getsize(mp) >= SAMPLE.itemsize * 50:
        a = np.fromfile(mp, dtype=SAMPLE)
        v = a["v"].astype(float)
        motion = dict(t=a["t"].astype(float), ua=v[:, 0:3] / 1000, rr=v[:, 3:6] / 500, g=v[:, 6:9] / 10000)
    who = ""
    info = os.path.join(folder, "_upload_info.json")
    if os.path.exists(info):
        with open(info, encoding="utf-8") as f:
            first = f.readline()
            try:
                who = json.loads(first).get("nickname", "")
            except json.JSONDecodeError:
                pass
    if not who:
        who = os.path.basename(os.path.dirname(folder)) if "SwingDownloads" in folder else ""
    return events, meta, motion, who


# ════════════════════════════════════════════════════════
#  1) 실제 기록 분석
# ════════════════════════════════════════════════════════

OUTCOMES = ("suggest-accept", "suggest-dismiss", "suggest-timeout", "suggest-manual")


def label_detections(events):
    """감지 이벤트마다 정답 붙이기
    true  : 제안 → 수락, 제안 중 직접 +, 직접 + 직후의 감지(covered)
    false : 제안 → 아니요
    unknown : 제안이 그냥 사라짐(timeout), 그린 근처·제안 중이라 안 띄움 등"""
    out = []
    for i, e in enumerate(events):
        kind = {"swing": "full", "putt-like": "putt"}.get(e.get("type"))
        if not kind:
            continue
        result = e.get("result", "")
        label, outcome = "unknown", ""
        if result == "suggested":
            for f in events[i + 1:]:
                if f.get("type") in OUTCOMES:
                    outcome = f["type"]
                    break
                if f.get("type") in ("swing", "putt-like") and f.get("result") == "suggested":
                    break
            label = {"suggest-accept": "true", "suggest-manual": "true",
                     "suggest-dismiss": "false"}.get(outcome, "unknown")
        elif result == "covered":
            label = "true"
        out.append(dict(t=float(e.get("t", 0)), kind=kind, result=result, outcome=outcome, label=label,
                        rot=e.get("rot"), acc=e.get("acc"), hole=e.get("hole")))
    return out


def manual_shots(events):
    """직접 누른 +(스윙)·퍼트+ 시각 (제안을 수락해서 생긴 + 는 제외)"""
    return [(("full" if e["type"] == "stroke+" else "putt"), float(e.get("t", 0)))
            for e in events if e.get("type") in ("stroke+", "putt+") and e.get("source") != "suggest"]


def count_missed(shots, times_by_kind):
    """직접 누른 + 근처(앞 10초 ~ 뒤 40초)에 감지가 하나도 없으면 '놓침'
    (치기 직전에 +를 누르므로 감지는 보통 + 뒤에 옴)"""
    missed, total = Counter(), Counter()
    for kind, t in shots:
        total[kind] += 1
        if not any(t - 10 <= d <= t + 40 for d in times_by_kind[kind]):
            missed[kind] += 1
    return missed, total


# ════════════════════════════════════════════════════════
#  2) 다시 돌려 보기
# ════════════════════════════════════════════════════════

def replay(motion, meta):
    t, ua, rr, g = motion["t"], motion["ua"], motion["rr"], motion["g"]
    rot = np.linalg.norm(rr, axis=1)
    acc = np.linalg.norm(ua, axis=1)
    gn = g / np.maximum(np.linalg.norm(g, axis=1, keepdims=True), 1e-6)
    vert = -(ua * gn).sum(axis=1)
    swings = SwingDetector().run(t, rot, acc, vert)
    back_sign = 1.0 if meta.get("wrist", "left") == "left" else -1.0
    putts = PuttDetector(back_sign).run(t, rr[:, 1], rot, acc, g[:, 0])
    return swings, putts


def matched(t_event, candidates, kind):
    """기록된 감지 시각 근처에 리플레이 감지가 있는지 (v3는 기록이 3초 늦음)"""
    lo, hi = (t_event - 4.5, t_event + 1.0) if kind == "full" else (t_event - 2.0, t_event + 1.0)
    return any(lo <= c <= hi for c in candidates)


# ════════════════════════════════════════════════════════

def pct(a, b):
    return f"{a / b * 100:.0f}% ({a}/{b})" if b else "–"


def main():
    ap = argparse.ArgumentParser(description="Virdie 자동 감지 정확도 분석 + 회귀 검사")
    ap.add_argument("paths", nargs="*", default=[os.path.join(HERE, "SwingDownloads")])
    ap.add_argument("--csv", help="감지 이벤트별 상세를 저장할 CSV 경로")
    ap.add_argument("--check", action="store_true", help="회귀 검사: 기준 미달이면 종료 코드 1")
    ap.add_argument("--rot", type=float, help="스윙 회전 기준 바꿔 보기 (rad/s)")
    ap.add_argument("--acc", type=float, help="스윙 가속도 기준 바꿔 보기 (g)")
    args = ap.parse_args()
    if args.rot:
        SwingDetector.rot_threshold = args.rot
    if args.acc:
        SwingDetector.acc_threshold = args.acc

    sessions = find_sessions(args.paths)
    if not sessions:
        sys.exit("세션을 찾지 못했어요. 폴더나 zip 경로를 확인해 주세요.")

    total = defaultdict(Counter)
    rows = []
    print(f"\n감지기: 스윙 v{DETECTOR_VERSION['swing']} (회전 ≥ {SwingDetector.rot_threshold}, 가속 ≥ {SwingDetector.acc_threshold}g, 걷기 필터) · 퍼트 v{DETECTOR_VERSION['putt']}")
    print(f"세션 {len(sessions)}개\n")
    print(f"{'세션':<28}{'사람':<8}{'분':>5}  {'스윙 제안 맞음':<14}{'놓친 샷':<10}{'리플레이: 맞은 것 유지 / 틀린 것 남음'}")

    for folder in sessions:
        events, meta, motion, who = load_session(folder)
        name = os.path.basename(folder)
        dets = label_detections(events)
        shots = manual_shots(events)
        # 워치에서 감지가 켜져 있던 세션만 '실제 감지율'에 넣음 (초기 수집 전용 세션 제외)
        live_on = any(e.get("type") == "start" and e.get("suggest") for e in events)
        minutes = (motion["t"][-1] / 60) if motion is not None else 0

        c = Counter()
        for d in dets:
            c[f"{d['kind']}:{d['label']}"] += 1
            c[f"{d['kind']}:result:{d['result']}"] += 1
            if d["result"] == "suggested":
                c[f"{d['kind']}:suggested"] += 1
                c[f"{d['kind']}:outcome:{d['outcome'] or 'none'}"] += 1
        c["walk-rejected"] += sum(1 for e in events if e.get("type") == "walk-rejected")
        if live_on:
            miss, tot = count_missed(shots, {k: [d["t"] for d in dets if d["kind"] == k] for k in ("full", "putt")})
            for k in ("full", "putt"):
                c[f"{k}:missed"] += miss[k]
                c[f"{k}:shots"] += tot[k]
        c["minutes"] += minutes

        rep_note = "모션 없음"
        if motion is not None:
            swings, putts = replay(motion, meta)
            kept_sw = [s[0] for s in swings if not s[3]]
            kept_pt = [p[0] for p in putts]
            c["replay:full"] += len(kept_sw)
            c["replay:putt"] += len(kept_pt)
            c["replay:walk"] += sum(1 for s in swings if s[3])
            for d in dets:
                cands = kept_sw if d["kind"] == "full" else kept_pt
                hit = matched(d["t"], cands, d["kind"])
                d["replay"] = "잡음" if hit else "안 잡음"
                if d["label"] in ("true", "false"):
                    c[f"replay:{d['label']}"] += 1
                    c[f"replay:{d['label']}:hit"] += hit
            # 리플레이 기준 감지율: 직접 누른 샷 근처에 지금 규칙의 감지가 있는지 (모든 세션)
            rmiss, rtot = count_missed(shots, {"full": kept_sw, "putt": kept_pt})
            for k in ("full", "putt"):
                c[f"replay:{k}:missed"] += rmiss[k]
                c[f"replay:{k}:shots"] += rtot[k]
            rep_note = f"{pct(c['replay:true:hit'], c['replay:true'])} / {pct(c['replay:false:hit'], c['replay:false'])}"

        good = c["full:outcome:suggest-accept"] + c["full:outcome:suggest-manual"]
        judged = good + c["full:outcome:suggest-dismiss"]
        missed_note = f"{c['full:missed']}/{c['full:shots']}" if live_on else "감지 꺼짐"
        print(f"{name[:27]:<28}{(who or '-')[:7]:<8}{minutes:>5.0f}  {pct(good, judged):<14}"
              f"{missed_note:<10}{rep_note}")
        for k, v in c.items():
            total["all"][k] += v
        for d in dets:
            rows.append(dict(session=name, who=who, **d))

    a = total["all"]
    print("\n━━━━━━━━━━ 전체 요약 ━━━━━━━━━━")
    print(f"기록 시간: {a['minutes']:.0f}분")
    for kind, title in (("full", "스윙"), ("putt", "퍼트")):
        good = a[f"{kind}:outcome:suggest-accept"] + a[f"{kind}:outcome:suggest-manual"]
        bad = a[f"{kind}:outcome:suggest-dismiss"]
        to = a[f"{kind}:outcome:suggest-timeout"]
        detected_shots = a[f"{kind}:shots"] - a[f"{kind}:missed"]
        print(f"\n[{title}]")
        print(f"  제안 정확도 (맞음 / 맞음+아니요)   : {pct(good, good + bad)}")
        print(f"  제안을 그냥 둔 경우 (판단 불가)     : {to}회")
        print(f"  감지율 (직접 누른 샷 중 감지된 것)  : {pct(detected_shots, a[f'{kind}:shots'])}  ← 워치 감지가 켜져 있던 세션")
        print(f"  감지됐지만 안 띄움 (이미 +/그린 등) : covered {a[f'{kind}:result:covered']}, "
              f"green {a[f'{kind}:result:green']}, busy {a[f'{kind}:result:busy']}, "
              f"far {a[f'{kind}:result:far']}, no-stroke {a[f'{kind}:result:no-stroke']}")
    print(f"\n걷기 필터로 버린 동작(워치 기록): {a['walk-rejected']}회")
    print(f"\n[리플레이 — 지금 규칙으로 다시 돌린 결과]")
    print(f"  맞았던 감지를 계속 잡는 비율 : {pct(a['replay:true:hit'], a['replay:true'])}")
    print(f"  틀렸던 감지가 남는 비율       : {pct(a['replay:false:hit'], a['replay:false'])}")
    for kind, title in (("full", "스윙"), ("putt", "퍼트")):
        got = a[f"replay:{kind}:shots"] - a[f"replay:{kind}:missed"]
        print(f"  {title} 감지율 (직접 누른 샷 기준, 모든 세션) : {pct(got, a[f'replay:{kind}:shots'])}")
    print(f"  감지 수: 스윙 {a['replay:full']} · 퍼트 {a['replay:putt']} · 걷기로 버림 {a['replay:walk']}")
    if a["replay:false"] == 0:
        print("  ※ '아니요'를 누른 기록이 아직 없어서 오탐 판단 근거가 부족해요.")

    if args.csv:
        keys = ["session", "who", "t", "kind", "result", "outcome", "label", "replay", "rot", "acc", "hole"]
        with open(args.csv, "w", newline="", encoding="utf-8-sig") as f:
            w = csv.DictWriter(f, fieldnames=keys, extrasaction="ignore")
            w.writeheader()
            w.writerows(rows)
        print(f"\n상세 CSV: {args.csv}")

    if args.check:
        failures = []
        if a["replay:true"] and a["replay:true:hit"] / a["replay:true"] < CHECK_TRUE_RECALL_MIN:
            failures.append(f"맞았던 감지 유지율이 {CHECK_TRUE_RECALL_MIN:.0%} 미만")
        if a["replay:false"] and a["replay:false:hit"] / a["replay:false"] > CHECK_FALSE_KEPT_MAX:
            failures.append(f"틀렸던 감지가 {CHECK_FALSE_KEPT_MAX:.0%} 넘게 남음")
        print("\n회귀 검사:", "✅ 통과" if not failures else "❌ " + " / ".join(failures))
        sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
