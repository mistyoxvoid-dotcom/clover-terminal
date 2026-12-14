/* MODIFIED by Clover Terminal: new file; the correlation matrix computations
 * and candle loading (audit feature C). */
/**
 * The correlation matrix's arithmetic and price loading.
 *
 * Prices come from the ordinary candle engine (openSeries): the archive and
 * the browser cache first through that path, and whatever is still missing
 * over the existing exchange REST fetches, held in the shared Series store,
 * which is also the browser cache (`clover-candles`). Nothing here talks to a
 * new endpoint and nothing asks the server to record these symbols.
 *
 * The matrix itself is Pearson correlation over returns — percent changes of
 * close to close — over the chosen lookback. Returns are what the audit
 * names as Frost's `correlation()` window use, and the same formula runs
 * here, in this pure function, so it can be checked by hand.
 */

import { openSeries, type Cols, type Series } from '../engine/history';
import { isMarket, parseMarket } from './markets';

export const MAX_SYMBOLS = 50;
export const MAX_LOOKBACK = 5000;
export const MIN_PAIR_BARS = 20;

/** Lookback presets the panel offers, in bars of its timeframe. */
export const LOOKBACKS = [100, 250, 500, 1000] as const;

export interface PriceBar {
  time: number;
  close: number;
}

/** One market's closes at the panel's timeframe, oldest first. */
export async function closesOf(market: string, timeframe: string, bars: number, signal?: { cancelled: boolean }): Promise<PriceBar[]> {
  const ref = parseMarket(market);
  if (!ref || ref.venue === 'index') return [];
  const base = timeframe === '1d' ? '1d' : '1h';
  const series: Series = await openSeries(market, base, timeframe);
  if (signal?.cancelled) return [];
  await series.ensure(bars + 2);
  if (signal?.cancelled) return [];
  const cols: Cols = series.cols;
  const out: PriceBar[] = [];
  for (let i = 0; i < cols.time.length; i++) {
    const close = cols.close[i]!;
    if (Number.isFinite(close) && close > 0) out.push({ time: cols.time[i]!, close });
  }
  return out;
}

/** Percent changes between consecutive closes: returns[i] is the change into times[i]. */
export function returnsOf(bars: readonly PriceBar[]): { time: number; value: number }[] {
  const out: { time: number; value: number }[] = [];
  for (let i = 1; i < bars.length; i++) {
    const prev = bars[i - 1]!.close;
    const cur = bars[i]!.close;
    if (prev > 0 && cur > 0) out.push({ time: bars[i]!.time, value: (cur / prev - 1) * 100 });
  }
  return out;
}

/**
 * Pearson correlation of two return series over their shared times, newest
 * `lookback` shared bars. NaN when fewer than MIN_PAIR_BARS shared bars or a
 * side does not move. Both series must be time-sorted.
 */
export function pearson(a: readonly { time: number; value: number }[], b: readonly { time: number; value: number }[], lookback: number): number {
  const shared: [number, number][] = [];
  let i = 0;
  let j = 0;
  while (i < a.length && j < b.length) {
    const ta = a[i]!.time;
    const tb = b[j]!.time;
    if (ta === tb) {
      shared.push([a[i]!.value, b[j]!.value]);
      i++;
      j++;
    } else if (ta < tb) i++;
    else j++;
  }
  const win = shared.slice(-lookback);
  const n = win.length;
  if (n < MIN_PAIR_BARS) return NaN;
  let ma = 0;
  let mb = 0;
  for (const [x, y] of win) {
    ma += x;
    mb += y;
  }
  ma /= n;
  mb /= n;
  let cov = 0;
  let va = 0;
  let vb = 0;
  for (const [x, y] of win) {
    const dx = x - ma;
    const dy = y - mb;
    cov += dx * dy;
    va += dx * dx;
    vb += dy * dy;
  }
  if (va === 0 || vb === 0) return NaN;
  return cov / Math.sqrt(va * vb);
}

/**
 * The whole matrix for n symbols whose returns are already in hand:
 * `m[i][j]` is the correlation of i with j, 1 on the diagonal, NaN where a
 * pair has too little shared history or a flat side.
 */
export function correlationMatrix(series: readonly (readonly { time: number; value: number }[])[], lookback: number): number[][] {
  const n = series.length;
  const m: number[][] = Array.from({ length: n }, () => new Array<number>(n).fill(NaN));
  for (let i = 0; i < n; i++) {
    m[i]![i] = 1;
    for (let j = i + 1; j < n; j++) {
      const v = pearson(series[i]!, series[j]!, lookback);
      m[i]![j] = v;
      m[j]![i] = v;
    }
  }
  return m;
}

/** A symbol as the user types it: `BTC`, `BTCUSDT`, `BTC/USDT`, `binance-perp:BTCUSDT` → a market on `venue`, or null. */
export function marketForSymbol(text: string, venue: string): string | null {
  const t: string = text.trim().toUpperCase();
  if (!t) return null;
  if (isMarket(t)) return t;
  const symbol: string = (t as string).replace(/[\s/_-]+/g, '');

  if (!/^[A-Z0-9]{2,30}$/.test(symbol)) return null;
  const cand = `${venue}:${symbol}`;
  return isMarket(cand) ? cand : null;
}

/** The venue a market list sits on: the first symbol's, or the panel's base. */
export function venueOf(markets: readonly string[], fallback: string): string {
  for (const m of markets) {
    const ref = parseMarket(m);
    if (ref) return ref.venue;
  }
  return fallback;
}

/** The cell's colour: diverging green (near +1) through neutral grey to red (near −1). */
export function corrColor(v: number): string {
  if (!Number.isFinite(v)) return 'transparent';
  const a = Math.min(1, Math.abs(v));
  const bg = [90, 96, 104];
  const fg: [number, number, number] = v >= 0 ? [38, 166, 154] : [242, 54, 69];
  const mix = (k: number) => Math.round(bg[k]! + (fg[k]! - bg[k]!) * a ** 1.4);
  return `rgb(${mix(0)},${mix(1)},${mix(2)})`;
}
