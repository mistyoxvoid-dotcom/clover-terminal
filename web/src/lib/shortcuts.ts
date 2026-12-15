/* MODIFIED by Clover Terminal: new file; clover:// shortcuts (feature 3). */
/**
 * clover:// actions, run inside the app: the URL scheme the native shell
 * registers. The shell waits for the local server and dispatches the URL to
 * the page; the page uses the same local API and session as every button.
 *   clover://price/ETHUSDT
 *   clover://alert?symbol=ETHUSDT&price=3000&dir=above
 */
import { errorText } from './error-text';
import { createAlert } from './alerts';
import { tl, tlf } from './i18n';
import { toast } from './toasts';

const SYMBOL = /^[A-Z0-9]{2,20}$/;

function reply(ok: boolean, message: string): void {
  const bridge = (window as unknown as { webkit?: { messageHandlers?: { cloverNative?: { postMessage(m: unknown): void } } } }).webkit;
  bridge?.messageHandlers?.cloverNative?.postMessage({ type: 'shortcutResult', ok, message });
  if (ok) toast({ tone: 'info', title: message }, 8000);
  else toast({ tone: 'warn', title: tl('Shortcut'), body: message }, 10000);
}

interface Product {
  venue: string;
  symbol: string;
  last: number | null;
}

/** Finds a symbol in the local catalogue, Binance perp first, then any perp, then any venue. */
function find(products: Product[], symbol: string): Product | null {
  const matches = products.filter((p) => p.symbol.toUpperCase() === symbol);
  return matches.find((p) => p.venue === 'binance-perp') ?? matches.find((p) => p.venue.endsWith('-perp')) ?? matches[0] ?? null;
}

async function catalogue(): Promise<Product[]> {
  const res = await fetch('/api/catalog');
  if (!res.ok) throw new Error(`the clover server answered ${res.status}`);
  const body = (await res.json()) as { markets?: Record<string, unknown[][]> };
  const out: Product[] = [];
  for (const [venue, rows] of Object.entries(body.markets ?? {})) {
    if (!Array.isArray(rows)) continue;
    for (const row of rows) {
      if (!Array.isArray(row) || typeof row[0] !== 'string') continue;
      const last = typeof row[5] === 'number' && Number.isFinite(row[5]) ? row[5] : null;
      out.push({ venue, symbol: row[0], last });
    }
  }
  return out;
}

function priceText(p: Product): string {
  return p.last !== null ? `${p.last.toLocaleString('en-US', { maximumFractionDigits: 8 })} USD` : tl('last price unavailable');
}

async function getPrice(symbolRaw: string): Promise<void> {
  const symbol = symbolRaw.trim().toUpperCase();
  if (!SYMBOL.test(symbol)) return reply(false, tlf('Unknown symbol: {0}', symbolRaw));
  try {
    const product = find(await catalogue(), symbol);
    if (!product) return reply(false, tlf('Unknown symbol: {0}', symbol));
    reply(true, tlf('Price: {0} ({1})', priceText(product), product.venue));
  } catch (e) {
    reply(false, tlf('Price unavailable: {0}', errorText(e)));
  }
}

async function makeAlert(url: URL): Promise<void> {
  const symbol = (url.searchParams.get('symbol') ?? '').trim().toUpperCase();
  const dir = (url.searchParams.get('dir') ?? 'above').trim().toLowerCase();
  const price = Number(url.searchParams.get('price'));
  if (!SYMBOL.test(symbol)) return reply(false, tlf('Unknown symbol: {0}', symbol));
  if (dir !== 'above' && dir !== 'below') return reply(false, tl('dir must be above or below'));
  if (!Number.isFinite(price) || price <= 0 || price >= 1e12) return reply(false, tl('price must be a positive number'));
  try {
    const product = find(await catalogue(), symbol);
    if (!product) return reply(false, tlf('Unknown symbol: {0}', symbol));
    const market = `${product.venue}:${product.symbol}`;
    await createAlert(market, dir === 'above' ? 'greater' : 'less', price, null, product.last ?? undefined);
    reply(true, tlf('Alert created: {0} {1} {2}', symbol, dir, price));
  } catch (e) {
    reply(false, tlf('Alert not created: {0}', errorText(e)));
  }
}

async function run(urlText: string): Promise<void> {
  let url: URL;
  try {
    url = new URL(urlText);
  } catch {
    return reply(false, tlf('Use clover://price/SYMBOL or clover://alert?symbol=SYMBOL&price=…&dir=above or below', ''));
  }
  if (url.protocol !== 'clover:') return reply(false, tl('Use clover://price/SYMBOL or clover://alert?symbol=SYMBOL&price=…&dir=above or below'));
  const action = url.hostname.toLowerCase();
  if (action === 'price') {
    const path = decodeURIComponent(url.pathname.replace(/^\/+/, ''));
    return getPrice(path || (url.searchParams.get('symbol') ?? ''));
  }
  if (action === 'alert') return makeAlert(url);
  reply(false, tl('Use clover://price/SYMBOL or clover://alert?symbol=SYMBOL&price=…&dir=above or below'));
}

let installed = false;
export function installShortcuts(): void {
  if (installed || typeof window === 'undefined') return;
  installed = true;
  window.addEventListener('cloverDeeplink', (e) => {
    const detail = (e as CustomEvent<string>).detail;
    if (typeof detail === 'string') void run(detail);
  });
}
