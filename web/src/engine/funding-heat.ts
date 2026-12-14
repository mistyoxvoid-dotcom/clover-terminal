/* MODIFIED by Clover Terminal: new file; the funding/OI heat mode (Feature 1). */
/**
 * Funding and open-interest heat: one value a bar, coloured on the chart.
 *
 * The server already records both series and serves them as candles:
 * `/api/funding` (the OI-weighted rate, percent per eight hours — the same
 * unit a Frost Script reads as `close("funding")`) and `/api/open-interest`
 * (total OI in coins). This module fetches them in the steps the chart needs
 * (`stepFor` from served.ts), folds them to the chart's bar times with the
 * same carry rule Frost uses (last reading carried up to two hours over an
 * empty bar), and turns each bar into a shade on the heatmap colormap.
 *
 * Funding is signed: positive usually means longs pay shorts. The shade is
 * not from the absolute value alone. A diverging scale is used instead:
 * negative funding shades through the colormap's low end, zero sits at the
 * ramp's middle shade, positive shades through the high end, with the ends
 * clamped. The legend shows the clamp (-clamp … 0 … +clamp, percent per
 * eight hours) so a colour can always be read back to a number.
 *
 * The clamp is robust (MODIFIED by Clover Terminal): it is the larger
 * magnitude of the 2nd and 98th percentiles of the signed values in view,
 * not the single largest value. One spike therefore saturates at the ramp's
 * end instead of stretching the scale and leaving most bars pale. With
 * fewer than 20 values, or a percentile of zero, the largest value is the
 * clamp, as before.
 *
 * OI heat is the change of total OI from one bar to the next, in percent of
 * the previous bar, on the same diverging scale. Its legend shows percent,
 * and its clamp is worked out the same robust way.
 *
 * No new network call: both endpoints are already listed, and already used
 * by the OI study and by Frost `served.ts`.
 */
import { coinOf } from './open-interest';
import { stepFor } from './served';

export type HeatSourceKind = 'funding' | 'oi';

export interface HeatPoint {
  /** Bar open time, ms. */
  time: number;
  /** Funding: mean rate that bar, percent per eight hours. OI: bar close. NaN where no data. */
  value: number;
  /** OI only: percent change from the previous bar. Funding: same as `value`. */
  change: number;
}

export interface HeatSeries {
  points: HeatPoint[];
  /** First and last bar times with data; NaN when none. */
  first: number;
  last: number;
  /** The largest absolute scaled value (funding %/8h, or OI change %). */
  maxAbs: number;
  /** MODIFIED by Clover Terminal: the robust scale end the shades use (the 2nd-98th percentile clamp); the legend shows this. */
  clampAbs: number;
}

export const emptySeries = (): HeatSeries => ({ points: [], first: Number.NaN, last: Number.NaN, maxAbs: 0, clampAbs: 0 });

interface Candles {
  time: number[];
  open: number[];
  high: number[];
  low: number[];
  close: number[];
  mean?: number[];
}

const HOUR = 3_600_000;
/** Last reading carried over an empty bar this long, as in served.ts. */
const CARRY_MS = 2 * HOUR;
/** How far back to ask. Matches served.ts; the server folds to at most MAX_STEPS steps. */
const KEPT_MS = 20 * 365 * 24 * HOUR;
const MAX_STEPS = 19_000;

/** The coin behind a chart market, as the server names it. */
export function heatCoin(market: string): string {
  const symbol = market.split(':')[1] ?? market;
  return coinOf(symbol).toUpperCase().replace(/[^A-Z0-9]/g, '');
}

/** The step to ask for a bar of `barMs`, as served.ts chooses for this kind. */
export const heatStepFor = (barMs: number, kind: HeatSourceKind): number => stepFor(barMs, kind);

/**
 * Fold fetched steps into `times` (chart bar opens). Returns one value a bar:
 * the mean for funding, the close for OI, with the two-hour carry rule.
 */
export function foldHeat(kind: HeatSourceKind, steps: Candles, times: readonly number[]): HeatPoint[] {
  const out: HeatPoint[] = [];
  let j = 0;
  let last = Number.NaN;
  let lastAt = -Infinity;
  for (let i = 0; i < times.length; i++) {
    const start = times[i]!;
    const end = i + 1 < times.length ? times[i + 1]! : Infinity;
    while (j < steps.time.length && steps.time[j]! < start) j++;
    let value = Number.NaN;
    if (kind === 'funding') {
      let sum = 0;
      let count = 0;
      for (let k = j; k < steps.time.length && steps.time[k]! < end; k++) {
        const m = steps.mean?.[k] ?? steps.close[k]!;
        if (Number.isFinite(m)) {
          sum += m;
          count++;
        }
      }
      if (count > 0) value = sum / count;
    } else {
      for (let k = j; k < steps.time.length && steps.time[k]! < end; k++) {
        const c = steps.close[k]!;
        if (Number.isFinite(c)) value = c;
      }
    }
    while (j < steps.time.length && steps.time[j]! < end) j++;
    if (Number.isFinite(value)) {
      last = value;
      lastAt = start;
    } else if (Number.isFinite(last) && start - lastAt <= CARRY_MS) {
      value = last;
    }
    out.push({ time: start, value, change: value });
  }
  // OI change: percent from the previous bar that has a value.
  if (kind === 'oi') {
    for (let i = 0; i < out.length; i++) {
      const cur = out[i]!.value;
      let prev = Number.NaN;
      for (let p = i - 1; p >= 0; p--) {
        if (Number.isFinite(out[p]!.value)) {
          prev = out[p]!.value;
          break;
        }
      }
      out[i]!.change = Number.isFinite(cur) && Number.isFinite(prev) && prev !== 0 ? ((cur - prev) / prev) * 100 : Number.NaN;
    }
  }
  return out;
}

/**
 * MODIFIED by Clover Terminal: the robust scale end for `values` — the
 * larger magnitude of the 2nd and 98th percentiles (linear interpolation),
 * so the ends of the signed range clamp about the outer 2% on each side.
 * Falls back to the largest absolute value when there are fewer than 20
 * values or the percentiles are zero, where a percentile means nothing.
 */
export function robustClamp(values: readonly number[]): number {
  const finite = values.filter(Number.isFinite);
  if (finite.length === 0) return 0;
  const maxAbs = Math.max(...finite.map(Math.abs));
  if (finite.length < 20 || !(maxAbs > 0)) return maxAbs;
  const sorted = [...finite].sort((a, b) => a - b);
  const at = (q: number): number => {
    const pos = q * (sorted.length - 1);
    const lo = Math.floor(pos);
    const hi = Math.min(sorted.length - 1, lo + 1);
    return sorted[lo]! + (sorted[hi]! - sorted[lo]!) * (pos - lo);
  };
  const clamp = Math.max(Math.abs(at(0.02)), Math.abs(at(0.98)));
  return clamp > 0 ? clamp : maxAbs;
}

/** First/last data times, the largest absolute scaled value, and its robust clamp. */
export function summarize(kind: HeatSourceKind, points: readonly HeatPoint[]): HeatSeries {
  let first = Number.NaN;
  let last = Number.NaN;
  let maxAbs = 0;
  const values: number[] = [];
  for (const p of points) {
    const v = kind === 'oi' ? p.change : p.value;
    if (!Number.isFinite(v)) continue;
    if (!Number.isFinite(first)) first = p.time;
    last = p.time;
    maxAbs = Math.max(maxAbs, Math.abs(v));
    values.push(v);
  }
  return { points: [...points], first, last, maxAbs, clampAbs: robustClamp(values) };
}

/**
 * A value's place on a diverging scale, -1..1. Funding: value / maxAbs,
 * clamped. Zero is 0. Where maxAbs is 0 every value is NaN.
 */
export function diverging(value: number, maxAbs: number): number {
  if (!Number.isFinite(value) || !(maxAbs > 0)) return Number.NaN;
  const t = value / maxAbs;
  return Math.max(-1, Math.min(1, t));
}

/** A diverging value to a colormap shade 0..255: negatives low, positives high, 0 at the ramp's middle. */
export function shadeOf(value: number, maxAbs: number, gamma = 1): number {
  const t = diverging(value, maxAbs);
  if (!Number.isFinite(t)) return -1;
  const mag = Math.min(1, Math.abs(t)) ** gamma;
  return t < 0 ? Math.round(128 - mag * 128) : Math.round(128 + mag * 127);
}

/**
 * Fetch one series' raw steps for a chart of `barMs` bars, from `fromTime`
 * (clamped to what the server keeps), as served.ts asks. Returns null where
 * the server has no such coin (404), the answer is empty, or the request
 * fails. `signal` aborts a stale load. The caller folds the steps to its
 * bar times with `foldHeat`.
 */
export async function fetchHeatSteps(
  kind: HeatSourceKind,
  market: string,
  barMs: number,
  fromTime: number,
  signal?: AbortSignal,
): Promise<{ steps: Candles; coin: string } | null> {
  const coin = heatCoin(market);
  if (!coin || !(barMs > 0)) return null;
  const step = heatStepFor(barMs, kind);
  const edge = Math.max(Date.now() - KEPT_MS, Date.now() - step * MAX_STEPS);
  const askFrom = Math.max(Math.ceil(edge / step) * step, Math.floor(fromTime / step) * step);
  const path = kind === 'funding' ? 'funding' : 'open-interest';
  let res: Response;
  try {
    res = await fetch(`/api/${path}?coin=${encodeURIComponent(coin)}&step=${step}&from=${askFrom}`, { signal });
  } catch {
    return null;
  }
  if (!res.ok) return null;
  let got: Candles;
  try {
    got = (await res.json()) as Candles;
  } catch {
    return null;
  }
  if (!Array.isArray(got.time) || got.time.length === 0 || !Array.isArray(got.close)) return null;
  return { steps: got, coin };
}

/** A funding value for the legend/tooltip, always with its unit. */
export function fundingText(ratePercentPer8h: number): string {
  if (!Number.isFinite(ratePercentPer8h)) return '—';
  const sign = ratePercentPer8h > 0 ? '+' : '';
  return `${sign}${ratePercentPer8h.toFixed(4)}%/8h`;
}

/** An OI change for the legend/tooltip. */
export function oiChangeText(pct: number): string {
  if (!Number.isFinite(pct)) return '—';
  const sign = pct > 0 ? '+' : '';
  return `${sign}${pct.toFixed(2)}%`;
}
