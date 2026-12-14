/* MODIFIED by Clover Terminal: new file; the native shell asks for the focused chart's place and name for File → Save Chart Image. */
/**
 * What the native File menu needs to save a chart picture (feature 8).
 *
 * The shell captures the web view itself at the screen's real scale and
 * crops to the chart area; the page only answers where that area is and
 * what the chart is. The answer is the focused chart's canvas box in CSS
 * pixels relative to the web view, plus a file name with the symbol, the
 * timeframe and a timestamp. No title or mark is drawn by either side:
 * the picture is the chart exactly as displayed.
 */
import { focusedPanel, targetChart } from '../workspace/store';
import { marketOf, timeframeOf } from '../workspace/store';
import { symbolOf } from '../lib/markets';
import { tfLabel } from '../lib/timeframes';
import { formatFileTime } from '../lib/timezone';

export interface NativeChartRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface NativeChartInfo {
  /** Canvas box relative to the web view, in CSS pixels; null when no chart is found. */
  rect: NativeChartRect | null;
  /** e.g. "ETHUSDT 1m 2026-12-14 14-05-30.png" — symbol, timeframe, timestamp. */
  fileName: string;
}

/** The chart the shell should picture: the focused one, else the last used. */
function chartPanel() {
  const focused = focusedPanel();
  if (focused?.type === 'chart') return focused;
  const target = targetChart();
  if (target) return target;
  // No panel answer: still name the file from the first visible chart box.
  return null;
}

function fileNameFor(panel: ReturnType<typeof chartPanel>): string {
  if (panel) return `clover ${symbolOf(marketOf(panel))} ${tfLabel(timeframeOf(panel))} ${formatFileTime(Date.now())}.png`;
  const box = document.querySelector('.canvasbox');
  void box;
  return `clover chart ${formatFileTime(Date.now())}.png`;
}

function rectOf(el: Element): NativeChartRect | null {
  const view = document.documentElement.getBoundingClientRect();
  const r = el.getBoundingClientRect();
  if (r.width === 0 || r.height === 0) return null;
  return {
    x: r.left - view.left,
    y: r.top - view.top,
    width: r.width,
    height: r.height,
  };
}

function chartRect(panelId: string): NativeChartRect | null {
  const el = document.querySelector(`.canvasbox[data-clover-panel="${panelId}"]`);
  const byId = el ? rectOf(el) : null;
  if (byId) return byId;
  // When a chart panel was chosen, take no other chart's box: the file
  // name comes from that panel, so a first-visible fallback would save
  // one chart under another's name (focus on a chart behind a tab or
  // maximized group, a parked desktop, or a stale panel id). Null here
  // makes the shell say there is no chart to save.
  if (panelId) return null;
  // Fallback only with no panel chosen: the first visible chart box.
  for (const box of document.querySelectorAll('.canvasbox')) {
    const r = rectOf(box);
    if (r) return r;
  }
  return null;
}

/** Run when the shell asks (clover-chart-info event); writes window.__cloverChartInfo. */
export function answerChartInfo(): void {
  const panel = chartPanel();
  const info: NativeChartInfo = {
    rect: panel ? chartRect(panel.id) : chartRect(''),
    fileName: fileNameFor(panel),
  };
  (window as unknown as { __cloverChartInfo?: NativeChartInfo }).__cloverChartInfo = info;
}

/** Wire once from the shell bridge; safe to call more than once. */
let wired = false;
export function wireNativeChart(): void {
  if (wired || typeof window === 'undefined') return;
  wired = true;
  window.addEventListener('clover-chart-info', answerChartInfo);
}
