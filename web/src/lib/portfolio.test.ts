/* MODIFIED by Clover Terminal: new file; tests for the portfolio summary (feature 5). */
import { assertEquals } from 'jsr:@std/assert@1';
import { summarize, type PortfolioAccount } from './portfolio.ts';
import type { AccountRef, AccountState } from '../trade/protocol.ts';

const ref = (id: string, venue: 'hyperliquid' | 'lighter', network: 'mainnet' | 'testnet'): AccountRef => ({
  id,
  venue,
  network,
  owner: '0xabc',
  label: id,
  mode: 'watch',
  agent: null,
  validUntil: 0,
  created: 0,
});

const position = (coin: string, size: number, value: number, pnl: number, funding = 0) => ({
  coin, size, entry: 100, value, pnl, roe: 0, liquidation: null, leverage: 2, cross: false, margin: 0, funding,
});

const state = (at: number, value: number, positions: ReturnType<typeof position>[]): AccountState => ({
  value,
  marginUsed: 0,
  notional: 0,
  withdrawable: value,
  positions,
  orders: [],
  fills: [],
  assetData: {},
  at,
});

Deno.test('portfolio sums balances, open positions and exposure by venue and asset', () => {
  const accounts: PortfolioAccount[] = [
    { ref: ref('a', 'hyperliquid', 'mainnet'), link: 'open', state: state(1000, 5000, [position('BTC', 0.1, 4000, 150, -2), position('ETH', -1, 2000, -50)]) },
    { ref: ref('b', 'hyperliquid', 'mainnet'), link: 'open', state: state(2000, 1000, [position('BTC', -0.05, 2000, 25)]) },
    { ref: ref('c', 'lighter', 'testnet'), link: 'connecting' },
    { ref: ref('d', 'lighter', 'mainnet'), link: 'closed', down: 'connection refused' },
  ];
  const s = summarize(accounts);
  assertEquals(s.total, 6000);
  assertEquals(s.pnl, 125);
  assertEquals(s.updatedAt, 2000);
  assertEquals(s.venues.map((v) => [v.venue, v.status, v.accounts, v.value]), [
    ['hyperliquid', 'connected', 2, 6000],
    ['lighter', 'connecting', 2, 0],
  ]);
  assertEquals(s.venues[1]!.reason, 'connection refused');
  const btc = s.assets.find((a) => a.coin === 'BTC')!;
  assertEquals([btc.gross, btc.net, btc.pnl], [6000, 2000, 175]);
  const eth = s.assets.find((a) => a.coin === 'ETH')!;
  assertEquals([eth.gross, eth.net, eth.pnl], [2000, -2000, -50]);
  assertEquals(s.positions.length, 3);
});

Deno.test('no accounts and accounts without state are handled cleanly', () => {
  assertEquals(summarize([]).hasAccounts, false);
  const s = summarize([{ ref: ref('x', 'lighter', 'testnet'), link: 'connecting' }]);
  assertEquals(s.total, 0);
  assertEquals(s.venues[1]!.status, 'connecting');
  assertEquals(s.positions.length, 0);
});
