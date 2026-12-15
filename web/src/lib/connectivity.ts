/* MODIFIED by Clover Terminal: new file; connection state shared by the native shell and the page (feature 2). */
/**
 * The page's connection state: the native shell's network path (NWPathMonitor,
 * posted as `cloverConnectivity`), the browser's own online flag, and whether
 * the charts' exchange streams are still receiving data. The footer shows the
 * state while the chart stays on screen, and recovers without a reload.
 */
import { createSignal } from 'solid-js';
import { wake } from '../engine/reach';

const [nativeOnline, setNativeOnline] = createSignal<boolean | null>(null);
const [browserOnline, setBrowserOnline] = createSignal(typeof navigator === 'undefined' ? true : (navigator as { onLine?: boolean }).onLine !== false);
const [lastDataAt, setLastDataAt] = createSignal<number | null>(null);
const [charts, setCharts] = createSignal<Record<string, string>>({});

export { lastDataAt, nativeOnline };

/** Called by each chart when its stream state changes; a live stream sets the last-data time. */
export function reportChartLive(id: string, live: string): void {
  const prev = charts();
  if (prev[id] === live) return;
  if (live === 'live') setLastDataAt(Date.now());
  setCharts({ ...prev, [id]: live });
}

export function forgetChart(id: string): void {
  const prev = charts();
  if (!(id in prev)) return;
  const next = { ...prev };
  delete next[id];
  setCharts(next);
}

/** The network is up but every chart stream is stalled or retrying. */
export const feedsDown = (): boolean => {
  const list = Object.values(charts());
  return list.length > 0 && list.every((s) => s === 'stalled' || s === 'retrying');
};

export const connectionOffline = (): boolean => nativeOnline() === false || browserOnline() === false;
export const isConnected = (): boolean => !connectionOffline() && !feedsDown();

let installed = false;

/** Wire the native and browser events once, at page start. */
export function installConnectivity(): void {
  if (installed || typeof window === 'undefined') return;
  installed = true;
  const setNative = (online: boolean) => {
    const was = isConnected();
    setNativeOnline(online);
    if (!was && isConnected()) wake();
  };
  window.addEventListener('cloverConnectivity', (e) => {
    const detail = (e as CustomEvent<{ online?: boolean }>).detail;
    if (typeof detail?.online === 'boolean') setNative(detail.online);
  });
  window.addEventListener('online', () => {
    const was = isConnected();
    setBrowserOnline(true);
    if (!was && isConnected()) wake();
  });
  window.addEventListener('offline', () => setBrowserOnline(false));
}
