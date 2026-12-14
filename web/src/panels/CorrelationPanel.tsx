/* MODIFIED by Clover Terminal: new file; the correlation panel (audit
 * feature C). */
import { createEffect, createMemo, createSignal, For, on, onCleanup, Show } from 'solid-js';
import { correlationMatrix, corrColor, closesOf, LOOKBACKS, marketForSymbol, MAX_LOOKBACK, MAX_SYMBOLS, returnsOf, venueOf, type PriceBar } from '../lib/correlation';
import { errorText } from '../lib/api';
import { parseMarket, symbolOf } from '../lib/markets';
import { Segmented } from '../components/controls';
import { Icon } from '../lib/icons';
import { formatDateTime } from '../lib/timezone';
import { tl, tlf } from '../lib/i18n';
import { toast } from '../lib/toasts';
import type { CorrelationPanelState } from '../workspace/model';
import { patchPanel } from '../workspace/store';

const DEFAULT_SYMBOLS = ['binance-perp:BTCUSDT', 'binance-perp:ETHUSDT', 'binance-perp:SOLUSDT', 'binance-perp:XRPUSDT', 'binance-perp:DOGEUSDT'];
const MIN_SYMBOLS = 2;

type LoadState =
  | { phase: 'idle' }
  | { phase: 'loading'; done: number; total: number; current: string }
  | { phase: 'done'; bars: number; failed: string[]; at: number }
  | { phase: 'cancelled' };

const fmt = (v: number): string => (Number.isFinite(v) ? v.toFixed(2) : '–');
const short = (m: string): string => symbolOf(m);

export function CorrelationPanel(props: { panel: CorrelationPanelState }) {
  const p = props.panel;
  const [symbols, setSymbols] = createSignal<string[]>(p.symbols.length ? p.symbols : [...DEFAULT_SYMBOLS]);
  const [timeframe, setTimeframe] = createSignal<'1h' | '1d'>(p.timeframe === '1d' ? '1d' : '1h');
  const [lookback, setLookback] = createSignal<number>(LOOKBACKS.includes(p.lookback as never) ? p.lookback : 500);
  const [draft, setDraft] = createSignal('');
  const [state, setState] = createSignal<LoadState>({ phase: 'idle' });
  const [series, setSeries] = createSignal<(ReturnType<typeof returnsOf> | null)[]>([]);
  const [hover, setHover] = createSignal<{ i: number; j: number } | null>(null);
  const [sortBy, setSortBy] = createSignal(0);

  let runId = 0;
  let cancelled = false;

  const patch = (next: Partial<CorrelationPanelState>) => patchPanel(p.id, next as Record<string, unknown>);

  const matrix = createMemo(() => {
    const s = series();
    if (s.length !== symbols().length || symbols().length < MIN_SYMBOLS) return null as number[][] | null;
    const filled = s.map((x) => x ?? []);
    return correlationMatrix(filled, lookback());
  });

  const order = createMemo(() => {
    const m = matrix();
    const n = symbols().length;
    const idx = Array.from({ length: n }, (_, i) => i);
    if (!m || sortBy() < 0 || sortBy() >= n) return idx;
    const anchor = sortBy();
    return idx.sort((a, b) => {
      const va = m[anchor]![a]!;
      const vb = m[anchor]![b]!;
      const fa = Number.isFinite(va) ? va : -Infinity;
      const fb = Number.isFinite(vb) ? vb : -Infinity;
      return fb - fa;
    });
  });

  const update = (next: { symbols?: string[]; timeframe?: '1h' | '1d'; lookback?: number }) => {
    if (next.symbols) setSymbols(next.symbols);
    if (next.timeframe) setTimeframe(next.timeframe);
    if (next.lookback) setLookback(next.lookback);
    patch({
      ...(next.symbols ? { symbols: next.symbols } : {}),
      ...(next.timeframe ? { timeframe: next.timeframe } : {}),
      ...(next.lookback ? { lookback: next.lookback } : {}),
    });
    void run();
  };

  const addSymbol = () => {
    const venue = venueOf(symbols(), parseMarket(p.market)?.venue ?? 'binance-perp');
    const market = marketForSymbol(draft(), venue);
    if (!market) {
      toast({ tone: 'warn', title: tlf('{0} is not a market on {1}', draft().trim() || '—', venue) });
      return;
    }
    if (symbols().includes(market)) {
      toast({ tone: 'info', title: tlf('{0} is already here', short(market)) });
      setDraft('');
      return;
    }
    if (symbols().length >= MAX_SYMBOLS) {
      toast({ tone: 'warn', title: tlf('At most {0} symbols', MAX_SYMBOLS) });
      return;
    }
    setDraft('');
    update({ symbols: [...symbols(), market] });
  };

  const removeSymbol = (market: string) => {
    if (symbols().length <= MIN_SYMBOLS) {
      toast({ tone: 'warn', title: tl('A correlation needs at least two symbols') });
      return;
    }
    update({ symbols: symbols().filter((m) => m !== market) });
  };

  const setSymbolsFromText = (text: string) => {
    const venue = venueOf(symbols(), parseMarket(p.market)?.venue ?? 'binance-perp');
    const current = symbols();
    const fresh: string[] = [];
    const dup: string[] = [];
    const bad: string[] = [];
    for (const tok of text.split(/[\s,;]+/).filter(Boolean)) {
      const m = marketForSymbol(tok, venue);
      if (m) {
        if (current.includes(m) || fresh.includes(m)) dup.push(short(m));
        else fresh.push(m);
      } else bad.push(tok);
    }
    if (!fresh.length) {
      if (dup.length) toast({ tone: 'info', title: tl('Those symbols are already here') });
      else if (bad.length) toast({ tone: 'warn', title: tlf('{0} not a market here', bad.join(', ')) });
      setDraft('');
      return;
    }
    const room = MAX_SYMBOLS - current.length;
    const add = fresh.slice(0, Math.max(0, room));
    const skipped = fresh.slice(add.length);
    if (skipped.length) toast({ tone: 'warn', title: tlf('At most {0} symbols — {1} not added', MAX_SYMBOLS, skipped.map(short).join(', ')) });
    if (bad.length) toast({ tone: 'warn', title: tlf('{0} not a market here', bad.join(', ')) });
    if (dup.length) toast({ tone: 'info', title: tlf('{0} already here', [...new Set(dup)].join(', ')) });
    setDraft('');
    update({ symbols: [...current, ...add] });
  };

  const run = async () => {
    const id = ++runId;
    cancelled = false;
    const syms = symbols();
    const tf = timeframe();
    const bars = lookback();
    const total = syms.length;
    setState({ phase: 'loading', done: 0, total, current: syms[0] ?? '' });
    const loaded: (PriceBar[] | null)[] = new Array(total).fill(null);
    const failed: string[] = [];
    for (let k = 0; k < total; k++) {
      if (cancelled || id !== runId) return;
      const market = syms[k]!;
      setState({ phase: 'loading', done: k, total, current: market });
      try {
        loaded[k] = await closesOf(market, tf, bars, { get cancelled() { return cancelled || id !== runId; } });
      } catch (e) {
        failed.push(`${short(market)} (${errorText(e).slice(0, 60)})`);
        loaded[k] = null;
      }
      if (id !== runId) return;
      setState({ phase: 'loading', done: k + 1, total, current: market });
    }
    if (cancelled || id !== runId) return;
    const rets = loaded.map((b) => (b && b.length >= 2 ? returnsOf(b) : null));
    setSeries(rets);
    setState({ phase: 'done', bars, failed, at: Date.now() });
  };

  const cancel = () => {
    cancelled = true;
    runId++;
    setState({ phase: 'cancelled' });
  };

  createEffect(on([symbols, timeframe, lookback], () => { void run(); }, { defer: false }));

  onCleanup(() => {
    cancelled = true;
    runId++;
  });

  const st = () => state();
  const busy = () => st().phase === 'loading';
  const hoverText = createMemo(() => {
    const h = hover();
    const m = matrix();
    if (!h || !m) return '';
    const a = symbols()[h.i];
    const b = symbols()[h.j];
    const v = m[h.i]![h.j]!;
    return `${short(a ?? '')} × ${short(b ?? '')}  ${fmt(v)}`;
  });

  return (
    <div class="corr">
      <header class="corr-bar">
        <span class="title caps">
          <Icon name="ice" size={13} /> {tl('Correlation')}
        </span>
        <span class="spacer" />
        <Segmented items={[{ id: '1h', label: '1h' }, { id: '1d', label: '1d' }]} value={timeframe()} onChange={(v) => update({ timeframe: v === '1d' ? '1d' : '1h' })} />
        <Segmented items={LOOKBACKS.map((n) => ({ id: String(n), label: String(n) }))} value={String(lookback())} onChange={(v) => update({ lookback: Number(v) })} />
      </header>

      <div class="corr-symbols">
        <For each={symbols()}>
          {(m) => (
            <span class="corr-chip" title={m}>
              {short(m)}
              <button class="corr-x" aria-label={tlf('Remove {0}', short(m))} onClick={() => removeSymbol(m)}>
                ×
              </button>
            </span>
          )}
        </For>
        <input
          class="dinput corr-add"
          placeholder={tl('Add symbol — BTC, BTCUSDT…')}
          aria-label={tl('Add symbol')}
          value={draft()}
          onInput={(e) => setDraft(e.currentTarget.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              e.preventDefault();
              /* MODIFIED by Clover Terminal: Enter on a pasted list adds every symbol, as a paste does; one symbol goes through addSymbol. */
              if (/[\s,;]/.test(draft().trim())) setSymbolsFromText(draft());
              else addSymbol();
            }
          }}
          onPaste={(e) => {
            /* MODIFIED by Clover Terminal: a paste of several symbols appends them at once. */
            const pasted = e.clipboardData?.getData('text') ?? '';
            if (/[\s,;]/.test(pasted.trim()) && pasted.trim().split(/[\s,;]+/).filter(Boolean).length > 1) {
              e.preventDefault();
              setSymbolsFromText(pasted);
            }
          }}
          onChange={(e) => {
            const v = e.currentTarget.value;
            if (v && /[\s,;]/.test(v.trim())) setSymbolsFromText(v);
          }}
        />
        <span class="dim corr-count">{tlf('{0} of {1} symbols', symbols().length, MAX_SYMBOLS)}</span>
      </div>

      <Show when={st().phase === 'loading'}>
        <div class="corr-progress" role="status">
          <span>
            {tlf('Loading {0} — {1} of {2}', short((st() as Extract<LoadState, { phase: 'loading' }>).current || ''), (st() as Extract<LoadState, { phase: 'loading' }>).done, (st() as Extract<LoadState, { phase: 'loading' }>).total)}
          </span>
          <progress value={(st() as Extract<LoadState, { phase: 'loading' }>).done} max={(st() as Extract<LoadState, { phase: 'loading' }>).total} />
          <button class="dbtn" onClick={cancel}>
            {tl('Cancel')}
          </button>
        </div>
      </Show>

      <Show when={st().phase === 'cancelled'}>
        <p class="corr-note">{tl('Loading stopped. The grid below is from the last finished run.')}</p>
      </Show>

      <Show when={st().phase === 'done' && (st() as Extract<LoadState, { phase: 'done' }>).failed.length > 0}>
        <p class="corr-note corr-warn">
          {tlf('Could not load: {0}', (st() as Extract<LoadState, { phase: 'done' }>).failed.join('; '))}
        </p>
      </Show>

      <div class="corr-gridwrap">
        <Show
          when={matrix()}
          fallback={<p class="corr-empty">{busy() ? tl('Loading candles…') : tl('Nothing to correlate yet — add at least two symbols.')}</p>}
        >
          {(m) => (
            <table class="corr-grid" aria-label={tl('Correlation matrix')}>
              <thead>
                <tr>
                  <th class="corr-corner" title={tlf('Pearson correlation of {0} returns, last {1} shared bars', timeframe(), lookback())}>
                    {hoverText() || `${timeframe()} · ${lookback()}`}
                  </th>
                  <For each={order()}>
                    {(j) => (
                      <th
                        classList={{ 'corr-sort': sortBy() === j }}
                        title={tlf('Sort by correlation with {0}', short(symbols()[j] ?? ''))}
                        onClick={() => setSortBy(sortBy() === j ? -1 : j)}
                      >
                        {short(symbols()[j] ?? '')}
                      </th>
                    )}
                  </For>
                </tr>
              </thead>
              <tbody>
                <For each={order()}>
                  {(i) => (
                    <tr>
                      <th
                        classList={{ 'corr-sort': sortBy() === i }}
                        title={tlf('Sort by correlation with {0}', short(symbols()[i] ?? ''))}
                        onClick={() => setSortBy(sortBy() === i ? -1 : i)}
                      >
                        {short(symbols()[i] ?? '')}
                      </th>
                      <For each={order()}>
                        {(j) => {
                          const v = m()[i]![j]!;
                          return (
                            <td
                              class="corr-cell"
                              style={{ background: corrColor(v) }}
                              title={`${short(symbols()[i] ?? '')} × ${short(symbols()[j] ?? '')}: ${fmt(v)}`}
                              onMouseEnter={() => setHover({ i, j })}
                            >
                              {fmt(v)}
                            </td>
                          );
                        }}
                      </For>
                    </tr>
                  )}
                </For>
              </tbody>
            </table>
          )}
        </Show>
      </div>

      <Show when={st().phase === 'done'}>
        <footer class="corr-foot dim">
          {tlf(
            'Pearson of {0} returns over the last {1} shared {2} bars. Updated {3}.',
            timeframe(),
            lookback(),
            timeframe(),
            formatDateTime((st() as Extract<LoadState, { phase: 'done' }>).at),
          )}{' '}
          {tlf('Shared bars per pair vary: a dash is under 20 bars or flat.')}
        </footer>
      </Show>
    </div>
  );
}

