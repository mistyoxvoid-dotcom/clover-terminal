/* MODIFIED by Clover Terminal: new file; native shell asks the page to prove its live connections. */
/**
 * Reconnect after wake or a network change (feature 7).
 *
 * The page's own streams already recover: when it comes back into view or
 * the network reports "online", the engine's reach module wakes every
 * socket, beats it, and replaces the one that stays silent. What the page
 * cannot see is the Mac waking while the window is hidden, or the network
 * changing with no browser "online" event. So the native shell posts a
 * small `cloverReconnect` event on those moments, and this handler runs
 * the same wake path. Nothing reloads and no page state is cleared: the
 * sockets prove themselves or are replaced, and the page carries on.
 */
import { wake } from '../engine/reach';

/** Wire once from the shell bridge; safe to call more than once. */
let wired = false;
export function wireNativeReconnect(): void {
  if (wired || typeof window === 'undefined') return;
  wired = true;
  const probe = () => {
    try {
      wake();
    } catch {
      // A wake that cannot run leaves the streams' own timers to recover.
    }
  };
  window.addEventListener('cloverReconnect', probe);
  // A hidden window shown again is the same moment, seen from the page.
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) probe();
  });
  window.addEventListener('online', probe);
}
