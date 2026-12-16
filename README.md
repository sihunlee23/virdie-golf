<div align="center">

# ⛳ Virdie

**아이폰 · 애플워치 골프 스코어 기록 앱**

![Swift](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white) ![SwiftUI](https://img.shields.io/badge/SwiftUI-iOS_·_watchOS-0D96F6?logo=apple&logoColor=white) ![Firebase](https://img.shields.io/badge/Firebase-Firestore-FFCA28?logo=firebase&logoColor=white) ![React](https://img.shields.io/badge/React-Vite-61DAFB?logo=react&logoColor=white) ![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-CI-2088FF?logo=githubactions&logoColor=white)

*1인 개발 개인 프로젝트 · TestFlight 배포*

</div>

---

## ✨ 주요 기능

| | 기능 | 설명 |
|---|---|---|
| ⌚ | **스윙 자동 감지** | 워치 CoreMotion 손목 동작 분석, 걷기 리듬 필터로 오탐 제거 |
| 📝 | **스코어 기록** | 홀별 타수 · 퍼팅, GPS 앞 · 뒤 그린 거리, 충청권 골프장 코스 데이터 |
| 👥 | **같이 기록하기** | Firestore 공유 게임, 초대 코드 참가, 실시간 동기화 |
| 🖼 | **스코어카드 공유** | 이미지 공유 시트 + 웹 공유 페이지(`Web/`) |
| 📊 | **통계 · 위젯** | 라운드 통계, 홈 화면 위젯, Live Activity, App Intents |
| ☁️ | **백업** | SwiftData + iCloud, 데이터 스키마 버전 관리와 복구 |

## 🏗 구조

```mermaid
flowchart LR
    W["⌚ watchOS 앱<br/>스윙 감지 · 타수 입력"] <-->|WatchConnectivity| P["📱 iOS 앱<br/>SwiftUI · SwiftData"]
    P --> WG["위젯 · Live Activity"]
    P <-->|App Check| F[("Firebase<br/>Firestore · Auth")]
    F --> WEB["🌐 웹 공유 페이지<br/>React + Vite"]
    P --> IC[("iCloud 백업")]
```

```
Virdie/                 iOS 앱 (Shared: 모델 · 점수 계산 · 동기화 / iOS: 화면)
VirdieWatch Watch App/  watchOS 앱 (MotionRecorder: 스윙 감지)
VirdieWidget/           위젯 · Live Activity
VirdieTests/            핵심 로직 단위 테스트 (Swift Package)
Web/                    스코어카드 웹 공유 페이지
Tools/                  보안 규칙 테스트 · 스윙 정확도 분석 · 코스 데이터 대조표
```

## 🔐 보안 · 품질

- **Firestore 보안 규칙** + 에뮬레이터 기반 규칙 테스트 **41개** (`Tools/rules-test`)
- **App Check** (App Attest / reCAPTCHA Enterprise)로 정상 앱만 접근
- 핵심 로직 단위 테스트 **27개**, GitHub Actions 자동 검사 · 버전 태깅
- 개인정보 매니페스트(`PrivacyInfo.xcprivacy`), 스윙 데이터 전송은 **동의 기반 · 좌표 제거**
- 스윙 감지 정확도 회귀 검사 도구 (`Tools/swing_report.py`)

## ▶️ 실행 방법

1. Firebase 콘솔에서 iOS 앱을 등록하고 받은 `GoogleService-Info.plist`를 `Virdie/`에 넣습니다.
   형식은 `Virdie/GoogleService-Info.example.plist` 참고 (이 파일은 git에 올라가지 않습니다).
2. Xcode에서 `Virdie.xcodeproj`를 열고 Signing의 Team을 본인 계정으로 지정한 뒤 실행합니다.
3. 전체 검사: `Tools/run_checks.sh`

> 🔒 공개용 사본입니다. API 키, 개발자 팀 ID, 연락처는 지우거나 예시 값으로 바꿨습니다.
