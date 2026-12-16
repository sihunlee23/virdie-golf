// 화면을 그리다 예상 못 한 오류가 나도 흰 화면 대신 안내를 보여 줌
// (React는 오류 경계를 클래스 컴포넌트로만 만들 수 있음)
import { Component } from 'react';
import Message from './components/Message.jsx';

export default class ErrorBoundary extends Component {
  state = { failed: false };

  static getDerivedStateFromError() {
    return { failed: true };
  }

  componentDidCatch(error) {
    console.error('[Virdie] 화면 오류', error);
  }

  render() {
    if (this.state.failed) {
      return (
        <div className="page">
          <Message title="스코어카드를 표시하지 못했어요">
            공유된 기록 형식에 문제가 있어요. 링크를 보낸 분께 다시 공유해 달라고 해 주세요.
          </Message>
        </div>
      );
    }
    return this.props.children;
  }
}
