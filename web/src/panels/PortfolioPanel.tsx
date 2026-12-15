/* MODIFIED by Clover Terminal: new file; read-only portfolio panel (feature 5). */
/**
 * Portfolio: every connected trading account's balances, open positions,
 * unrealized P&L and exposure by venue and by asset, in USD. Read-only; the
 * keys stay in the browser vault and the existing venue connections.
 */
import { createMemo, For, onMount, Show } from 'solid-js';
import { placeOf, start, trade } from '../trade/client';
import { usd } from '../trade/format';
import { formatDateTime } from '../lib/timezone';
import { tl, tlf } from '../lib/i18n';
import { summarize } from '../lib/portfolio';
import '../trade/trade.css';

export function PortfolioPanel() {
  onMount(() => start());
  const accounts = createMemo(() =>
    trade.accounts().map((ref) => {
      const place = placeOf(ref);
      return { ref, state: trade.states()[ref.id], link: trade.links()[place], down: trade.down()[place] };
    }),
  );
  const sum = createMemo(() => summarize(accounts()));
  const coinDecimals = (v: number) => (Math.abs(v) >= 1000 ? 2 : Math.abs(v) >= 1 ? 4 : 6);

  return (
    <div class="panelcol portfolio">
      <div class="toolbar">
        <span class="caps">{tl('Portfolio')}</span>
        <span class="spacer" />
        <Show when={sum().hasAccounts}>
          <span class="num dim" data-tip="What the connected accounts are worth together, USD">
            {tlf('Total {0}', usd(sum().total))}
            <Show when={sum().pnl !== 0}>
              {' · '}
              <span classList={{ bull: sum().pnl > 0, bear: sum().pnl < 0 }}>{tlf('Unrealized {0}', usd(sum().pnl, true))}</span>
            </Show>
          </span>
        </Show>
      </div>
      <div class="pf-body">
        <Show when={sum().hasAccounts} fallback={<p class="empty">{tl('No trading accounts yet. Add a Hyperliquid or Lighter account (watch-only needs no key) in Settings → Trading accounts.')}</p>}>
          <p class="dim pf-note">{tl('Read-only. Keys stay in this browser; nothing here places or changes an order.')}</p>
          <div class="pf-venues">
            <For each={sum().venues}>
              {(v) => (
                <div class="set-card pf-card">
                  <div class="pf-card-head">
                    <b>{v.label}</b>
                    <span class="spacer" />
                    <span classList={{ bull: v.status === 'connected', warn: v.status === 'connecting' || v.status === 'offline', dim: v.status === 'not connected' }}>
                      {tl(v.status === 'connected' ? 'Connected' : v.status === 'connecting' ? 'Connecting…' : v.status === 'offline' ? 'Offline' : 'Not connected')}
                      {v.reason ? ` · ${v.reason}` : ''}
                    </span>
                  </div>
                  <Show when={v.accounts > 0} fallback={<div class="dim">{tl('Not connected on this venue.')}</div>}>
                    <div class="pf-kv">
                      <span>{tl('Accounts')}</span>
                      <span class="num">{v.accounts}</span>
                      <span>{tl('Value')}</span>
                      <span class="num">{usd(v.value)}</span>
                      <span>{tl('Unrealized P&L')}</span>
                      <span class="num" classList={{ bull: v.pnl > 0, bear: v.pnl < 0 }}>{usd(v.pnl, true)}</span>
                      <span>{tl('Last updated')}</span>
                      <span class="num">{v.lastUpdated ? formatDateTime(v.lastUpdated) : '—'}</span>
                    </div>
                  </Show>
                </div>
              )}
            </For>
          </div>
          <p class="dim pf-note">{tl('Only Hyperliquid and Lighter accounts are supported. Other exchanges are market data only and cannot show balances or positions.')}</p>

          <Show when={sum().assets.length > 0}>
            <h3 class="set-sub">{tl('Exposure by asset')}</h3>
            <table class="jx-table num pf-table">
              <thead>
                <tr>
                  <th>{tl('Asset')}</th>
                  <th>{tl('Gross USD')}</th>
                  <th>{tl('Net USD')}</th>
                  <th>{tl('Unrealized P&L')}</th>
                </tr>
              </thead>
              <tbody>
                <For each={sum().assets}>
                  {(a) => (
                    <tr>
                      <td>{a.coin}</td>
                      <td>{usd(a.gross)}</td>
                      <td classList={{ bull: a.net > 0, bear: a.net < 0 }}>{usd(a.net, true)}</td>
                      <td classList={{ bull: a.pnl > 0, bear: a.pnl < 0 }}>{usd(a.pnl, true)}</td>
                    </tr>
                  )}
                </For>
              </tbody>
            </table>
          </Show>

          <Show when={sum().positions.length > 0} fallback={<p class="empty">{tl('No open positions.')}</p>}>
            <h3 class="set-sub">{tl('Open positions')}</h3>
            <table class="jx-table num pf-table">
              <thead>
                <tr>
                  <th>{tl('Account')}</th>
                  <th>{tl('Venue')}</th>
                  <th>{tl('Coin')}</th>
                  <th>{tl('Size')}</th>
                  <th>{tl('Entry')}</th>
                  <th>{tl('Value')}</th>
                  <th>{tl('Unrealized P&L')}</th>
                  <th>{tl('Funding')}</th>
                </tr>
              </thead>
              <tbody>
                <For each={sum().positions}>
                  {(p) => (
                    <tr>
                      <td>{p.label}</td>
                      <td>{p.venue}</td>
                      <td>{p.position.coin}</td>
                      <td classList={{ bull: p.position.size > 0, bear: p.position.size < 0 }}>
                        {p.position.size > 0 ? '+' : ''}
                        {p.position.size.toLocaleString('en-US', { maximumFractionDigits: coinDecimals(p.position.size) })}
                      </td>
                      <td>{p.position.entry.toLocaleString('en-US', { maximumFractionDigits: 8 })}</td>
                      <td>{usd(p.position.value)}</td>
                      <td classList={{ bull: p.position.pnl > 0, bear: p.position.pnl < 0 }}>{usd(p.position.pnl, true)}</td>
                      <td classList={{ bull: p.position.funding > 0, bear: p.position.funding < 0 }}>{usd(p.position.funding, true)}</td>
                    </tr>
                  )}
                </For>
              </tbody>
            </table>
          </Show>
          <Show when={sum().updatedAt}>
            {(at) => <p class="dim pf-note">{tlf('Last updated {0}', formatDateTime(at()))}</p>}
          </Show>
        </Show>
      </div>
    </div>
  );
}
