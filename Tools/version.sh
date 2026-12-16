#!/usr/bin/env bash
# Virdie 공통 버전 도구 (iOS + Android)
#
# 버전이 적힌 곳 (이 스크립트가 모두 같은 값으로 맞춤):
#   iOS     Virdie.xcodeproj/project.xcproj  — 3개 타깃의 MARKETING_VERSION / CURRENT_PROJECT_VERSION
#   Android Android/app/build.gradle.kts, Android/wear/build.gradle.kts — versionName / versionCode
#           (Android/ 폴더가 없는 브랜치에서는 iOS 만 봄)
#
# 사용법:
#   Tools/version.sh show            현재 버전 출력  예) 1.2 (1)
#   Tools/version.sh check           모든 곳이 같은 버전인지 검사 (다르면 실패)
#   Tools/version.sh tag             이 버전의 Git 태그 이름 출력  예) v1.2-b1
#   Tools/version.sh set 1.3 [빌드]  모든 곳을 지정한 버전으로 (빌드 생략 시 그대로)
#   Tools/version.sh bump build      빌드 번호 +1        1.2 (1) → 1.2 (2)
#   Tools/version.sh bump patch      1.2 → 1.2.1, 빌드 +1
#   Tools/version.sh bump minor      1.2 → 1.3,   빌드 +1
#   Tools/version.sh bump major      1.2 → 2.0,   빌드 +1
#
# 빌드 번호는 App Store / Play 모두 올라가기만 해야 하므로 버전을 올릴 때도 초기화하지 않음.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS="$ROOT/Virdie.xcodeproj/project.xcproj"
ANDROID_FILES=()
for m in app wear; do
  f="$ROOT/Android/$m/build.gradle.kts"
  [[ -f "$f" ]] && ANDROID_FILES+=("$f")
done

die() { echo "오류: $*" >&2; exit 1; }
[[ -f "$IOS" ]] || die "$IOS 없음"

ios_values() { # $1 = MARKETING_VERSION | CURRENT_PROJECT_VERSION
  grep -oE "\"$1\": \"[^\"]*\"" "$IOS" | sed -E 's/.*: "([^"]*)"/\1/'
}
android_values() { # $1 = versionName | versionCode
  local f
  for f in "${ANDROID_FILES[@]+"${ANDROID_FILES[@]}"}"; do
    grep -E "^[[:space:]]*$1[[:space:]]*=" "$f" | sed -E 's/.*=[[:space:]]*"?([^"]*)"?[[:space:]]*$/\1/'
  done
}

current_version() { ios_values MARKETING_VERSION | head -1; }
current_build()   { ios_values CURRENT_PROJECT_VERSION | head -1; }

cmd_check() {
  local v b ok=1 x
  v="$(current_version)"; b="$(current_build)"
  [[ -n "$v" && -n "$b" ]] || die "iOS 버전 값을 찾지 못함"
  [[ "$v" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "✗ 버전 형식이 X.Y 또는 X.Y.Z 가 아님: $v"; ok=0; }
  [[ "$b" =~ ^[0-9]+$ ]] || { echo "✗ 빌드 번호가 정수가 아님: $b"; ok=0; }
  while read -r x; do [[ "$x" == "$v" ]] || { echo "✗ iOS MARKETING_VERSION 불일치: $x (기준 $v)"; ok=0; }; done < <(ios_values MARKETING_VERSION)
  while read -r x; do [[ "$x" == "$b" ]] || { echo "✗ iOS CURRENT_PROJECT_VERSION 불일치: $x (기준 $b)"; ok=0; }; done < <(ios_values CURRENT_PROJECT_VERSION)
  if ((${#ANDROID_FILES[@]})); then
    while read -r x; do [[ "$x" == "$v" ]] || { echo "✗ Android versionName 불일치: $x (기준 $v)"; ok=0; }; done < <(android_values versionName)
    while read -r x; do [[ "$x" == "$b" ]] || { echo "✗ Android versionCode 불일치: $x (기준 $b)"; ok=0; }; done < <(android_values versionCode)
  fi
  local where="iOS $(ios_values MARKETING_VERSION | wc -l | tr -d ' ')개 타깃"
  ((${#ANDROID_FILES[@]})) && where+=", Android ${#ANDROID_FILES[@]}개 모듈"
  if ((ok)); then echo "✓ $v ($b) — $where 모두 같음"; else exit 1; fi
}

cmd_set() {
  local v="$1" b="${2:-$(current_build)}" f
  [[ "$v" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || die "버전은 X.Y 또는 X.Y.Z: $v"
  [[ "$b" =~ ^[0-9]+$ ]] || die "빌드 번호는 정수: $b"
  V="$v" B="$b" perl -pi -e '
    s/("MARKETING_VERSION": ")[^"]*"/$1$ENV{V}"/;
    s/("CURRENT_PROJECT_VERSION": ")[^"]*"/$1$ENV{B}"/;' "$IOS"
  for f in "${ANDROID_FILES[@]+"${ANDROID_FILES[@]}"}"; do
    V="$v" B="$b" perl -pi -e '
      s/^(\s*versionName\s*=\s*)"[^"]*"/$1"$ENV{V}"/;
      s/^(\s*versionCode\s*=\s*)\d+/$1$ENV{B}/;' "$f"
  done
  cmd_check
}

cmd_bump() {
  local v b major minor patch
  v="$(current_version)"; b="$(current_build)"
  IFS=. read -r major minor patch <<<"$v"; patch="${patch:-}"
  case "${1:-}" in
    build) ;;
    patch) v="$major.$minor.$(( ${patch:-0} + 1 ))" ;;
    minor) v="$major.$((minor + 1))" ;;
    major) v="$((major + 1)).0" ;;
    *) die "bump 종류: build | patch | minor | major" ;;
  esac
  cmd_set "$v" "$((b + 1))"
}

case "${1:-show}" in
  show)  echo "$(current_version) ($(current_build))" ;;
  check) cmd_check ;;
  tag)   echo "v$(current_version)-b$(current_build)" ;;
  set)   [[ $# -ge 2 ]] || die "사용법: set 1.3 [빌드]"; cmd_set "$2" "${3:-}" ;;
  bump)  cmd_bump "${2:-}" ;;
  *)     sed -n '2,20p' "$0"; exit 1 ;;
esac
