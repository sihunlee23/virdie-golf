#!/usr/bin/env python3
"""
Virdie 스윙 데이터 내려받기 (개발자용)

사용자들이 앱에서 동의 후 자동 전송한 스윙 데이터를 Firestore에서 받아
원래 파일(motion.bin, events.jsonl, meta.json ...)로 복원합니다.

준비 (처음 한 번)
  1) pip3 install firebase-admin
  2) Firebase 콘솔 → 프로젝트 설정 → 서비스 계정 → "새 비공개 키 생성"
     → 받은 JSON을 이 폴더에 serviceAccount.json 으로 저장 (Git에 올리지 마세요!)

실행
  python3 download_swing_data.py                # 새로 올라온 것만 SwingDownloads/ 에 저장
  python3 download_swing_data.py --all          # 이미 받은 것도 다시
  python3 download_swing_data.py --delete       # 받은 뒤 서버에서 지움 (저장 공간 절약)

저장 위치: SwingDownloads/<닉네임 또는 uid 앞 6자리>/<세션 폴더>/<파일>
"""
import argparse
import json
import os
import sys

try:
    import firebase_admin
    from firebase_admin import credentials, firestore
except ImportError:
    sys.exit("firebase-admin이 필요해요:  pip3 install firebase-admin")

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "SwingDownloads")
SEEN = os.path.join(OUT, ".downloaded.json")


def safe(name) -> str:
    """폴더·파일 이름으로 쓸 수 있게 정리 (닉네임·파일명은 사용자가 보낸 값이라 그대로 믿지 않음)
    - 글자·숫자·- _ . 공백만 남김, 앞쪽 점 제거('..'·숨김 파일 방지), 80자 제한"""
    text = "".join(c if c.isalnum() or c in "-_. " else "_" for c in str(name or ""))
    text = text.strip().lstrip(".").strip()[:80]
    return text or "unknown"


def inside(base: str, path: str) -> bool:
    """path 가 base 폴더 안에 있는지 (최종 경로 기준)"""
    base = os.path.realpath(base)
    return os.path.commonpath([base, os.path.realpath(path)]) == base


def unique_path(path: str, data: bytes, doc_id: str) -> str:
    """같은 이름의 파일이 이미 있으면: 내용이 같으면 그대로, 다르면 업로드 ID를 붙인 새 이름 (덮어쓰기 방지)"""
    if not os.path.exists(path):
        return path
    with open(path, "rb") as f:
        if f.read() == data:
            return path
    stem, ext = os.path.splitext(path)
    return f"{stem}__{safe(doc_id)[:20]}{ext}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--key", default=os.path.join(HERE, "serviceAccount.json"))
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--delete", action="store_true")
    args = ap.parse_args()

    if not os.path.exists(args.key):
        sys.exit(f"서비스 계정 키가 없어요: {args.key}")
    firebase_admin.initialize_app(credentials.Certificate(args.key))
    db = firestore.client()

    os.makedirs(OUT, exist_ok=True)
    seen = set(json.load(open(SEEN))) if os.path.exists(SEEN) and not args.all else set()

    count = 0
    for doc in db.collection("swingUploads").stream():
        meta = doc.to_dict()
        if doc.id in seen or not meta.get("complete"):
            continue
        chunks = sorted(doc.reference.collection("chunks").stream(), key=lambda c: c.to_dict()["index"])
        if len(chunks) != meta.get("chunkCount"):
            print(f"  ! 조각 누락: {doc.id} ({len(chunks)}/{meta.get('chunkCount')})")
            continue
        data = b"".join(bytes(c.to_dict()["data"]) for c in chunks)
        if isinstance(meta.get("bytes"), int) and len(data) != meta["bytes"]:
            print(f"  ! 크기 불일치: {doc.id} (받은 {len(data):,} / 신고 {meta['bytes']:,} bytes) — 건너뜀")
            continue
        who = safe(meta.get("nickname") or str(meta.get("ownerUID", ""))[:6])
        folder = os.path.join(OUT, who, safe(meta.get("session", "session")))
        path = os.path.join(folder, safe(meta.get("fileName", doc.id)))
        if not inside(OUT, path):
            print(f"  ! 저장 위치가 SwingDownloads 밖: {doc.id} — 건너뜀")
            continue
        os.makedirs(folder, exist_ok=True)
        path = unique_path(path, data, doc.id)
        with open(path, "wb") as f:
            f.write(data)
        # 업로드 정보도 옆에 남겨 둠 (앱 버전, 기기 등)
        info = {k: (str(v) if k == "createdAt" else v) for k, v in meta.items()}
        with open(os.path.join(folder, "_upload_info.json"), "a") as f:
            f.write(json.dumps(info, ensure_ascii=False) + "\n")
        print(f"  ✓ {who}/{meta.get('session')}/{meta.get('fileName')}  {len(data):,} bytes")
        seen.add(doc.id)
        count += 1
        if args.delete:
            for c in chunks:
                c.reference.delete()
            doc.reference.delete()

    json.dump(sorted(seen), open(SEEN, "w"))
    print(f"완료: 새 파일 {count}개 → {OUT}")


if __name__ == "__main__":
    main()
