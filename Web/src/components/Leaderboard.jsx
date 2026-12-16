// 순위표: 파 대비 점수 순
import { formatToPar, rankPlayers } from '../scoring.js';

export default function Leaderboard({ round }) {
  const rows = rankPlayers(round.players, round.pars);

  return (
    <section className="card">
      <h2>순위</h2>
      <ol className="leaderboard">
        {rows.map((row) => (
          <li key={row.id} className={row.rank === 1 && row.thru > 0 ? 'leader' : ''}>
            <span className="rank">{row.thru === 0 ? '-' : `${row.tied ? 'T' : ''}${row.rank}`}</span>
            <span className="name">{row.name}</span>
            <span className="thru">{row.thru === 18 || row.thru === round.pars.length ? '완료' : `${row.thru}홀`}</span>
            <span className={`topar ${row.toPar < 0 ? 'under' : row.toPar > 0 ? 'over' : ''}`}>
              {row.thru === 0 ? '-' : formatToPar(row.toPar)}
            </span>
            <span className="total">{row.thru === 0 ? '' : `${row.total}타`}</span>
          </li>
        ))}
      </ol>
    </section>
  );
}
