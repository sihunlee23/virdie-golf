// 로고 + 골프장 이름 + 진행 상태
export default function Header({ round, isDemo }) {
  return (
    <header className="header">
      <picture>
        <source srcSet="./logo-dark.svg" media="(prefers-color-scheme: dark)" />
        <img className="logo" src="./logo-light.svg" alt="Virdie" />
      </picture>

      {round && (
        <div className="round-info">
          <h1>{round.courseName}</h1>
          <div className="meta">
            {round.playedAt && <span>{round.playedAt}</span>}
            <StatusBadge round={round} />
            {isDemo && <span className="badge demo">데모</span>}
          </div>
        </div>
      )}
    </header>
  );
}

function StatusBadge({ round }) {
  if (round.status === 'final') return <span className="badge final">최종</span>;

  const holesPlayed = Math.max(0, ...round.players.map((p) => p.strokes.filter((s) => s != null).length));
  return (
    <span className="badge live">
      <span className="dot" aria-hidden />
      진행 중 · {holesPlayed}홀
    </span>
  );
}
