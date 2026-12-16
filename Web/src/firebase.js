// Firebase 연결
// .env.local 에 값이 있으면 실제 Firestore에 연결하고, 없으면 db = null (데모 모드만 동작)
// 웹 페이지는 로그인하지 않고 shares/{id} 문서 하나만 읽습니다. (firestore.rules 참고)
//
// App Check (reCAPTCHA Enterprise)
//   Firestore에 App Check "적용(Enforce)"을 켜면, App Check 토큰이 없는 요청은 모두 거절됩니다.
//   VITE_RECAPTCHA_ENTERPRISE_SITE_KEY 가 있으면 이 페이지도 토큰을 붙여서 요청합니다.
//   - 개발 중(npm run dev)에는 디버그 토큰을 씀 → 브라우저 콘솔에 찍힌 토큰을
//     Firebase 콘솔 → App Check → 앱(웹) → 디버그 토큰 관리 에 등록
import { initializeApp } from 'firebase/app';
import { initializeAppCheck, ReCaptchaEnterpriseProvider } from 'firebase/app-check';
import { getFirestore } from 'firebase/firestore';

const config = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN,
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID,
  appId: import.meta.env.VITE_FIREBASE_APP_ID,
};
const recaptchaSiteKey = import.meta.env.VITE_RECAPTCHA_ENTERPRISE_SITE_KEY;

function connect() {
  if (!config.projectId) return null;
  const app = initializeApp(config);

  if (recaptchaSiteKey) {
    // 디버그 토큰은 개발 서버에서만 (배포한 페이지에서는 절대 켜지지 않음)
    if (import.meta.env.DEV) self.FIREBASE_APPCHECK_DEBUG_TOKEN = true;
    initializeAppCheck(app, {
      provider: new ReCaptchaEnterpriseProvider(recaptchaSiteKey),
      isTokenAutoRefreshEnabled: true,
    });
  } else {
    console.warn('[App Check] VITE_RECAPTCHA_ENTERPRISE_SITE_KEY 가 없어 꺼져 있어요. Firestore에 App Check 적용을 켜면 이 페이지는 읽기가 거절됩니다.');
  }
  return getFirestore(app);
}

export const db = connect();
