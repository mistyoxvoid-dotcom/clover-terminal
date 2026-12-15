/**
 * A position's legs as its drawing keeps them: `legs` in its style, each a
 * kind, a price and a percent of the size its entry buys — `t,0.18,50|c,…|a,…`
 * for a partial take profit, a partial cut loss and an added entry. The chart
 * engine draws them (crates/render, `paint_position`) and the server fills
 * them as price reaches them (bins/server journal, `legs_of`); both read the
 * same string and keep only the legs a position's prices allow.
 */
import type { LegKind } from './model';

export interface DrawnLeg {
  kind: LegKind;
  price: number;
  /** Of the entry's size: 50 is half of it. */
  percent: number;
}

const CODE: Record<LegKind, string> = { take: 't', cut: 'c', add: 'a' };
const KIND: Record<string, LegKind> = { t: 'take', c: 'cut', a: 'add' };
export const MAX_LEGS = 12;

export function parseLegs(raw: unknown): DrawnLeg[] {
  if (typeof raw !== 'string' || raw === '') return [];
  return raw
    .split('|')
    .map((part) => {
      const [k, p, pct] = part.split(',').map((f) => f.trim());
      return { kind: KIND[k ?? ''], price: Number(p), percent: Number(pct) };
    })
    .filter((l): l is DrawnLeg => l.kind !== undefined && Number.isFinite(l.price) && l.percent > 0 && l.percent <= 1000)
    .slice(0, MAX_LEGS);
}

export const serializeLegs = (legs: readonly DrawnLeg[]): string => legs.map((l) => `${CODE[l.kind]},${l.price},${l.percent}`).join('|');

const between = (p: number, a: number, b: number) => p > Math.min(a, b) && p < Math.max(a, b);

/** Whether the position's prices allow the leg: a take between the entry and the target, a cut
 *  between the entry and the stop, an add anywhere between the stop and the target but the entry. */
export function fits(l: DrawnLeg, entry: number, stop: number, target: number): boolean {
  if (l.kind === 'take') return between(l.price, entry, target);
  if (l.kind === 'cut') return between(l.price, entry, stop);
  return between(l.price, stop, target) && l.price !== entry;
}

/** What `qty` coins make running from the entry to `end`, the legs on the way filled, against
 *  their average entry. Legs fill in price order and an out takes no more than is held at
 *  that moment — as the server fills them (bins/server journal, `Book::take`) — so a take
 *  asking 150% before an add fills takes only what was held then, not a share of the whole
 *  run. `dir` is 1 for a long, -1 for a short. */
export function runTo(entry: number, end: number, qty: number, legs: readonly DrawnLeg[], dir: number): number {
  let bought = qty;
  let cost = entry * qty;
  let sold = 0;
  let proceeds = 0;
  const onTheWay = legs
    .filter((l) => (l.price - entry) * (end - entry) > 0)
    .sort((a, b) => Math.abs(a.price - entry) - Math.abs(b.price - entry));
  for (const l of onTheWay) {
    const q = (l.percent / 100) * qty;
    if (l.kind === 'add') {
      bought += q;
      cost += l.price * q;
    } else {
      const taken = Math.min(q, Math.max(0, bought - sold));
      sold += taken;
      proceeds += l.price * taken;
    }
  }
  proceeds += end * (bought - sold);
  return (proceeds - cost) * dir;
}

/** The average entry once every add has filled. */
export function fullEntry(entry: number, qty: number, legs: readonly DrawnLeg[]): number {
  const adds = legs.filter((l) => l.kind === 'add');
  const bought = qty + adds.reduce((s, l) => s + (l.percent / 100) * qty, 0);
  return bought > 0 ? (entry * qty + adds.reduce((s, l) => s + l.price * (l.percent / 100) * qty, 0)) / bought : entry;
}

// ---------------------------------------------------------------- size

/** What a margin holds at its leverage, in coins, at this entry. */
export const coinsFor = (margin: number, entry: number, leverage: number): number => (entry > 0 ? (margin * leverage) / entry : 0);

/** The margin those coins take. */
export const marginFor = (coins: number, entry: number, leverage: number): number => (leverage > 0 ? (coins * entry) / leverage : 0);

/** What a position loses for each coin of its entry's size at the stop, the legs on the way filled. */
export const lossPerCoin = (entry: number, stop: number, legs: readonly DrawnLeg[], dir: number): number => -runTo(entry, stop, 1, legs, dir);

export interface Figures {
  /** What it loses at the stop, and makes at the target, the legs on the way filled. */
  loss: number;
  gain: number;
  rr: number;
  /** What it is worth at its entry. */
  value: number;
}

export function figures(entry: number, stop: number, target: number, coins: number, legs: readonly DrawnLeg[], dir: number): Figures {
  // The reward over the risk the legs make: at a cut the risk is smaller, at an
  // add larger, than the bare stop distance says, and the gain is what running
  // to the target with them filled makes — so gain over loss, not the distances.
  const loss = Math.max(0, -runTo(entry, stop, coins, legs, dir));
  const gain = Math.max(0, runTo(entry, target, coins, legs, dir));
  return { loss, gain, rr: loss > 0 ? gain / loss : 0, value: coins * entry };
}

/** Money as a field shows it: cents, or a few figures below a dollar. */
export const cents = (v: number): number => (Math.abs(v) >= 1 ? Number(v.toFixed(2)) : Number(v.toPrecision(4)));

/** Coins as a field shows them. */
export const figuresOf = (q: number): number => Number(q.toPrecision(6));
