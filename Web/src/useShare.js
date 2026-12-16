// 공유 문서 하나를 실시간으로 구독하는 커스텀 훅
//
// 사용: const state = useShare(shareId)
//   state.status: 'idle' | 'loading' | 'ready' | 'notFound' | 'error'
//   state.data:   정리된 라운드 데이터 (ready일 때)
//
// onSnapshot을 쓰기 때문에 앱에서 타수를 올리면 새로고침 없이 화면이 바뀝니다.
import { useEffect, useState } from 'react';
import { doc, onSnapshot } from 'firebase/firestore';
import { db } from './firebase.js';
import { normalizeShare } from './scoring.js';

export function useShare(shareId) {
  const [state, setState] = useState({ status: shareId ? 'loading' : 'idle' });

  useEffect(() => {
    if (!shareId) return;
    if (!db) {
      setState({ status: 'error', message: 'Firebase 설정이 없습니다. .env.local 파일을 확인해 주세요.' });
      return;
    }

    setState({ status: 'loading' });
    const unsubscribe = onSnapshot(
      doc(db, 'shares', shareId),
      (snap) => {
        if (!snap.exists()) setState({ status: 'notFound' });
        else setState({ status: 'ready', data: normalizeShare(snap.data()) });
      },
      (err) => {
        const message =
          err.code === 'permission-denied'
            ? '이 스코어카드를 볼 수 있는 권한이 없습니다.'
            : '스코어카드를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.';
        setState({ status: 'error', message });
      },
    );

    // 컴포넌트가 사라지거나 shareId가 바뀌면 구독 해제 (메모리·요금 절약)
    return unsubscribe;
  }, [shareId]);

  return state;
}
