# Virdie 개발 도구 (Tools/)

앱에는 들어가지 않는 개발자용 도구예요.

| 파일 | 하는 일 |
|---|---|
| `download_swing_data.py` | 사용자들이 동의 후 보낸 스윙 데이터를 Firebase에서 받아 `SwingDownloads/`에 원래 파일로 복원 |
| `swing_report.py` | 자동 감지 정확도 분석 + 감지 기준 회귀 검사 |
| `course_check.csv` | 골프장 정보 확인표 (실제 스코어카드와 비교해 O/X 기록) |
| `version.sh` | **iOS·Android 공통 버전** 보기·검사·올리기 (아래 "버전 관리") |
| `run_checks.sh` | **자동 검사 한 번에 실행** (핵심 로직 · 보안 규칙 · 자동 감지) |
| `rules-test/` | Firestore 보안 규칙 자동 테스트 41가지 (Firebase 에뮬레이터) |
| `../VirdieTests/` | 핵심 로직 자동 테스트 (점수·핸디캡·통계·타수 입력·같이 기록 잠금·동기화) |

## 자동 검사 (코드를 고친 뒤, TestFlight에 올리기 전에)

```bash
./Tools/run_checks.sh
```

| 검사 | 내용 | 처음 한 번 필요한 것 |
|---|---|---|
| ① 핵심 로직 | 점수 계산, 핸디캡, 통계, 타수·퍼트·벌타 입력, 같이 기록 잠금, 아이폰↔워치 병합 (테스트 27개) | Xcode (이미 있음) |
| ② 보안 규칙 | 남의 게임 읽기·끼어들기·타수 조작·업로드 남용이 막히는지 (87가지) | `brew install openjdk@21 node` |
| ③ 자동 감지 | 맞았던 스윙·퍼트를 지금 규칙도 잡는지 | `pip3 install numpy` + 스윙 데이터 |

- 하나라도 ❌면 마지막 줄에 표시되고 종료 코드 1로 끝나요.
- 앱 프로젝트(Virdie.xcodeproj)는 건드리지 않아요. ①은 앱의 실제 코드 파일(`Virdie/Shared`)을 그대로 가져와 따로 검사해요.
- ①만 돌리기: `cd VirdieTests && swift test` (또는 Xcode에서 `VirdieTests/Package.swift`를 열고 ⌘U)
- ②만 돌리기: `cd Tools/rules-test && npm install && npm test` — 실제 Firebase가 아닌 Mac 안의 가짜 서버에서 돌아가요.
- GitHub 에 올리면(main push·PR) `.github/workflows/checks.yml` 이 ①②와 웹 빌드를 자동으로 돌려요 (③은 스윙 데이터가 필요해서 제외, 비밀값 사용 안 함).

## 버전 관리 (iOS · Android 공통)

버전은 iOS 3개 타깃(`project.xcproj`)과 Android 앱·워치(`Android/*/build.gradle.kts`)에 같은 값으로 들어가요. 손으로 고치지 말고 스크립트로 한꺼번에 바꿔요.

```bash
Tools/version.sh show          # 1.2 (1)
Tools/version.sh check         # 모든 곳이 같은지
Tools/version.sh bump build    # 1.2 (1) → 1.2 (2)   TestFlight·Play 에 다시 올릴 때
Tools/version.sh bump minor    # 1.2 → 1.3 (빌드도 +1, 빌드 번호는 줄이지 않음)
Tools/version.sh set 1.3 5     # 직접 지정
```

GitHub 에서는 `.github/workflows/version.yml` 이 자동으로:

- **모든 푸시·PR**: 버전이 한 곳이라도 다르면 실패로 표시
- **main 푸시 + 새 버전**: 태그 `v1.2-b1` 과 GitHub 릴리스(지난 버전 이후 커밋 목록)를 만듦
- **main 푸시 + 같은 버전**: 릴리스 페이지의 초안 "다음 버전 (미배포)" 에 쌓인 커밋 목록을 갱신
- **Actions 탭 → Version → Run workflow**: 고른 만큼 버전을 올린 PR 을 만듦 (직접 눌렀을 때만 버전 값이 바뀜)

## 처음 한 번

```bash
pip3 install numpy firebase-admin
```

Firebase 콘솔 → 프로젝트 설정 → 서비스 계정 → "새 비공개 키 생성" → 받은 파일을 `Tools/serviceAccount.json`으로 저장.
(이 파일과 `SwingDownloads/`는 Git에 올라가지 않게 막혀 있어요.)

## 평소 흐름

```bash
cd Tools
python3 download_swing_data.py      # 새로 올라온 데이터 받기
python3 swing_report.py             # 정확도 보기
python3 swing_report.py --csv report.csv   # 감지 하나하나를 엑셀로
```

테스터가 zip으로 보내 준 데이터도 그대로 넣을 수 있어요: `python3 swing_report.py ~/Downloads/*.zip`

## 결과 읽는 법

| 항목 | 뜻 | 좋은 방향 |
|---|---|---|
| 제안 정확도 | "+1?"을 띄웠을 때 맞은 비율 (수락 또는 제안 중 직접 + / 여기에 '아니요'까지 더한 수) | 높을수록 |
| 제안을 그냥 둔 경우 | 8초 동안 아무것도 안 누름 — 맞았는지 알 수 없음 | 적을수록 판단이 정확 |
| 감지율 | 직접 누른 + 근처(앞 10초~뒤 40초)에 감지가 있었던 비율 | 높을수록 |
| 감지됐지만 안 띄움 | 이미 + 를 누름(covered), 그린 근처(green) 등 — 정상 동작 | – |
| 리플레이: 맞았던 감지 유지 | 수락·직접 + 였던 감지를 지금 규칙도 잡는지 | 90% 이상 |
| 리플레이: 틀렸던 감지 남음 | '아니요'였던 감지를 지금 규칙이 아직 잡는지 | 낮을수록 |

## 감지 기준을 바꿀 때 (회귀 검사)

1. `swing_report.py --rot 11` 처럼 바꿀 값을 넣어 미리 결과를 봐요.
2. 괜찮으면 워치 코드(`MotionRecorder.swift`)와 `swing_report.py` 안의 감지기 두 곳을 똑같이 고쳐요.
3. `python3 swing_report.py --check` → ✅ 통과면 배포. ❌면 종료 코드 1 (자동화에 쓸 수 있어요).

데이터가 쌓일수록 검사가 믿을 만해져요. 특히 '아니요'를 누른 기록이 있어야 오탐을 잴 수 있으니,
테스터에게 "틀린 제안엔 꼭 '아니요'를 눌러 달라"고 부탁해 주세요.
