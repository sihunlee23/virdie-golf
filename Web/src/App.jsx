// 화면 전체 구성
//   ?s=<공유ID>  → Firestore에서 실시간으로 불러오기
//   ?demo        → 가상 데이터로 보기 (Firebase 없이 동작)
//   둘 다 없음   → 안내 화면
import { useShare } from './useShare.js';
import { demoShare } from './demoData.js';
import Header from './components/Header.jsx';
import Leaderboard from './components/Leaderboard.jsx';
import ScoreTable from './components/ScoreTable.jsx';
import Message from './components/Message.jsx';

const params = new URLSearchParams(window.location.search);
const shareId = params.get('s');
const isDemo = params.has('demo');

export default function App() {
  // 훅은 조건문 밖에서 항상 같은 순서로 호출해야 합니다 (React 규칙)
  const remote = useShare(isDemo ? null : shareId);
  const round = isDemo ? demoShare : remote.data;

  return (
    <div className="page">
      {round ? (
        <>
          <Header round={round} isDemo={isDemo} />
          <Leaderboard round={round} />
          <ScoreTable round={round} />
        </>
      ) : (
        <>
          <Header />
          <StatusMessage state={remote} hasId={Boolean(shareId)} />
        </>
      )}
      <footer className="footer">Virdie · Virtual Caddie 로 기록한 스코어입니다</footer>
    </div>
  );
}

function StatusMessage({ state, hasId }) {
  if (!hasId) {
    return (
      <Message title="공유 링크로 열어 주세요">
        Virdie 앱에서 라운드를 공유하면 받은 링크로 스코어카드를 볼 수 있어요.
        <a className="button" href="?demo">데모 스코어카드 보기</a>
      </Message>
    );
  }
  if (state.status === 'loading') return <Message title="불러오는 중…" loading />;
  if (state.status === 'notFound')
    return <Message title="스코어카드를 찾을 수 없어요">링크가 잘못됐거나 공유가 해제됐을 수 있어요.</Message>;
  return <Message title="문제가 생겼어요">{state.message}</Message>;
}
