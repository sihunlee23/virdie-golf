# Virdie 스코어카드 공유 페이지 (React)

라운드를 공유하면 받은 사람이 **앱 설치 없이 브라우저로** 순위표와 홀별 스코어카드를 보는 페이지입니다.
진행 중인 라운드는 새로고침 없이 실시간으로 바뀝니다.

- 기술: React 19, Vite, Firebase Firestore (읽기 전용)
- 주소 형식: `https://<배포 주소>/?s=<공유 ID>` · 데모: `?demo`

## 1. 데모로 바로 실행하기 (Firebase 없이)

```bash
cd Web
npm install          # 처음 한 번
npm run dev
```

브라우저에서 **http://localhost:5173/?demo** 를 엽니다. 코드를 저장하면 화면이 바로 바뀝니다(Hot Reload).
아이폰으로 보려면 `npm run dev -- --host` 후 터미널에 나온 `Network:` 주소를 같은 와이파이의 아이폰 사파리에서 엽니다.

## 2. 폴더 구성과 React 공부 포인트

| 파일 | 하는 일 | 여기서 배우는 React 개념 |
|---|---|---|
| `src/main.jsx` | 앱 시작점 | `createRoot`, `StrictMode` |
| `src/App.jsx` | 주소(`?s=`, `?demo`)에 따라 화면 고르기 | 컴포넌트 조합, **조건부 렌더링**, props 전달 |
| `src/components/Header.jsx` | 로고, 골프장, 진행 상태 | **props**, 작은 컴포넌트 나누기 |
| `src/components/Leaderboard.jsx` | 순위표 | **리스트 렌더링과 `key`** |
| `src/components/ScoreTable.jsx` | 전반/후반 탭, 퍼트 보기 | **`useState`** (화면 상태), 이벤트 처리 |
| `src/useShare.js` | Firestore 실시간 구독 | **`useEffect`와 정리 함수**, **커스텀 훅** |
| `src/scoring.js` | 순위, 파 대비, 버디/보기 판정 | 화면과 계산 분리 (순수 함수) |
| `src/firebase.js` | Firebase 연결 | 환경 변수(`import.meta.env`) |
| `src/demoData.js` | 데모용 가상 라운드 | |

연습 과제로 해 볼 만한 것:
1. 순위표에서 이름을 누르면 그 사람의 홀별 기록만 펼쳐 보이기 (`useState`)
2. 스코어카드 아래에 버디·파·보기 개수 통계 카드 추가 (`scoring.js`에 함수 추가 → 새 컴포넌트)
3. 라운드가 `final`이면 1등에게 🏆 표시

## 3. 실제 데이터 연결하기

### ① Firebase 웹 앱 등록
Firebase 콘솔 → 프로젝트 설정 → **내 앱 → 웹(</>) 앱 추가** → 나오는 `firebaseConfig` 값을
`.env.example`을 복사한 `.env.local`에 넣습니다. (`.env.local`은 git에 올라가지 않습니다.)

### ② 보안 규칙 테스트 후 게시
`Virdie/Firebase/firestore.rules`에 `shares` 규칙을 추가했습니다. 게시 전에 Mac에서 테스트하세요.

```bash
cd Tools/rules-test && npm test     # 저장소 최상위 폴더에서 실행 (기존 41개 + 공유 22개)
```

모두 통과하면 규칙 파일 내용을 Firebase 콘솔 **Firestore → 규칙**에 붙여 넣고 게시합니다.

### ③ App Check (reCAPTCHA Enterprise)
Firestore에 App Check **적용(Enforce)** 이 켜져 있으면 App Check 토큰 없는 읽기는 거절됩니다.
`src/firebase.js`는 이미 준비돼 있어서, 사이트 키만 넣으면 됩니다.

1. Firebase 콘솔 → **App Check → 앱** → 웹 앱 → **reCAPTCHA Enterprise** 로 등록 (사이트 키를 만들 때 배포 도메인과 `localhost` 추가)
2. 받은 사이트 키를 `.env.local`의 `VITE_RECAPTCHA_ENTERPRISE_SITE_KEY` 에 넣기
3. `npm run dev` 실행 → 브라우저 콘솔에 찍힌 **디버그 토큰**을 App Check → 디버그 토큰 관리에 등록 (개발 서버에서만 쓰임)

### ④ 앱에서 공유 링크 만들기 (구현됨: `Virdie/iOS/WebShare.swift`)
스코어카드 공유 화면의 **"공유 링크 만들기"** 를 누르면 앱이 두 문서를 한 번에(batch) 만듭니다.
타수가 바뀔 때마다 공개 문서를 덮어쓰고, **"공유 끊기"** 를 누르면 두 문서를 함께 지웁니다.

```
shares/{자동 ID}          ← 공개 (로그인 없이 문서 하나만 읽기)
  courseName: "골프장 이름"            (60자 이하)
  playedAt:   "2026-12-11"
  pars:       [4, 4, 3, ...]            (1~36홀)
  players:    [{ name, strokes: [4, 5, 0, ...], putts: [2, 2, 0, ...] }]   (최대 8명, 이름 30자)
  status:     "live" | "final"
  updatedAt:  serverTimestamp

shareOwners/{같은 ID}     ← 비공개 (만든 사람만 읽기·삭제)
  ownerUID, createdAt
```

만든 사람 uid는 공개 문서에 넣지 않습니다. Firestore는 문서를 통째로 보내므로, 공개 문서에 있으면 화면에 안 보여도 전달되기 때문입니다.
앱의 `AppLinks.shareWeb`(Theme.swift)에 배포 주소를 넣어야 앱에 공유 버튼이 나타납니다.

공유 링크: `https://<배포 주소>/?s=<자동 ID>`

## 4. 배포 (GitHub Pages 예시)

```bash
npm run build        # dist/ 폴더 생성
```

`dist/` 안의 파일을 공개 저장소(예: `virdie-share`)에 올리고 Settings → Pages를 켜면 됩니다.
`vite.config.js`의 `base: './'` 덕분에 하위 주소에서도 동작합니다. Firebase Hosting을 써도 됩니다.

## 5. 개인정보·보안 메모

- 공유 문서에는 **이름·타수·퍼트만** 넣고, uid 목록이나 초대코드는 넣지 않습니다.
- 링크를 아는 사람은 누구나 볼 수 있습니다. 공유를 끝내려면 앱에서 문서를 지우면 됩니다(만든 사람만 가능).
- 목록 조회는 막혀 있어서 다른 사람의 공유를 찾아볼 수 없고, 검색 엔진에도 노출하지 않습니다(`noindex`).
- 규칙은 플레이어 이름 길이까지는 검사하지 않습니다. 앱에서 30자로 자르고 올려 주세요.
