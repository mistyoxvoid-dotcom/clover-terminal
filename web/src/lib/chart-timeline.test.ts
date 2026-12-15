/* MODIFIED by Clover Terminal: new file; tests for the funding-label thinning on chart markers (feature 4). */
/// <reference lib="deno.ns" />
import { assertEquals } from 'jsr:@std/assert@1';
import { setCalendarMarkersOn, setFundingMarkersOn, timelineShapes, type CalendarMarker, type FundingMarker } from './chart-timeline.ts';

const HOUR = 3_600_000;
const SETTLE = 8 * HOUR;
/** 21 settlements, 8 hours apart, starting at a fixed epoch. */
const START = Date.UTC(2025, 0, 1);
const funding: FundingMarker[] = Array.from({ length: 21 }, (_, i) => ({
  at: START + i * SETTLE,
  rate: 0.01,
  label: `+0.0100%/8h`,
  color: '#aabbcc',
}));
const events: CalendarMarker[] = [];

const labelled = (shapes: ReturnType<typeof timelineShapes>): number => shapes.filter((s) => s.label !== null).length;

Deno.test('zoomed in (1m bars): every funding label shows, 70 bars per label is below the 8h spacing', () => {
  setFundingMarkersOn(true);
  setCalendarMarkersOn(false);
  // 1m bars: 70 bars = 70 minutes < 8h, so the 8h floor wins and every label shows.
  const shapes = timelineShapes(funding, events, 1, { barMs: 60_000 });
  assertEquals(shapes.length, 21);
  assertEquals(labelled(shapes), 21);
});

Deno.test('zoomed out (daily bars, wide window): labels thin to about one per 70 days', () => {
  setFundingMarkersOn(true);
  setCalendarMarkersOn(false);
  // Daily bars over a 210-day window: gap = min(70d, span/9 = 23.3d) = 23.3d,
  // so of 21 settlements 8h apart only the first fits the gap and the rest
  // fall within it: 1 label in the first 23 days... the next label lands
  // after 23.3 days, past the last marker, so exactly 1 shows.
  const day = 86_400_000;
  const shapes = timelineShapes(funding, events, 1, {
    from: START,
    to: START + 210 * day,
    barMs: day,
  });
  assertEquals(shapes.length, 21, 'the lines always draw');
  assertEquals(labelled(shapes), 1);
});

Deno.test('a wide visible window thins labels even on hour bars', () => {
  setFundingMarkersOn(true);
  setCalendarMarkersOn(false);
  // Window of 30 days on 1h bars: gap = min(70h, 30d/9 = 80h) = 70h -> every 9th (72h) shows.
  const day = 86_400_000;
  const shapes = timelineShapes(funding, events, 1, {
    from: START,
    to: START + 30 * day,
    barMs: 3_600_000,
  });
  assertEquals(shapes.length, 21);
  const n = labelled(shapes);
  if (!(n >= 2 && n <= 4)) throw new Error(`expected 2..4 labels, got ${n}`);
});

Deno.test('calendar labels always show, funding off means no funding shapes', () => {
  setFundingMarkersOn(false);
  setCalendarMarkersOn(true);
  const cal: CalendarMarker[] = [{ at: START + SETTLE, title: 'FOMC', impact: 'high', label: 'FOMC', color: '#ffffff' }];
  const shapes = timelineShapes(funding, cal, 1, { barMs: 3_600_000 });
  assertEquals(shapes.length, 1);
  assertEquals(shapes[0]?.label, 'FOMC');
});
