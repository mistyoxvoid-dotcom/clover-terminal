/* MODIFIED by Clover Terminal: new file; tells the macOS shell about alerts. */
/**
 * The desktop app's part of an alert firing: a message to the native side,
 * which shows a real macOS notification (WKWebView has no browser notice of
 * its own). Outside the desktop app there is no handler and these calls do
 * nothing. No secret ever rides in these messages: a title, a body line, a
 * market name, a log id and a sound id.
 */

interface NativeAlerts {
  postMessage(message: unknown): void;
}

export interface NativeFiring {
  alertId: number;
  title: string;
  body: string;
  market: string;
  sound: string;
}

/** The native handler's name, or null outside the macOS app. */
function handler(): NativeAlerts | null {
  const w = window as unknown as { webkit?: { messageHandlers?: { cloverAlerts?: NativeAlerts } } };
  return w.webkit?.messageHandlers?.cloverAlerts ?? null;
}

/** Ask the shell to request the macOS notification permission (once). */
export function nativeAsk(): void {
  try {
    handler()?.postMessage({ kind: 'ask' });
  } catch {
    // As above.
  }
}

/** Tell the shell an alert fired in this page (the sound already played). */
export function nativeFired(f: NativeFiring): void {
  try {
    handler()?.postMessage({ kind: 'fired', ...f });
  } catch {
    // No shell to tell, or it is gone: the page's own toast and sound stand.
  }
}

/** Tell the shell a batch of new log lines, and which of them this page already announced. */
export function nativeLogLines(lines: unknown[], announced: number[]): void {
  try {
    handler()?.postMessage({ kind: 'log', lines, announced });
  } catch {
    // As above.
  }
}

/** Tell the shell how many log lines are unseen, for the Dock badge. */
export function nativeUnread(count: number): void {
  try {
    handler()?.postMessage({ kind: 'unread', count });
  } catch {
    // As above.
  }
}

/** Tell the shell the log was opened and read: the badge clears. */
export function nativeMarkRead(): void {
  try {
    handler()?.postMessage({ kind: 'markRead' });
  } catch {
    // As above.
  }
}
