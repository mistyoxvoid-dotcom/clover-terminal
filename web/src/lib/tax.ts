/* MODIFIED by Clover Terminal: new file; tax export maths (feature 5). */
/**
 * Closed-trade tax export: a data export, not tax advice. Rules differ by
 * country; this file makes no claim about any of them.
 *
 * Inputs are round trips. Each trade has one or more opens (lots) and one or
 * more closes (partial closes are supported); a plain trade is one lot at its
 * entry and one close for its full size at its exit. Lots match per asset and
 * side with FIFO (default), LIFO or average cost. Journal trades carry no
 * funding; the funding column is signed (positive received, negative paid).
 */
import type { ClosedTrade } from '../training/model';
import type { Trade } from '../journal/model';

export type TaxMethod = 'fifo' | 'lifo' | 'average';
export type TaxSource = 'journal' | 'paper';

export interface TaxClose {
  qty: number;
  price: number;
  at: number;
}

export interface TaxOpen {
  qty: number;
  price: number;
  at: number;
}

export interface TaxTrade {
  id: string;
  source: TaxSource;
  asset: string;
  venue: string;
  side: 'long' | 'short';
  entry: number;
  exit: number;
  qty: number;
  fees: number;
  /** Signed: positive received, negative paid. */
  funding: number;
  openedAt: number;
  closedAt: number;
  opens?: TaxOpen[];
  closes?: TaxClose[];
}

export interface TaxRow {
  asset: string;
  venue: string;
  side: 'long' | 'short';
  source: TaxSource;
  openedAt: number;
  closedAt: number;
  quantity: number;
  proceeds: number;
  costBasis: number;
  fees: number;
  funding: number;
  gain: number;
  holdingDays: number;
}

const DAY = 86_400_000;
const isoDay = (ms: number) => new Date(ms).toISOString().slice(0, 10);
const yearOf = (ms: number) => new Date(ms).getUTCFullYear();

interface Lot {
  openedAt: number;
  qty: number;
  price: number;
}

interface CloseEvent {
  trade: TaxTrade;
  qty: number;
  price: number;
  at: number;
  fee: number;
  funding: number;
}

function eventsOf(trades: TaxTrade[]): { opens: { lot: Lot; key: string }[]; closes: CloseEvent[] } {
  const opens: { lot: Lot; key: string }[] = [];
  const closes: CloseEvent[] = [];
  for (const t of trades) {
    const key = `${t.asset}|${t.side}`;
    const openList: TaxOpen[] = t.opens?.length ? t.opens : [{ qty: t.qty, price: t.entry, at: t.openedAt }];
    const closeList: TaxClose[] = t.closes?.length ? t.closes : [{ qty: t.qty, price: t.exit, at: t.closedAt }];
    for (const o of openList) opens.push({ lot: { openedAt: o.at, qty: o.qty, price: o.price }, key });
    const totalQty = closeList.reduce((s, c) => s + c.qty, 0) || t.qty;
    for (const c of closeList) {
      const share = c.qty / totalQty;
      closes.push({ trade: t, qty: c.qty, price: c.price, at: c.at, fee: t.fees * share, funding: t.funding * share });
    }
  }
  opens.sort((a, b) => a.lot.openedAt - b.lot.openedAt);
  closes.sort((a, b) => a.at - b.at || a.trade.id.localeCompare(b.trade.id));
  return { opens, closes };
}

function rowOf(t: TaxTrade, lot: Lot, close: CloseEvent, qty: number): TaxRow {
  const proceeds = t.side === 'long' ? qty * close.price : qty * lot.price;
  const costBasis = t.side === 'long' ? qty * lot.price : qty * close.price;
  const feeShare = close.fee * (qty / close.qty);
  const fundShare = close.funding * (qty / close.qty);
  return {
    asset: t.asset,
    venue: t.venue,
    side: t.side,
    source: t.source,
    openedAt: lot.openedAt,
    closedAt: close.at,
    quantity: qty,
    proceeds,
    costBasis,
    fees: feeShare,
    funding: fundShare,
    gain: proceeds - costBasis - feeShare + fundShare,
    holdingDays: Math.max(0, Math.round((close.at - lot.openedAt) / DAY)),
  };
}

/** Matches every close against open lots with the chosen cost-basis method. */
export function rowsFor(trades: TaxTrade[], method: TaxMethod = 'fifo'): TaxRow[] {
  const { opens, closes } = eventsOf(trades);
  const lots = new Map<string, Lot[]>();
  const pools = new Map<string, { qty: number; cost: number }>();
  let openIndex = 0;
  const applyOpens = (until: number) => {
    while (openIndex < opens.length && opens[openIndex]!.lot.openedAt <= until) {
      const { lot, key } = opens[openIndex++]!;
      const list = lots.get(key) ?? [];
      list.push({ ...lot });
      lots.set(key, list);
      const pool = pools.get(key) ?? { qty: 0, cost: 0 };
      pool.qty += lot.qty;
      pool.cost += lot.qty * lot.price;
      pools.set(key, pool);
    }
  };
  const out: TaxRow[] = [];
  for (const close of closes) {
    applyOpens(close.at);
    const key = `${close.trade.asset}|${close.trade.side}`;
    let left = close.qty;
    if (method === 'average') {
      const pool = pools.get(key) ?? { qty: 0, cost: 0 };
      const take = Math.min(left, pool.qty);
      if (take <= 0) continue;
      const avg = pool.cost / pool.qty;
      const lot: Lot = { openedAt: close.trade.openedAt, qty: take, price: avg };
      out.push(rowOf(close.trade, lot, close, take));
      pool.qty -= take;
      pool.cost -= take * avg;
      left -= take;
      if (pool.qty <= 1e-12) { pool.qty = 0; pool.cost = 0; }
      pools.set(key, pool);
      continue;
    }
    const list = lots.get(key) ?? [];
    while (left > 1e-12) {
      const index = method === 'fifo' ? 0 : list.length - 1;
      const lot = list[index];
      if (!lot) break;
      const take = Math.min(left, lot.qty);
      out.push(rowOf(close.trade, lot, close, take));
      lot.qty -= take;
      left -= take;
      if (lot.qty <= 1e-12) list.splice(index, 1);
    }
    lots.set(key, list);
  }
  out.sort((a, b) => a.closedAt - b.closedAt || a.asset.localeCompare(b.asset));
  return out;
}

/** Rows whose close date falls in `year` (UTC). */
export const yearRows = (rows: TaxRow[], year: number): TaxRow[] => rows.filter((r) => yearOf(r.closedAt) === year);

export const totalsOf = (rows: TaxRow[]) =>
  rows.reduce(
    (t, r) => ({
      quantity: t.quantity + r.quantity,
      proceeds: t.proceeds + r.proceeds,
      costBasis: t.costBasis + r.costBasis,
      fees: t.fees + r.fees,
      funding: t.funding + r.funding,
      gain: t.gain + r.gain,
    }),
    { quantity: 0, proceeds: 0, costBasis: 0, fees: 0, funding: 0, gain: 0 },
  );

/** A closed journal trade as a tax trade. Trades with fills use those partial closes. */
export function journalToTax(t: Trade): TaxTrade | null {
  if (t.exit === null || t.closedAt === null || !['win', 'loss', 'closed', 'breakeven'].includes(t.status)) return null;
  const [venue, symbol] = t.market.includes(':') ? t.market.split(':') : ['', t.market];
  const { opens, closes } = heldAmounts(t);
  return {
    id: `journal:${t.id}`,
    source: 'journal',
    asset: symbol ?? t.market,
    venue: venue || (t.market.split('-')[0] ?? ''),
    side: t.side,
    entry: t.entry,
    exit: t.exit,
    qty: opens ? opens.reduce((s, o) => s + o.qty, 0) : t.qty,
    fees: t.fees ?? 0,
    funding: 0,
    openedAt: t.openedAt ?? opens?.[0]?.at ?? t.closedAt,
    closedAt: t.closedAt,
    opens,
    closes,
  };
}

/**
 * A trade's opens and closes for lot matching, with fills weighed enough that
 * a close never asks for more coins than were opened and held at that moment.
 * Fills are weighed in time order against what is held: an out beyond what is
 * held is trimmed to what is held, and an add before its take counts with the
 * coins it brought. A trade's stored closes can otherwise exceed its opens
 * (a take recorded against a size the journal later shrank), which would
 * strand a close with no lot and drop it from the export. A close trimmed to
 * nothing is dropped; the trade's own funding and fees are still carried.
 */
function heldAmounts(t: Trade): { opens?: TaxOpen[]; closes?: TaxClose[] } {
  if (!t.fills?.length) return {};
  const evs = t.fills
    .filter((f) => f.qty > 0)
    .map((f) => ({ at: f.at || t.openedAt || t.closedAt || 0, kind: f.kind, price: f.price, qty: f.qty }))
    .sort((a, b) => a.at - b.at);
  let held = 0;
  const opens: TaxOpen[] = [];
  const closes: TaxClose[] = [];
  for (const e of evs) {
    if (e.kind === 'entry' || e.kind === 'add') {
      held += e.qty;
      opens.push({ qty: e.qty, price: e.price, at: e.at || t.openedAt || t.closedAt! });
    } else if (['take', 'cut', 'stop', 'target', 'hand'].includes(e.kind)) {
      if (held <= 0) continue;
      const q = Math.min(e.qty, held);
      held -= q;
      closes.push({ qty: q, price: e.price, at: e.at || t.closedAt! });
    }
  }
  return { opens: opens.length ? opens : undefined, closes: closes.length ? closes : undefined };
}

export function paperToTax(t: ClosedTrade): TaxTrade {
  // The training engine trades Binance's perpetuals (bins/server training:
  // SYMBOLS over `trades::stream_urls(Venue::BinancePerp)`), so the venue is
  // named, not guessed from the symbol's suffix.
  const venue = 'binance-perp';
  return {
    id: `paper:${t.id}`,
    source: 'paper',
    asset: t.symbol,
    venue,
    side: t.side,
    entry: t.entry,
    exit: t.exit,
    qty: t.qty,
    fees: t.fees,
    funding: t.funding,
    openedAt: t.openedAt,
    closedAt: t.closedAt,
  };
}

const cell = (v: string | number) => {
  const s = String(v);
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
};
const num = (v: number) => (Math.abs(v) < 0.005 ? '0.00' : v.toFixed(2));

export interface TaxExportOptions {
  year: number;
  method: TaxMethod;
  includePaper: boolean;
}

export function taxCsv(rows: TaxRow[], opts: TaxExportOptions): string {
  const lines: string[] = [];
  lines.push('# This is a data export, not tax advice. Rules differ by country.');
  lines.push(`# Tax year: ${opts.year}. Cost basis: ${opts.method === 'fifo' ? 'FIFO' : opts.method === 'lifo' ? 'LIFO' : 'average cost'}. Paper trades: ${opts.includePaper ? 'shown and marked paper' : 'excluded'}.`);
  lines.push('# funding is signed: positive received, negative paid. Dates are UTC. Journal trades carry no funding.');
  lines.push('asset,venue,side,source,date_opened,date_closed,quantity,proceeds,cost_basis,fees,funding,gain_loss,holding_days');
  for (const r of rows) {
    lines.push(
      [
        r.asset,
        r.venue,
        r.side,
        r.source,
        isoDay(r.openedAt),
        isoDay(r.closedAt),
        String(Number(r.quantity.toFixed(8))),
        num(r.proceeds),
        num(r.costBasis),
        num(r.fees),
        num(r.funding),
        num(r.gain),
        String(r.holdingDays),
      ]
        .map(cell)
        .join(','),
    );
  }
  return lines.join('\n') + '\n';
}

/** A printable HTML summary (open in a browser and print or save as PDF). */
export function taxSummaryHtml(rows: TaxRow[], opts: TaxExportOptions): string {
  const t = totalsOf(rows);
  const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
  const body = rows
    .map(
      (r) =>
        `<tr><td>${esc(r.asset)}</td><td>${esc(r.venue)}</td><td>${r.side}</td><td>${r.source}</td><td>${isoDay(r.openedAt)}</td><td>${isoDay(r.closedAt)}</td><td class="n">${Number(r.quantity.toFixed(8))}</td><td class="n">${num(r.proceeds)}</td><td class="n">${num(r.costBasis)}</td><td class="n">${num(r.fees)}</td><td class="n">${num(r.funding)}</td><td class="n">${num(r.gain)}</td><td class="n">${r.holdingDays}</td></tr>`,
    )
    .join('\n');
  const methodName = opts.method === 'fifo' ? 'FIFO' : opts.method === 'lifo' ? 'LIFO' : 'average cost';
  return `<!doctype html><html><head><meta charset="utf-8"><title>Clover Terminal tax export ${opts.year}</title>
<style>body{font:12px/1.5 -apple-system,Segoe UI,sans-serif;margin:24px;color:#111}h1{font-size:18px}p{max-width:72ch}table{border-collapse:collapse;width:100%;font-size:11px}th,td{border:1px solid #bbb;padding:4px 6px;text-align:left}.n{text-align:right;font-variant-numeric:tabular-nums}tfoot td{font-weight:600}@media print{body{margin:10mm}}</style></head><body>
<h1>Clover Terminal — closed trades, ${opts.year}</h1>
<p><b>This is a data export, not tax advice. Rules differ by country.</b> Cost basis: ${methodName}. Paper trades: ${opts.includePaper ? 'shown and marked paper' : 'excluded'}. Dates are UTC. Funding is signed: positive received, negative paid. Journal trades carry no funding.</p>
<table><thead><tr><th>Asset</th><th>Venue</th><th>Side</th><th>Source</th><th>Opened</th><th>Closed</th><th>Quantity</th><th>Proceeds</th><th>Cost basis</th><th>Fees</th><th>Funding</th><th>Gain/loss</th><th>Days</th></tr></thead>
<tbody>${body}</tbody>
<tfoot><tr><td colspan="6">Total (${rows.length} rows)</td><td class="n">${Number(t.quantity.toFixed(8))}</td><td class="n">${num(t.proceeds)}</td><td class="n">${num(t.costBasis)}</td><td class="n">${num(t.fees)}</td><td class="n">${num(t.funding)}</td><td class="n">${num(t.gain)}</td><td></td></tr></tfoot></table>
</body></html>`;
}
