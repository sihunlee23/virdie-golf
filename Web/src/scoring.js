// 점수 계산 (화면과 분리된 순수 함수 → 테스트하기 쉬움)

/** Firestore 문서를 화면에서 쓰기 좋은 형태로 정리. 빠진 값·이상한 값은 안전한 기본값으로
 *  (링크는 누구나 열 수 있으므로, 문서 내용이 깨져 있어도 화면이 멈추지 않게 함) */
export function normalizeShare(raw) {
  const doc = isObject(raw) ? raw : {};
  const pars = (Array.isArray(doc.pars) ? doc.pars : [])
    .slice(0, 36)
    .map((v) => { const n = Number(v); return Number.isInteger(n) && n >= 3 && n <= 6 ? n : 4; });
  const players = (Array.isArray(doc.players) ? doc.players : [])
    .filter(isObject)            // null·숫자·문자열 같은 잘못된 항목은 건너뜀
    .slice(0, 8)
    .map((p, i) => ({
      id: i,
      name: cleanName(p.name, i),
      strokes: pars.map((_, h) => toScore(Array.isArray(p.strokes) ? p.strokes[h] : null)),
      putts: pars.map((_, h) => toScore(Array.isArray(p.putts) ? p.putts[h] : null, true)),
    }));
  const updated = doc.updatedAt?.toDate?.();
  return {
    courseName: typeof doc.courseName === 'string' && doc.courseName.trim() ? doc.courseName.slice(0, 60) : '골프장',
    playedAt: typeof doc.playedAt === 'string' ? doc.playedAt.slice(0, 20) : '',
    status: doc.status === 'final' ? 'final' : 'live',
    updatedAt: updated instanceof Date && !Number.isNaN(updated.getTime()) ? updated : null,
    pars,
    players,
  };
}

function isObject(v) {
  return v !== null && typeof v === 'object' && !Array.isArray(v);
}

function cleanName(v, i) {
  const name = typeof v === 'string' ? v.trim().slice(0, 30) : '';
  return name || `플레이어 ${i + 1}`;
}

// 0·빈칸·잘못된 값은 "아직 안 친 홀"(null). 퍼트는 0도 올바른 값 (칩인)
function toScore(v, allowZero = false) {
  if (v == null || v === '') return null;
  const n = Number(v);
  if (!Number.isInteger(n) || n > 20) return null;
  if (n > 0 || (allowZero && n === 0)) return n;
  return null;
}

/** 플레이어 한 명의 요약: 친 홀 수, 총 타수, 파 대비, 퍼트 */
export function summarize(player, pars) {
  let thru = 0, total = 0, parPlayed = 0, putts = 0;
  player.strokes.forEach((s, h) => {
    if (s == null) return;
    thru += 1;
    total += s;
    parPlayed += pars[h];
    putts += player.putts[h] ?? 0;
  });
  return { thru, total, toPar: total - parPlayed, putts };
}

/** 순위: 파 대비 낮은 순 → 같으면 많이 친 사람 먼저. 동점은 같은 순위(T) */
export function rankPlayers(players, pars) {
  const rows = players
    .map((p) => ({ ...p, ...summarize(p, pars) }))
    .sort((a, b) => (a.thru === 0) - (b.thru === 0) || a.toPar - b.toPar || b.thru - a.thru);

  rows.forEach((row, i) => {
    const prev = rows[i - 1];
    const tied = prev && prev.toPar === row.toPar && prev.thru > 0 && row.thru > 0;
    row.rank = tied ? prev.rank : i + 1;
  });
  rows.forEach((row) => {
    row.tied = rows.filter((r) => r.rank === row.rank && r.thru > 0).length > 1;
  });
  return rows;
}

/** 파 대비 표시: 0 → E, 3 → +3, -1 → -1 */
export function formatToPar(n) {
  if (n === 0) return 'E';
  return n > 0 ? `+${n}` : `${n}`;
}

/** 홀 점수 종류 (스코어카드 동그라미·네모 표시용) */
export function scoreKind(strokes, par) {
  if (strokes == null) return 'none';
  const d = strokes - par;
  if (strokes === 1) return 'ace';
  if (d <= -2) return 'eagle';
  if (d === -1) return 'birdie';
  if (d === 0) return 'par';
  if (d === 1) return 'bogey';
  return 'double';
}

export const sum = (arr) => arr.reduce((a, b) => a + (b ?? 0), 0);
