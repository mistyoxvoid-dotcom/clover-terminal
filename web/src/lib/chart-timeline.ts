/* MODIFIED by Clover Terminal: new file; funding settlement and calendar markers on the chart (feature 4). */
/**
 * Chart timeline overlay: funding settlement markers (from /api/funding, the
 * same diverging colour scale as the funding heat mode) and calendar event
 * markers (local manual/imported events plus the opt-in online US calendar).
 * Shapes are handed to the chart as locked, non-persistent overlay drawings.
 */
import { createSignal } from 'solid-js';
import { readPref, writePref } from './prefs';
import { localEvents, type Impact } from './local-calendar';
import { colormap, isLight } from './heatmap';
import { fundingText, heatCoin, shadeOf } from '../engine/funding-heat';

export interface FundingMarker {
  at: number;
  rate: number;
  label: string;
  color: string;
}

export interface CalendarMarker {
  at: number;
  title: string;
  impact: Impact;
  label: string;
  color: string;
}

export interface TimelineShape {
  kind: string;
  points: { time: number; price: number }[];
  label: string | null;
  style: Record<string, string | number | boolean>;
}

const PREF = 'clover:chartOverlays';
const read = (): { funding: boolean; calendar: boolean } => {
  try {
    const raw = readPref(PREF);
    const p = raw ? (JSON.parse(raw) as { funding?: boolean; calendar?: boolean }) : {};
    return { funding: p.funding === true, calendar: p.calendar === true };
  } catch {
    return { funding: false, calendar: false };
  }
};
const initial = read();
export const [fundingMarkersOn, setFundingMarkersOn] = createSignal(initial.funding);
export const [calendarMarkersOn, setCalendarMarkersOn] = createSignal(initial.calendar);
const save = () => writePref(PREF, JSON.stringify({ funding: fundingMarkersOn(), calendar: calendarMarkersOn() }));
export const toggleFundingMarkers = (): void => {
  setFundingMarkersOn((v) => !v);
  save();
};
export const toggleCalendarMarkers = (): void => {
  setCalendarMarkersOn((v) => !v);
  save();
};

const HOUR = 3_600_000;
/** Eight-hourly settlements at 00:00, 08:00 and 16:00 UTC. */
const SETTLE = 8 * HOUR;
const KEEP = 7 * 86_400_000;
const cache = new Map<string, { at: number; markers: FundingMarker[] }>();

/** Funding settlement markers for a market, from `/api/funding` (hourly, last 7 days). */
export async function fundingMarkers(market: string, signal?: AbortSignal): Promise<FundingMarker[]> {
  const coin = heatCoin(market);
  if (!coin) return [];
  const hit = cache.get(coin);
  if (hit && Date.now() - hit.at < 60_000) return hit.markers;
  const now = Date.now();
  const from = now - KEEP;
  let got: { time?: number[]; close?: number[]; mean?: number[] };
  try {
    const res = await fetch(`/api/funding?coin=${encodeURIComponent(coin)}&step=${HOUR}&from=${from}`, { signal });
    if (!res.ok) return [];
    got = (await res.json()) as { time?: number[]; close?: number[]; mean?: number[] };
  } catch {
    return [];
  }
  const times = Array.isArray(got.time) ? got.time : [];
  const rates = Array.isArray(got.close) && got.close.length === times.length ? got.close : Array.isArray(got.mean) ? got.mean : [];
  const picked: { at: number; rate: number }[] = [];
  for (let i = 0; i < times.length; i += 1) {
    const t = times[i]!;
    if (!Number.isFinite(t) || t % SETTLE !== 0) continue;
    const r = rates[i];
    if (typeof r !== 'number' || !Number.isFinite(r)) continue;
    picked.push({ at: t, rate: r });
  }
  const clamp = Math.max(...picked.map((p) => Math.abs(p.rate)), 1e-9);
  const bg = getComputedStyle(document.documentElement).getPropertyValue('--bg').trim() || '#070907';
  const colors = colormap('ember', isLight(bg));
  const markers: FundingMarker[] = picked.map((p) => ({
    at: p.at,
    rate: p.rate,
    label: fundingText(p.rate),
    color: hex(colors[shadeOf(p.rate, clamp)] ?? colors[128]!),
  }));
  cache.set(coin, { at: now, markers });
  return markers;
}

const hex = ([r, g, b]: [number, number, number, number]): string => `#${[r, g, b].map((v) => Math.max(0, Math.min(255, v)).toString(16).padStart(2, '0')).join('')}`;

/**
 * MODIFIED by Clover Terminal (feature 4): the fallback funding-label gap
 * when the caller gives no bar width — roughly 9 labels across the window
 * (never below one a settlement, enforced by the caller).
 */
const barPx = (view?: { from?: number; to?: number }): number => {
  const span =
    view && Number.isFinite(view.from) && Number.isFinite(view.to) && (view.to ?? 0) > (view.from ?? 0)
      ? (view.to ?? 0) - (view.from ?? 0)
      : 7 * 86_400_000;
  return span / 9;
};

const token = (name: string, fallback: string): string => {
  try {
    return getComputedStyle(document.documentElement).getPropertyValue(name).trim() || fallback;
  } catch {
    return fallback;
  }
};

/** Calendar markers: local manual/imported events, and the opt-in online US calendar when enabled. */
export async function calendarMarkers(signal?: AbortSignal): Promise<CalendarMarker[]> {
  const now = Date.now();
  const out: CalendarMarker[] = [];
  for (const e of localEvents()) {
    out.push({
      at: e.at,
      title: e.title,
      impact: e.impact,
      label: e.title.length > 26 ? `${e.title.slice(0, 25)}…` : e.title,
      color: e.impact === 'high' ? token('--bear', '#ff4d5f') : e.impact === 'low' ? token('--muted', '#8b938c') : token('--warn', '#ffc247'),
    });
  }
  try {
    const res = await fetch('/api/econ', { signal });
    if (res.ok) {
      const got = (await res.json()) as { enabled?: boolean; events?: { at: number; title: string; core?: boolean }[] };
      if (got.enabled && Array.isArray(got.events)) {
        for (const e of got.events) {
          if (!Number.isFinite(e.at) || !e.title) continue;
          const impact: Impact = e.core ? 'high' : 'medium';
          out.push({
            at: e.at,
            title: e.title,
            impact,
            label: e.title.length > 26 ? `${e.title.slice(0, 25)}…` : e.title,
            color: impact === 'high' ? token('--bear', '#ff4d5f') : token('--warn', '#ffc247'),
          });
        }
      }
    }
  } catch {
    // The online feed is optional; local events still show.
  }
  const seen = new Set<string>();
  return out
    .filter((e) => e.at >= now - 14 * 86_400_000 && e.at <= now + 14 * 86_400_000)
    .filter((e) => {
      const k = `${e.at}|${e.title}`;
      if (seen.has(k)) return false;
      seen.add(k);
      return true;
    })
    .sort((a, b) => a.at - b.at);
}

/**
 * Locked overlay shapes for the chart: one vertical line per marker, labelled.
 *
 * MODIFIED by Clover Terminal (feature 4): funding labels thin out instead of
 * overlapping. The visible window is `view` (first/last millisecond shown);
 * markers are spaced 8 hours apart, so the width per marker decides how many
 * labels fit. A label is drawn only when the previous drawn label is at
 * least `minLabelGapMs` behind it, where the gap is a quarter of the window
 * divided by a rough label budget — zoomed out, most funding labels are
 * skipped and every nth readable one (still every 8 hours) is shown; zoomed
 * in, all of them show. Calendar events are rarer and always labelled. The
 * lines themselves always draw.
 */
export function timelineShapes(
  funding: FundingMarker[],
  events: CalendarMarker[],
  atPrice = 1,
  view?: { from?: number; to?: number; barMs?: number },
): TimelineShape[] {
  const out: TimelineShape[] = [];
  if (fundingMarkersOn()) {
    const span =
      view && Number.isFinite(view.from) && Number.isFinite(view.to) && (view.to ?? 0) > (view.from ?? 0)
        ? (view.to ?? 0) - (view.from ?? 0)
        : 7 * 86_400_000;
    // Settlements are 8 hours apart. A funding label is about 62 px wide and
    // needs a few px of clearance, so two drawn labels need roughly 70 px
    // between them. The caller passes the bar width in ms, so the gap is
    // 70 bars; with no bar width it falls back to a fixed budget of 9 labels
    // across the window (never below one a settlement).
    const barGap = Number.isFinite(view?.barMs) && (view?.barMs ?? 0) > 0 ? (view?.barMs ?? 0) * 70 : barPx(view);
    const minGap = Math.max(SETTLE, Math.min(barGap, span / 9));
    let lastLabelAt = -Infinity;
    for (const m of funding) {
      const show = m.at - lastLabelAt >= minGap;
      if (show) lastLabelAt = m.at;
      out.push({ kind: 'vertical', points: [{ time: m.at, price: atPrice }], label: show ? m.label : null, style: { color: m.color, width: 1, dash: 'dashed', textColor: m.color } });
    }
  }
  if (calendarMarkersOn()) {
    for (const e of events) {
      out.push({ kind: 'vertical', points: [{ time: e.at, price: atPrice }], label: e.label, style: { color: e.color, width: 1, dash: 'dotted', textColor: e.color } });
    }
  }
  return out;
}
