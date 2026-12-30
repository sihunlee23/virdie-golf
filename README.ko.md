<p align="right"><a href="README.md"><kbd>🌐 EN</kbd></a></p>

<p align="center">
  <img src="docs/assets/Virdie_logo_on_green.png" alt="Virdie" width="440">
</p>

<p align="center">
  <strong>Apple Watch로 한 타씩 기록하고, iPhone에서 한 라운드를 돌아보세요.</strong>
</p>

<p align="center">
  <samp>iPHONE &nbsp; + &nbsp; APPLE WATCH</samp> &nbsp; · &nbsp; <samp>TESTFLIGHT &nbsp; v1.4 (2)</samp>
</p>

<div align="center">

[주요 기능](#주요-기능) · [실제 앱 화면](#실제-앱-화면) · [기술 구조](#기술-구조) · [VirdieAI](#virdieai)

</div>

> Virdie의 제품 소개와 연구 결과를 공개합니다. 앱 소스 코드, 모델 가중치와 원본 센서 데이터는 비공개입니다.

## 주요 기능

| 기능 | 설명 |
|---|---|
| 스윙 자동 감지 | Apple Watch의 CoreMotion 손목 동작 분석과 걷기 리듬 필터를 이용한 규칙 기반 스윙 감지 및 타수 추가 제안 |
| 스코어 기록 | 홀별 타수·퍼트, GPS 그린 앞·뒤 거리, 충청권 골프장 코스 데이터 |
| 같이 기록하기 | Firestore 공유 게임, 초대 코드 참가, 실시간 동기화 |
| 스코어카드 공유 | 이미지 공유 시트 및 웹 공유 페이지 |
| 통계·위젯 | 라운드 통계, 홈 화면 위젯, Live Activity, App Intents |
| 백업 | SwiftData와 iCloud, 데이터 스키마 버전 관리 및 복구 |

## 실제 앱 화면

TestFlight 배포 앱의 **v1.4 (2) 시뮬레이터 실행 화면**입니다. 골프장·이름·스코어는 샘플 데이터입니다.

**iPhone**

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-home.png" width="240" alt="홈"><br><sub>홈</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-play.png" width="240" alt="라운드 기록"><br><sub>라운드 기록</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-scorecard.png" width="240" alt="스코어카드"><br><sub>스코어카드</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-stats.png" width="240" alt="통계"><br><sub>통계</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-range.png" width="240" alt="연습장 기록"><br><sub>연습장 기록</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-live-activity.png" width="240" alt="잠금 화면 Live Activity"><br><sub>잠금 화면 Live Activity</sub></td>
  </tr>
</table>

**Apple Watch**

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/watch-round.png" width="200" alt="홀별 타수 · 그린까지 거리"><br><sub>홀별 타수 · 그린까지 거리</sub></td>
    <td align="center"><img src="docs/screenshots/watch-swing.png" width="200" alt="스윙 감지 제안"><br><sub>스윙 감지 제안</sub></td>
    <td align="center"><img src="docs/screenshots/watch-range.png" width="200" alt="연습장 모드"><br><sub>연습장 모드</sub></td>
  </tr>
</table>

## 기술 구조

현재 앱의 구성입니다. VirdieAI는 포함되어 있지 않습니다.

```mermaid
flowchart LR
    W["watchOS · CoreMotion<br/>스윙 감지 · 타수 입력"] <-->|WatchConnectivity| P["iOS · SwiftUI<br/>SwiftData · 점수 계산"]
    P --> WG["Widget · Live Activity"]
    P <-->|App Check| F[("Firebase<br/>Firestore · Auth")]
    F --> WEB["웹 공유 페이지<br/>React + Vite"]
    P --> IC[("iCloud 백업")]
```

## VirdieAI

[![VirdieAI — From first tee to final putt](docs/assets/virdieai/round-hero.svg)](docs/VirdieAI.ko.md)

**첫 티샷부터 마지막 퍼트까지, 손목 움직임과 코스 위 위치로 한 라운드를 기록하는 AI**를 연구하고 있습니다.

Motion과 Shot이 스윙 전후의 행동과 타격 후보를 분석하고, Guard가 중복과 재확인이 필요한 동작을 가려냅니다. 현재는 실제 타격과 빈 스윙을 구분하는 기술을 검증하고 있으며, 연구 모델은 아직 앱에 적용되지 않았습니다.

**[작동 원리와 검증 결과, 미래 제품 시안 보기 →](docs/VirdieAI.ko.md)**
