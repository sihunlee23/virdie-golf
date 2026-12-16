#!/bin/bash
#
# Virdie 자동 검사 한 번에 돌리기 (개발자용)
#   ① 핵심 로직 테스트   — 점수·핸디캡·통계·타수 입력·같이 기록 잠금·동기화 병합 (VirdieTests, swift test)
#   ② 보안 규칙 테스트   — Firestore 규칙 87가지 (Tools/rules-test, Firebase 에뮬레이터)
#   ③ 자동 감지 회귀 검사 — 맞았던 스윙·퍼트를 지금 규칙도 잡는지 (Tools/swing_report.py --check)
#
# 실행: 프로젝트 폴더에서  ./Tools/run_checks.sh
# 코드를 고친 뒤, TestFlight에 올리기 전에 한 번씩 돌려 주세요.
#
set -u
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
results=()

run() {   # run "이름" 명령...
    local name="$1"; shift
    echo; echo "━━━━━━━━ $name ━━━━━━━━"
    if "$@"; then results+=("✅ $name"); else results+=("❌ $name"); fi
}

skip() { echo; echo "━━━━━━━━ $1 ━━━━━━━━"; echo "건너뜀: $2"; results+=("⏭  $1 — $2"); }

# ① 핵심 로직
if command -v swift >/dev/null; then
    run "① 핵심 로직 테스트" bash -c "cd '$ROOT/VirdieTests' && swift test"
else
    skip "① 핵심 로직 테스트" "swift 명령 없음 (Xcode 설치 필요)"
fi

# ② 보안 규칙
# Homebrew로 설치한 Java는 기본 경로에 연결되지 않으므로 직접 찾아서 씀
for jdk in /opt/homebrew/opt/openjdk@21/bin /usr/local/opt/openjdk@21/bin /opt/homebrew/opt/openjdk/bin /usr/local/opt/openjdk/bin; do
    if [ -x "$jdk/java" ]; then export PATH="$jdk:$PATH"; break; fi
done
# macOS의 /usr/bin/java는 Java가 없어도 존재하는 안내용 껍데기 → 실제로 실행되는지 확인
if ! java -version >/dev/null 2>&1; then
    skip "② 보안 규칙 테스트" "Java 없음 → brew install openjdk@21 후 다시 실행"
elif ! command -v npm >/dev/null; then
    skip "② 보안 규칙 테스트" "Node.js 없음 → brew install node"
else
    # firebase 도구가 실제로 설치돼 있는지로 판단 (폴더만 있고 비어 있는 경우도 다시 설치)
    run "② 보안 규칙 테스트" bash -c "cd '$ROOT/Tools/rules-test' && { [ -x node_modules/.bin/firebase ] || npm install --include=dev; } && npm test --silent"
fi

# ③ 자동 감지 회귀 검사
if [ -d "$ROOT/Tools/SwingDownloads" ] && [ -n "$(ls -A "$ROOT/Tools/SwingDownloads" 2>/dev/null)" ]; then
    run "③ 자동 감지 회귀 검사" python3 "$ROOT/Tools/swing_report.py" "$ROOT/Tools/SwingDownloads" --check
else
    skip "③ 자동 감지 회귀 검사" "데이터 없음 (python3 Tools/download_swing_data.py 로 먼저 받기)"
fi

echo; echo "━━━━━━━━ 결과 ━━━━━━━━"
printf '%s\n' "${results[@]}"
for r in "${results[@]}"; do [[ "$r" == ❌* ]] && exit 1; done
exit 0
