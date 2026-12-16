// 홀별 스코어카드: 전반 / 후반 탭
import { useState } from 'react';
import { scoreKind, sum } from '../scoring.js';

export default function ScoreTable({ round }) {
  const { pars, players } = round;
  const halves = pars.length > 9
    ? [{ label: '전반', start: 0, end: 9 }, { label: '후반', start: 9, end: pars.length }]
    : [{ label: '전체', start: 0, end: pars.length }];

  // 선택한 탭 기억하기 — useState로 화면 상태를 관리하는 가장 기본적인 예
  const [tab, setTab] = useState(0);
  const [showPutts, setShowPutts] = useState(false);
  const { start, end } = halves[tab];
  const holes = pars.slice(start, end).map((par, i) => ({ number: start + i + 1, par, index: start + i }));

  return (
    <section className="card">
      <div className="card-head">
        <h2>스코어카드</h2>
        <div className="tabs" role="tablist">
          {halves.map((h, i) => (
            <button key={h.label} role="tab" aria-selected={tab === i} className={tab === i ? 'on' : ''} onClick={() => setTab(i)}>
              {h.label}
            </button>
          ))}
        </div>
      </div>

      <div className="table-wrap">
        <table className="scores">
          <thead>
            <tr>
              <th className="sticky">홀</th>
              {holes.map((h) => <th key={h.number}>{h.number}</th>)}
              <th className="sum">계</th>
            </tr>
            <tr className="par-row">
              <th className="sticky">파</th>
              {holes.map((h) => <td key={h.number}>{h.par}</td>)}
              <td className="sum">{sum(holes.map((h) => h.par))}</td>
            </tr>
          </thead>
          <tbody>
            {players.map((p) => {
              const values = holes.map((h) => (showPutts ? p.putts[h.index] : p.strokes[h.index]));
              const played = values.filter((v) => v != null);
              return (
                <tr key={p.id}>
                  <th className="sticky name-cell">{p.name}</th>
                  {holes.map((h, i) => (
                    <td key={h.number}>
                      {showPutts ? (
                        values[i] ?? '·'
                      ) : (
                        <span className={`mark ${scoreKind(values[i], h.par)}`}>{values[i] ?? '·'}</span>
                      )}
                    </td>
                  ))}
                  <td className="sum">{played.length ? sum(played) : ''}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>

      <div className="table-foot">
        <label className="toggle">
          <input type="checkbox" checked={showPutts} onChange={(e) => setShowPutts(e.target.checked)} />
          퍼트 수로 보기
        </label>
        {!showPutts && (
          <div className="legend">
            <span><i className="mark birdie">3</i>버디</span>
            <span><i className="mark eagle">2</i>이글</span>
            <span><i className="mark bogey">5</i>보기</span>
            <span><i className="mark double">6</i>더블+</span>
          </div>
        )}
      </div>
    </section>
  );
}
