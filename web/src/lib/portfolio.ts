/* MODIFIED by Clover Terminal: new file; read-only portfolio aggregation (feature 5). */
/**
 * Portfolio maths over the trading accounts the browser already follows.
 * Pure, no network: balances, open positions, unrealized P&L and exposure by
 * venue and asset, in USD. Only Hyperliquid and Lighter have account
 * connections; other venues are market data only.
 */
import type { AccountRef, AccountState, Position, Venue } from '../trade/protocol';

export const PORTFOLIO_VENUES: readonly Venue[] = ['hyperliquid', 'lighter'];
export const VENUE_LABEL: Record<Venue, string> = { hyperliquid: 'Hyperliquid', lighter: 'Lighter' };

export interface PortfolioAccount {
  ref: AccountRef;
  state?: AccountState;
  link?: string;
  down?: string;
}

export interface VenueRow {
  venue: Venue;
  label: string;
  accounts: number;
  status: 'connected' | 'connecting' | 'offline' | 'not connected';
  reason?: string;
  value: number;
  pnl: number;
  lastUpdated: number | null;
}

export interface AssetRow {
  coin: string;
  gross: number;
  net: number;
  pnl: number;
}

export interface OpenPosition {
  accountId: string;
  label: string;
  venue: Venue;
  position: Position;
}

export interface PortfolioSummary {
  total: number;
  pnl: number;
  venues: VenueRow[];
  assets: AssetRow[];
  positions: OpenPosition[];
  updatedAt: number | null;
  hasAccounts: boolean;
}

export function summarize(accounts: PortfolioAccount[]): PortfolioSummary {
  const venues: VenueRow[] = PORTFOLIO_VENUES.map((venue) => {
    const mine = accounts.filter((a) => a.ref.venue === venue);
    let value = 0;
    let pnl = 0;
    let lastUpdated: number | null = null;
    let open = 0;
    let connecting = 0;
    let offlineReason: string | undefined;
    for (const a of mine) {
      const place = `${a.ref.venue}:${a.ref.network}`;
      if (a.link === 'open' || a.state) open += 1;
      else if (a.link === 'connecting') connecting += 1;
      if (a.down) offlineReason = a.down;
      if (a.state) {
        value += a.state.value;
        for (const p of a.state.positions) if (p.size !== 0) pnl += p.pnl;
        lastUpdated = lastUpdated === null ? a.state.at : Math.max(lastUpdated, a.state.at);
      }
      void place;
    }
    const status: VenueRow['status'] =
      mine.length === 0 ? 'not connected' : open > 0 ? 'connected' : connecting > 0 ? 'connecting' : 'offline';
    return { venue, label: VENUE_LABEL[venue], accounts: mine.length, status, reason: offlineReason, value, pnl, lastUpdated };
  });

  const positions: OpenPosition[] = [];
  const byAsset = new Map<string, AssetRow>();
  let total = 0;
  let pnl = 0;
  let updatedAt: number | null = null;
  for (const a of accounts) {
    const s = a.state;
    if (!s) continue;
    total += s.value;
    updatedAt = updatedAt === null ? s.at : Math.max(updatedAt, s.at);
    for (const p of s.positions) {
      if (p.size === 0) continue;
      positions.push({ accountId: a.ref.id, label: a.ref.label, venue: a.ref.venue, position: p });
      pnl += p.pnl;
      const value = Math.abs(p.value);
      const signed = p.size > 0 ? value : -value;
      const row = byAsset.get(p.coin) ?? { coin: p.coin, gross: 0, net: 0, pnl: 0 };
      row.gross += value;
      row.net += signed;
      row.pnl += p.pnl;
      byAsset.set(p.coin, row);
    }
  }
  const assets = [...byAsset.values()].sort((a, b) => b.gross - a.gross || a.coin.localeCompare(b.coin));
  positions.sort((a, b) => Math.abs(b.position.value) - Math.abs(a.position.value) || a.position.coin.localeCompare(b.position.coin));
  return { total, pnl, venues, assets, positions, updatedAt, hasAccounts: accounts.length > 0 };
}
