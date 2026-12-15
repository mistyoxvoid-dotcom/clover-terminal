/* MODIFIED by Clover Terminal: new file; tests for the tax export maths (feature 5). */
import { assert, assertEquals } from 'jsr:@std/assert@1';
import { journalToTax, rowsFor, taxCsv, taxSummaryHtml, totalsOf, yearRows, type TaxTrade } from './tax.ts';
import { pnl, type Trade } from '../journal/model.ts';

const d = (s: string) => Date.parse(`${s}T12:00:00Z`);
const close = (v: number, digits = 2) => Number(v.toFixed(digits));

// The test ledger (also worked by hand in HANDOFF.md).
const ledger: TaxTrade[] = [
  { id: 'T1', source: 'journal', asset: 'BTCUSDT', venue: 'binance-perp', side: 'long', entry: 40000, exit: 42000, qty: 1, fees: 100, funding: 0, openedAt: d('2025-12-20'), closedAt: d('2026-01-10') },
  { id: 'T2', source: 'journal', asset: 'BTCUSDT', venue: 'binance-perp', side: 'long', entry: 45000, exit: 40000, qty: 2, fees: 90, funding: 0, openedAt: d('2026-02-01'), closedAt: d('2026-03-01') },
  { id: 'T3', source: 'journal', asset: 'BTCUSDT', venue: 'binance-perp', side: 'long', entry: 50000, exit: 48000, qty: 3, fees: 150, funding: 0, openedAt: d('2026-04-01'), closedAt: d('2026-04-21'), closes: [{ qty: 1, price: 55000, at: d('2026-04-11') }, { qty: 2, price: 48000, at: d('2026-04-21') }] },
  { id: 'T4', source: 'journal', asset: 'ETHUSDT', venue: 'binance-perp', side: 'long', entry: 2000, exit: 2500, qty: 4, fees: 20, funding: 0, openedAt: d('2026-05-01'), closedAt: d('2026-05-15') },
  { id: 'T5', source: 'journal', asset: 'ETHUSDT', venue: 'binance-perp', side: 'short', entry: 3000, exit: 2500, qty: 2, fees: 15, funding: 0, openedAt: d('2026-06-01'), closedAt: d('2026-06-11') },
  { id: 'T6', source: 'journal', asset: 'BTCUSDT', venue: 'binance-perp', side: 'long', entry: 60000, exit: 61000, qty: 1, fees: 10, funding: 0, openedAt: d('2026-02-15'), closedAt: d('2026-03-10') },
  { id: 'T7', source: 'journal', asset: 'SOLUSDT', venue: 'binance-perp', side: 'long', entry: 100, exit: 120, qty: 10, fees: 5, funding: 0, openedAt: d('2026-08-01'), closedAt: d('2026-08-11') },
  { id: 'T8', source: 'journal', asset: 'ETHUSDT', venue: 'binance-perp', side: 'long', entry: 2200, exit: 2100, qty: 2, fees: 8, funding: 0, openedAt: d('2026-09-01'), closedAt: d('2026-09-21') },
];
const paper: TaxTrade = { id: 'P1', source: 'paper', asset: 'SOLUSDT', venue: 'binance-perp', side: 'long', entry: 50, exit: 60, qty: 5, fees: 1, funding: -2, openedAt: d('2026-10-01'), closedAt: d('2026-10-05') };

Deno.test('FIFO matches the hand calculation, row by row', () => {
  const rows = yearRows(rowsFor(ledger, 'fifo'), 2026);
  assertEquals(rows.length, 9);
  assertEquals(rows.map((r) => [r.asset, r.holdingDays, close(r.proceeds), close(r.costBasis), close(r.fees), close(r.gain)]), [
    ['BTCUSDT', 21, 42000, 40000, 100, 1900],
    ['BTCUSDT', 28, 80000, 90000, 90, -10090],
    ['BTCUSDT', 23, 61000, 60000, 10, 990],
    ['BTCUSDT', 10, 55000, 50000, 50, 4950],
    ['BTCUSDT', 20, 96000, 100000, 100, -4100],
    ['ETHUSDT', 14, 10000, 8000, 20, 1980],
    ['ETHUSDT', 10, 6000, 5000, 15, 985],
    ['SOLUSDT', 10, 1200, 1000, 5, 195],
    ['ETHUSDT', 20, 4200, 4400, 8, -208],
  ]);
  const t = totalsOf(rows);
  assertEquals([close(t.proceeds), close(t.costBasis), close(t.fees), close(t.gain)], [355400, 358400, 398, -3398]);
});

Deno.test('LIFO and average cost differ from FIFO but the year total is the same', () => {
  const fifo = totalsOf(yearRows(rowsFor(ledger, 'fifo'), 2026));
  const lifoRows = yearRows(rowsFor(ledger, 'lifo'), 2026);
  const avgRows = yearRows(rowsFor(ledger, 'average'), 2026);
  assertEquals(close(totalsOf(lifoRows).gain), close(fifo.gain));
  assertEquals(close(totalsOf(avgRows).gain), close(fifo.gain));
  // LIFO closes T2 (2 @ 40000, its 90 fee split 45 + 45) against T6's lot first, then T2's.
  const lifoOpen = lifoRows.filter((r) => r.closedAt === d('2026-03-01'));
  assertEquals(lifoOpen.map((r) => [close(r.costBasis), close(r.fees), close(r.gain)]), [[60000, 45, -20045], [45000, 45, -5045]]);
  assertEquals(lifoRows.find((r) => r.closedAt === d('2026-03-10'))!.gain, close(15990));
  // Average pools T2 + T6: 150000 / 3 = 50000 a unit; T2's 90 fee stays on its close.
  const avgOpen = avgRows.filter((r) => r.closedAt === d('2026-03-01'));
  assertEquals(avgOpen.map((r) => [close(r.costBasis), close(r.gain)]), [[100000, -20090]]);
  assertEquals(avgRows.find((r) => r.closedAt === d('2026-03-10'))!.gain, close(10990));
  // They are not all the same rows.
  assert(lifoRows[1]!.costBasis !== rowsFor(ledger, 'fifo')[1]!.costBasis);
});

Deno.test('year boundary: a 2025 open closed in 2026 is a 2026 row; an empty year has none', () => {
  const rows = rowsFor(ledger, 'fifo');
  assertEquals(yearRows(rows, 2026)[0]!.openedAt, d('2025-12-20'));
  assertEquals(yearRows(rows, 2025).length, 0);
  assertEquals(yearRows(rows, 2027).length, 0);
  const csv = taxCsv(yearRows(rows, 2027), { year: 2027, method: 'fifo', includePaper: false });
  assertEquals(csv.split('\n').filter((l) => !l.startsWith('#') && l.trim()).length, 1); // header only
  assert(csv.includes('not tax advice'));
});

Deno.test('paper trades are separate and marked; funding is carried', () => {
  const journalOnly = yearRows(rowsFor(ledger, 'fifo'), 2026);
  const withPaper = yearRows(rowsFor([...ledger, paper], 'fifo'), 2026);
  assertEquals(withPaper.length, journalOnly.length + 1);
  const row = withPaper.find((r) => r.source === 'paper')!;
  assertEquals([close(row.gain), row.funding], [47, -2]); // 300 - 250 - 1 + (-2) = 47
  const csv = taxCsv(withPaper, { year: 2026, method: 'fifo', includePaper: true });
  assert(csv.includes(',paper,'));
  assert(csv.includes('not tax advice'));
  const html = taxSummaryHtml(withPaper, { year: 2026, method: 'average', includePaper: true });
  assert(html.includes('not tax advice'));
  assert(html.includes('average cost'));
});

// A trade whose recorded closes exceed what it held (for example after its
// size was edited down): the journal's own book caps each out at what is
// held, so the export must weigh the same fills the same way, or closes
// vanish from the export while the journal still shows their gain.
const withFills = (over: Partial<Trade>): Trade => ({
  id: 9,
  drawingId: null,
  tracked: true,
  leverage: 1,
  market: 'binance-perp:BTCUSDT',
  side: 'long',
  timeframe: '1h',
  startAt: d('2026-01-01'),
  entry: 100,
  stop: 90,
  target: 120,
  risk: 10,
  qty: 1,
  status: 'closed',
  openedAt: d('2026-01-01'),
  closedAt: d('2026-01-04'),
  exit: 115,
  fees: 0,
  auto: false,
  strategy: '',
  notes: '',
  createdAt: d('2026-01-01'),
  updatedAt: d('2026-01-04'),
  legs: [],
  fills: [],
  ...over,
});

Deno.test('closes past what was held are trimmed in the journal and the export alike', () => {
  const t = withFills({
    fills: [
      { kind: 'entry', price: 100, qty: 1, at: d('2026-01-01') },
      { kind: 'take', price: 110, qty: 0.5, at: d('2026-01-02') },
      { kind: 'target', price: 120, qty: 2, at: d('2026-01-03') },
      { kind: 'hand', price: 115, qty: 0.5, at: d('2026-01-04') },
    ],
  });
  assertEquals(pnl(t), 15, 'half taken at 110 and half at 120; nothing more was held');
  const rows = rowsFor([journalToTax(t)!], 'fifo');
  assertEquals(rows.map((r) => [close(r.quantity), close(r.gain)]), [[0.5, 5], [0.5, 10]]);
  assertEquals(close(totalsOf(rows).gain), close(pnl(t)!));
});
