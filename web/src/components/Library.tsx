/* MODIFIED by Clover Terminal: new file; the script/drawing library (audit feature B). */
/**
 * The library: the reader's Frost Scripts and the drawings of the focused
 * chart, in one simple view — name, tags, search, load, delete, export.
 * Scripts open in the editor (a saved one by id, an imported one as a seed
 * the editor shows without saving or running it); drawings load onto the
 * focused chart by creating new ones on the server, never overwriting.
 * Export writes a file from the explicit field list in lib/library, checked
 * against the deny-list first; import validates the same way and refuses a
 * file that carries a secret-shaped field.
 */
import { createMemo, createSignal, For, onCleanup, onMount, Show } from 'solid-js';
import { api, errorText, type ChartKind, type Drawing } from '../lib/api';
import {
  assertExportable, cleanTags, drawingFileOf, drawingTagKey, fileKindOf, readDrawingFile, readScriptFile,
  readTags, scriptFileOf, scriptTagKey, writeTags, MAX_FILE_BYTES, type CheckedDrawing, type TagMap,
} from '../lib/library';
import { deleteFormula, formulas, loadFormulas, setEditing } from '../lib/formulas';
import { tl, tlf } from '../lib/i18n';
import { Icon } from '../lib/icons';
import { toast } from '../lib/toasts';
import { formatDateTime } from '../lib/timezone';
import { setDrawingsChanged } from '../app/ui';
import { doc, focusedPanel, marketOf, timeframeOf } from '../workspace/store';

const slug = (name: string): string => name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'drawing';

function download(file: unknown, name: string): void {
  const blob = new Blob([JSON.stringify(file, null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1_000);
}

type Entry =
  | { kind: 'script'; id: string; name: string; about: string; updated: number; tags: string[] }
  | { kind: 'drawing'; drawing: Drawing; name: string; tags: string[] };

export function Library(props: { onClose(): void }) {
  const [query, setQuery] = createSignal('');
  const [tags, setTags] = createSignal<TagMap>(readTags());
  const [drawings, setDrawings] = createSignal<Drawing[]>([]);
  const [loading, setLoading] = createSignal(true);
  const [editingTags, setEditingTags] = createSignal<string | null>(null);
  const [pending, setPending] = createSignal<{ file: CheckedDrawing; name: string } | null>(null);

  const chart = () => {
    const p = focusedPanel();
    return p?.type === 'chart' ? p : Object.values(doc.panels).find((x) => x.type === 'chart') ?? null;
  };
  const market = () => {
    const c = chart();
    return c ? marketOf(c) : null;
  };
  const timeframe = () => {
    const c = chart();
    return c ? timeframeOf(c) : '1h';
  };
  const chartKind = (): ChartKind => {
    const c = chart();
    return c?.type === 'chart' && c.tpo ? 'tpo' : 'candles';
  };

  let alive = true;
  onCleanup(() => (alive = false));
  const loadDrawings = async () => {
    const m = market();
    if (!m) {
      setLoading(false);
      return;
    }
    try {
      const r = await api.drawings(m, timeframe(), chartKind());
      if (alive) setDrawings(r.drawings);
    } catch {
      // The chart's own rail says why; here the list simply stays as it was.
    } finally {
      if (alive) setLoading(false);
    }
  };
  onMount(() => {
    void loadFormulas().then(() => alive && setLoading(false));
    void loadDrawings();
  });

  const drawingName = (d: Drawing): string => d.label?.trim() || `${d.kind} · ${formatDateTime(d.createdAt).slice(0, 16)}`;

  const entries = createMemo<Entry[]>(() => {
    const q = query().trim().toLowerCase();
    const t = tags();
    const matches = (name: string, tagList: string[]) =>
      !q || name.toLowerCase().includes(q) || tagList.some((x) => x.toLowerCase().includes(q));
    const mine: Entry[] = formulas()
      .map((f) => ({ kind: 'script' as const, id: f.id, name: f.name, about: f.about ?? '', updated: f.updated, tags: t[scriptTagKey(f.id)] ?? [] }))
      .filter((e) => matches(e.name, e.tags))
      .sort((a, b) => b.updated - a.updated);
    const drawn: Entry[] = drawings()
      .map((d) => ({ kind: 'drawing' as const, drawing: d, name: drawingName(d), tags: t[drawingTagKey(d.id)] ?? [] }))
      .filter((e) => matches(e.name, e.tags))
      .sort((a, b) => b.drawing.createdAt - a.drawing.createdAt);
    return [...mine, ...drawn];
  });

  const setEntryTags = (key: string, raw: string) => {
    const next = { ...tags(), [key]: cleanTags(raw.split(',').map((s) => s.trim()).filter(Boolean)) };
    setTags(next);
    writeTags(next);
  };

  const openScript = (id: string) => {
    props.onClose();
    setEditing({ id });
  };

  const exportScript = (id: string) => {
    const f = formulas().find((x) => x.id === id);
    if (!f) return;
    try {
      const file = scriptFileOf(f, tags()[scriptTagKey(id)] ?? []);
      assertExportable(file);
      download(file, `clover-script-${slug(f.name)}.json`);
      toast({ tone: 'info', title: tlf('Exported {0}', f.name) });
    } catch (e) {
      toast({ tone: 'warn', title: 'Not exported', body: errorText(e) });
    }
  };

  const exportDrawing = (d: Drawing) => {
    try {
      const file = drawingFileOf(d, tags()[drawingTagKey(d.id)] ?? []);
      assertExportable(file);
      download(file, `clover-drawing-${slug(d.label?.trim() || d.kind)}.json`);
      toast({ tone: 'info', title: tlf('Exported {0}', drawingName(d)) });
    } catch (e) {
      toast({ tone: 'warn', title: 'Not exported', body: errorText(e) });
    }
  };

  const deleteEntry = async (e: Entry) => {
    if (e.kind === 'script') {
      if (!window.confirm(tlf('Delete {0}? It comes off every chart.', e.name))) return;
      try {
        await deleteFormula(e.id);
      } catch (err) {
        toast({ tone: 'warn', title: tlf('{0} not deleted', e.name), body: errorText(err) });
      }
      return;
    }
    const d = e.drawing;
    if (!window.confirm(tlf('Delete {0}?', e.name))) return;
    try {
      await api.deleteDrawing(d.id);
      setDrawings((xs) => xs.filter((x) => x.id !== d.id));
      setDrawingsChanged({ market: d.market, chart: chartKind(), gone: d.id });
    } catch (err) {
      toast({ tone: 'warn', title: tlf('{0} not deleted', e.name), body: errorText(err) });
    }
  };

  const loadDrawing = (d: Drawing) => {
    props.onClose();
    toast({ tone: 'info', title: tlf('{0} is on the {1} chart', drawingName(d), d.market.split(':').pop() ?? d.market), body: tl('It is on every timeframe of that market, where it was drawn.') });
  };

  let picker!: HTMLInputElement;

  const importFile = (file: File | undefined) => {
    if (!file) return;
    if (file.size > MAX_FILE_BYTES) {
      toast({ tone: 'warn', title: tlf('{0} is too large to open', file.name), body: tlf('A library file is at most {0} bytes.', MAX_FILE_BYTES) });
      return;
    }
    void file
      .text()
      .then((text) => {
        let raw: unknown = null;
        try {
          raw = JSON.parse(text);
        } catch {
          raw = null;
        }
        const kind = fileKindOf(raw);
        if (kind === 'frost-script') {
          const r = readScriptFile(raw);
          if (!r.ok) {
            toast({ tone: 'warn', title: tlf('{0} not opened', file.name), body: r.reason });
            return;
          }
          props.onClose();
          setEditing({ seed: { name: r.value.name, source: r.value.source } });
          toast({
            tone: 'info',
            title: tlf('{0} opened in the editor', r.value.name),
            body: tl('Read it first: nothing is saved or run until you save it yourself.'),
          });
          return;
        }
        if (kind === 'drawing') {
          const r = readDrawingFile(raw);
          if (!r.ok) {
            toast({ tone: 'warn', title: tlf('{0} not opened', file.name), body: r.reason });
            return;
          }
          setPending({ file: r.value, name: file.name });
          return;
        }
        toast({ tone: 'warn', title: tlf('{0} is not a clover library file', file.name), body: tl('Export one from the Library to see what a library file holds.') });
      })
      .catch(() => toast({ tone: 'warn', title: tlf('{0} not opened', file.name), body: tl('The file could not be read.') }));
  };

  /** Create the pending drawing new, on the focused chart's market; never over an existing drawing. */
  const placeDrawing = async () => {
    const p = pending();
    if (!p) return;
    const m = market();
    if (!m) {
      toast({ tone: 'warn', title: tl('No chart to draw on'), body: tl('Open a chart first, then import the drawing onto it.') });
      return;
    }
    setPending(null);
    try {
      const made = await api.createDrawing(m, timeframe(), chartKind(), {
        kind: p.file.kind,
        points: p.file.points,
        label: p.file.label,
        style: p.file.style,
      });
      const where = p.file.market || m;
      const keptTags = cleanTags(p.file.tags);
      if (keptTags.length) {
        const next = { ...tags(), [drawingTagKey(made.drawing.id)]: keptTags };
        setTags(next);
        writeTags(next);
      }
      setDrawingsChanged({ market: m, chart: chartKind(), saved: made.drawing });
      toast({
        tone: 'info',
        title: tlf('Drawing added to {0}', m.split(':').pop() ?? m),
        body: where === m ? tl('A new drawing, beside the ones already there.') : tlf('It was exported from {0}; it now stands on this chart beside the ones already there.', where),
      });
      props.onClose();
    } catch (e) {
      toast({ tone: 'warn', title: tl('Drawing not added'), body: errorText(e) });
    }
  };

  const onKey = (e: KeyboardEvent) => {
    if (e.key === 'Escape') props.onClose();
  };

  return (
    <div class="backdrop" onPointerDown={props.onClose}>
      <div class="dialog lib" tabIndex={-1} onPointerDown={(e) => e.stopPropagation()} onKeyDown={onKey} autofocus>
        <header>
          <span class="title caps">
            <Icon name="ice" size={13} /> {tl('Library')}
          </span>
          <span class="spacer" />
          <input
            class="q lib-search"
            placeholder={tl('Search name or tag…')}
            aria-label={tl('Search')}
            value={query()}
            onInput={(e) => setQuery(e.currentTarget.value)}
          />
          <button class="x" onClick={props.onClose}>
            {tl('esc ✕')}
          </button>
        </header>
        <div class="lib-body">
          <Show when={!market()}>
            <p class="lib-note">{tl('Open a chart to see its drawings here. Your scripts are below either way.')}</p>
          </Show>
          <For
            each={entries()}
            fallback={<p class="lib-empty">{loading() ? tl('Loading…') : query() ? tl('Nothing matches.') : tl('Nothing here yet: scripts you save and drawings on this chart appear here.')}</p>}
          >
            {(e) => {
              const key = () => (e.kind === 'script' ? scriptTagKey(e.id) : drawingTagKey(e.drawing.id));
              const line = () =>
                'tags' in e && e.tags.length ? e.tags.join(', ') : '';
              return (
                <div class="lib-row">
                  <div class="lib-main">
                    <span class="lib-name">{e.name}</span>
                    <span class="lib-note">
                      {e.kind === 'script'
                        ? `${tl('Frost Script')} · ${formatDateTime(e.updated).slice(0, 16)}`
                        : `${e.drawing.kind} · ${e.drawing.market.split(':').pop() ?? e.drawing.market} · ${formatDateTime(e.drawing.createdAt).slice(0, 16)}`}
                    </span>
                    <Show when={line()}>
                      <span class="lib-tags">{line()}</span>
                    </Show>
                    <Show when={editingTags() === key()}>
                      <input
                        class="dinput lib-taginput"
                        value={(tags()[key()] ?? []).join(', ')}
                        placeholder={tl('Tags, separated by commas')}
                        aria-label={tl('Tags')}
                        onChange={(ev) => {
                          setEntryTags(key(), ev.currentTarget.value);
                          setEditingTags(null);
                        }}
                        onKeyDown={(ev) => {
                          if (ev.key === 'Enter') {
                            setEntryTags(key(), ev.currentTarget.value);
                            setEditingTags(null);
                          }
                        }}
                      />
                    </Show>
                  </div>
                  <div class="lib-actions">
                    <button
                      class="dbtn"
                      data-tip={tl('Add or change tags')}
                      onClick={() => setEditingTags(editingTags() === key() ? null : key())}
                    >
                      {tl('Tags')}
                    </button>
                    {e.kind === 'script' ? (
                      <>
                        <button class="dbtn" onClick={() => openScript(e.id)}>
                          {tl('Open')}
                        </button>
                        <button class="dbtn" onClick={() => exportScript(e.id)}>
                          {tl('Export')}
                        </button>
                      </>
                    ) : (
                      <>
                        <button class="dbtn" onClick={() => loadDrawing(e.drawing)}>
                          {tl('Show')}
                        </button>
                        <button class="dbtn" onClick={() => exportDrawing(e.drawing)}>
                          {tl('Export')}
                        </button>
                      </>
                    )}
                    <button class="dbtn danger" onClick={() => void deleteEntry(e)}>
                      {tl('Delete')}
                    </button>
                  </div>
                </div>
              );
            }}
          </For>
        </div>
        <Show when={pending()}>
          {(p) => (
            <div class="lib-confirm" role="dialog" aria-label={tl('Import drawing')}>
              <b>{tlf('Add this drawing?')}</b>{' '}
              <span>
                {tlf('{0} anchors, from {1} {2}. It is added new to {3} {4} — nothing already drawn is changed.', p().file.points.length, p().file.market || '?', p().file.timeframe || '?', market()?.split(':').pop() ?? '?', timeframe())}
              </span>{' '}
              <button class="dbtn primary" onClick={() => void placeDrawing()}>
                {tl('Add drawing')}
              </button>{' '}
              <button class="dbtn" onClick={() => setPending(null)}>
                {tl('Cancel')}
              </button>
            </div>
          )}
        </Show>
        <footer>
          <button class="dbtn" onClick={() => picker.click()}>
            {tl('Import file')}
          </button>
          <span class="spacer" />
          <span class="dim">{tl('Scripts open in the editor unsaved; drawings are always added new.')}</span>
          <button class="dbtn" onClick={props.onClose}>
            {tl('Close')}
          </button>
        </footer>
                <input ref={picker} type="file" accept="application/json,.json" hidden onChange={(e) => (importFile(e.currentTarget.files?.[0]), (e.currentTarget.value = ''))} />
      </div>
    </div>
  );
}
