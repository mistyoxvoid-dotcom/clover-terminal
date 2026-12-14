/* MODIFIED by Clover Terminal: new file; journal analytics over the trades already loaded, no new network calls. */
/**
 * Journal analytics (feature 9): grouping closed trades by hour of day,
 * day of week and symbol, best/worst day, and the drawdown under the
 * equity curve. Pure over the trades the journal already holds, so the
 * view needs no new network call; every number is `pnl()` in money.
 */
import { dailyPnl, equityCurve, groupBy, isClosed, pnl, when, type Trade, type Group } from './model';
import { symbolOf } from '../lib/markets';

export interface Bucket {
  key: string;
  trades: number;
  wins: number;
  winRate: number;
  pnl: number;
}

function bucketize(trades: readonly Trade[], key: (t: Trade) => string): Bucket[] {
  const out = new Map<string, Bucket>();
  for (const t of trades.filter(isClosed)) {
    const k = key(t);
    const b = out.get(k) ?? { key: k, trades: 0, wins: 0, winRate: 0, pnl: 0 };
    b.trades++;
    const p = pnl(t)!;
    b.pnl += p;
    if (p > 0) b.wins++;
    out.set(k, b);
  }
  return [...out.values()].map((b) => ({ ...b, winRate: b.trades > 0 ? (b.wins / b.trades) * 100 : 0 }));
}

/** Closed trades by the local hour they closed in, 0 to 23, only hours with trades. */
export function byHour(trades: readonly Trade[]): Bucket[] {
  return bucketize(trades, (t) => String(new Date(when(t)).getHours())).sort(
    (a, b) => Number(a.key) - Number(b.key),
  );
}

/** Closed trades by the local weekday they closed on, Monday first. */
export function byWeekday(trades: readonly Trade[]): Bucket[] {
  // getDay(): 0 Sunday..6 Saturday; index Monday-first.
  return bucketize(trades, (t) => String((new Date(when(t)).getDay() + 6) % 7)).sort(
    (a, b) => Number(a.key) - Number(b.key),
  );
}

/** Closed trades by symbol, most made first (same shape as the dashboard's "Pair"). */
export function bySymbol(trades: readonly Trade[]): Group[] {
  return groupBy(trades, (t) => symbolOf(t.market));
}

/** The local day that made the most, and the one that lost the most. */
export function bestWorstDay(trades: readonly Trade[]): {
  best: { day: string; pnl: number; trades: number } | null;
  worst: { day: string; pnl: number; trades: number } | null;
} {
  const days = dailyPnl(trades);
  let best: { day: string; pnl: number; trades: number } | null = null;
  let worst: { day: string; pnl: number; trades: number } | null = null;
  for (const [day, d] of days) {
    if (!best || d.pnl > best.pnl) best = { day, pnl: d.pnl, trades: d.trades };
    if (!worst || d.pnl < worst.pnl) worst = { day, pnl: d.pnl, trades: d.trades };
  }
  return { best, worst };
}

/** The equity curve with the drawdown under each point: how far below the running high it sits. */
export function equityDrawdown(trades: readonly Trade[]): { at: number; total: number; drawdown: number }[] {
  let peak = 0;
  return equityCurve(trades).map((p) => {
    peak = Math.max(peak, p.total);
    return { at: p.at, total: p.total, drawdown: peak - p.total };
  });
}
