/* MODIFIED by Clover Terminal: new file; the script/drawing library (audit feature B). */
/**
 * A library for the reader's Frost Scripts and drawings: file export and
 * import, in the style of the layout files (LayoutsMenu), plus the tags the
 * library view keeps for each entry.
 *
 * A file is built from an explicit field list only — never from a raw store
 * dump — and checked against a deny-list before it is written: no field
 * whose name could hold a key or secret, and no key-like string anywhere in
 * the serialised file. Import is the same door from the other side: size cap
 * before parse, strict shape checks mirroring the server's drawing rules
 * (bins/server/src/drawings.rs), extra fields ignored, deny-named fields
 * rejected outright. An imported script is only ever seeded into the editor
 * — shown to the user, neither saved nor run until they save it there — and
 * an imported drawing is always created new, never written over an existing
 * one.
 */
import type { DrawingPoint } from '../engine/protocol';
import type { Drawing, Script } from './api';
import type { Style } from './drawing-style';
import { readJson, writePref } from './prefs';

export const APP = 'clover-terminal';
export const SCRIPT_FORMAT = 'frost-script';
export const DRAWING_FORMAT = 'drawing';
export const FILE_VERSION = 1;

/** Import refuses a file larger than this before any parse (a script is at most 40,000 chars). */
export const MAX_FILE_BYTES = 256_000;
const MAX_SOURCE = 40_000;
const MAX_NAME = 40;
const MAX_ABOUT = 1_000;
const MAX_TAGS = 10;
const MAX_TAG_LEN = 24;
const MAX_POINTS = 2_000;
const MAX_STYLE_BYTES = 8_192;
const MAX_LABEL = 500;

/** Field names that must never appear in a library file, either direction. */
const DENY_KEY = /api[-_]?key|secret|token|password|passwd|credential|private[-_]?key|access[-_]?key|session|cookie|auth/i;
/** Key-like strings: provider keys, private-key blocks and bearer tokens. */
const KEY_LIKE = /\bsk-[A-Za-z0-9_-]{16,}|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/;

/** The deny-named key found in a value, or null. Keys are checked at every depth. */
export function denyKey(value: unknown): string | null {
  if (!value || typeof value !== 'object') return null;
  for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
    if (DENY_KEY.test(k)) return k;
    const hit = denyKey(v);
    if (hit) return hit;
  }
  return null;
}

/** True when the value carries a key-like string anywhere inside it. */
export function keyLike(value: unknown): boolean {
  return KEY_LIKE.test(typeof value === 'string' ? value : JSON.stringify(value ?? ''));
}

/**
 * The last check before a file is written: refuse to export anything that
 * carries a deny-named field or a key-like string. Throws with the reason.
 */
export function assertExportable(file: unknown): void {
  const bad = denyKey(file);
  if (bad) throw new Error(`field "${bad}" could hold a secret; nothing was exported`);
  if (keyLike(file)) throw new Error('the file would carry a key-like string; nothing was exported');
}

// ------------------------------------------------------------------ tags

export type TagMap = Record<string, string[]>;

const TAG_KEY = 'libraryTags';

export function readTags(): TagMap {
  const raw = readJson(TAG_KEY) as TagMap | null;
  if (!raw || typeof raw !== 'object') return {};
  const out: TagMap = {};
  for (const [k, v] of Object.entries(raw)) {
    if (typeof k === 'string' && Array.isArray(v)) out[k] = cleanTags(v);
  }
  return out;
}

export function writeTags(tags: TagMap): void {
  writePref(TAG_KEY, JSON.stringify(tags));
}

/** A clean tag list: trimmed, short, unique, at most ten. */
export function cleanTags(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const t of raw) {
    if (typeof t !== 'string') continue;
    const tag = t.trim().slice(0, MAX_TAG_LEN);
    if (!tag || seen.has(tag.toLowerCase())) continue;
    seen.add(tag.toLowerCase());
    out.push(tag);
    if (out.length >= MAX_TAGS) break;
  }
  return out;
}

/** Tags for a library entry: a script by its id, a drawing by its server id. */
export const scriptTagKey = (id: string): string => `script:${id}`;
export const drawingTagKey = (id: number): string => `drawing:${id}`;

// ------------------------------------------------------------------ script files

export interface ScriptFile {
  app: typeof APP;
  format: typeof SCRIPT_FORMAT;
  version: typeof FILE_VERSION;
  name: string;
  source: string;
  about: string;
  tags: string[];
  exportedAt: number;
}

/** A script file from a script, the explicit field list only. Checked before returning. */
export function scriptFileOf(s: Pick<Script, 'name' | 'source' | 'about'>, tags: string[]): ScriptFile {
  const file: ScriptFile = {
    app: APP,
    format: SCRIPT_FORMAT,
    version: FILE_VERSION,
    name: s.name.trim().slice(0, MAX_NAME) || 'My script',
    source: s.source,
    about: (s.about ?? '').slice(0, MAX_ABOUT),
    tags: cleanTags(tags),
    exportedAt: Date.now(),
  };
  assertExportable(file);
  return file;
}

export type Checked<T> = { ok: true; value: T } | { ok: false; reason: string };

const bad = (reason: string): Checked<never> => ({ ok: false, reason });
const isObj = (v: unknown): v is Record<string, unknown> => !!v && typeof v === 'object' && !Array.isArray(v);

/**
 * A script file off the wire, or why not. Extra fields are ignored; a
 * deny-named field anywhere rejects the file. The name and source are the
 * only fields the editor is ever seeded with — nothing runs or saves here.
 */
export function readScriptFile(raw: unknown): Checked<{ name: string; source: string; about: string; tags: string[] }> {
  if (!isObj(raw)) return bad('not a JSON object');
  if (raw.app !== APP || raw.format !== SCRIPT_FORMAT || raw.version !== FILE_VERSION) return bad('not a clover-terminal Frost Script file');
  const denied = denyKey(raw);
  if (denied) return bad(`field "${denied}" could hold a secret`);
  if (keyLike(raw.source) || keyLike(raw.name)) return bad('the file carries a key-like string');
  if (typeof raw.name !== 'string' || !raw.name.trim()) return bad('the script has no name');
  if (typeof raw.source !== 'string' || !raw.source) return bad('the script has no source');
  if (raw.source.length > MAX_SOURCE) return bad(`the source is over ${MAX_SOURCE} characters`);
  const about = typeof raw.about === 'string' ? raw.about.slice(0, MAX_ABOUT) : '';
  return { ok: true, value: { name: raw.name.trim().slice(0, MAX_NAME), source: raw.source, about, tags: cleanTags(raw.tags) } };
}

// ------------------------------------------------------------------ drawing files

/** The drawing kinds the server accepts (bins/server/src/drawings.rs KINDS). */
export const DRAWING_KINDS: readonly string[] = [
  'path', 'trendline', 'horizontal', 'vertical', 'cross', 'ray', 'rect', 'fib', 'text', 'measure', 'long', 'short', 'brush', 'channel', 'circle', 'disk', 'ellipse', 'triangle', 'rotrect', 'arc', 'curve', 'dcurve', 'regression', 'flat', 'disjoint', 'pitchfork', 'schiff', 'mschiff', 'marker', 'markup', 'markdown', 'pricelabel',
  'pricenote', 'callout', 'flag', 'pin', 'fibext', 'fibtime', 'fibcircles', 'fibfan', 'gannbox', 'gannfan', 'signpost', 'comment', 'avwap', 'vprofile', 'avprofile', 'barspattern',
  'xabcd', 'cypher', 'headshoulders', 'abcd', 'tripattern', 'threedrives', 'elliott5', 'elliott3', 'elliotttri', 'elliottwxy', 'elliottwxyxz', 'cyclic', 'timecycles', 'sine',
];

/** Anchors each kind needs, and whether that is a minimum (path, brush) — the server's arity table. */
const ARITY: Record<string, [number, boolean]> = {};
for (const k of ['horizontal', 'vertical', 'cross', 'ray', 'text', 'circle', 'markup', 'markdown', 'pricelabel', 'flag', 'pin', 'signpost', 'comment', 'avwap', 'avprofile']) ARITY[k] = [1, false];
for (const k of ['trendline', 'rect', 'fib', 'measure', 'disk', 'ellipse', 'regression', 'marker', 'pricenote', 'callout', 'fibtime', 'fibcircles', 'fibfan', 'gannbox', 'gannfan', 'vprofile', 'cyclic', 'timecycles', 'sine']) ARITY[k] = [2, false];
for (const k of ['long', 'short', 'channel', 'triangle', 'rotrect', 'arc', 'curve', 'flat', 'disjoint', 'pitchfork', 'schiff', 'mschiff', 'fibext', 'barspattern']) ARITY[k] = [3, false];
for (const k of ['dcurve', 'abcd', 'tripattern', 'elliott3', 'elliottwxy']) ARITY[k] = [4, false];
for (const k of ['xabcd', 'cypher']) ARITY[k] = [5, false];
for (const k of ['elliott5', 'elliotttri', 'elliottwxyxz']) ARITY[k] = [6, false];
for (const k of ['headshoulders', 'threedrives']) ARITY[k] = [7, false];
ARITY.path = [2, true];
ARITY.brush = [2, true];

export interface DrawingFile {
  app: typeof APP;
  format: typeof DRAWING_FORMAT;
  version: typeof FILE_VERSION;
  /** Where it was drawn; information only — an import lands on the focused chart. */
  market: string;
  timeframe: string;
  kind: string;
  points: DrawingPoint[];
  style: Style;
  label: string | null;
  tags: string[];
  exportedAt: number;
}

/** A flat style with scalar values only, or null when anything else rides along. */
function cleanStyle(raw: unknown): Style | null {
  if (raw === undefined || raw === null) return {};
  if (!isObj(raw)) return null;
  const out: Style = {};
  for (const [k, v] of Object.entries(raw)) {
    if (v === null) continue;
    if (typeof v !== 'string' && typeof v !== 'number' && typeof v !== 'boolean') return null;
    out[k] = v;
  }
  return JSON.stringify(out).length <= MAX_STYLE_BYTES ? out : null;
}

/** A drawing file from a drawing, the explicit field list only. Checked before returning. */
export function drawingFileOf(d: Drawing, tags: string[]): DrawingFile {
  const file: DrawingFile = {
    app: APP,
    format: DRAWING_FORMAT,
    version: FILE_VERSION,
    market: d.market,
    timeframe: d.timeframe,
    kind: d.kind,
    points: d.points.map((p) => ({ time: p.time, price: p.price })),
    style: d.style ?? {},
    label: d.label,
    tags: cleanTags(tags),
    exportedAt: Date.now(),
  };
  assertExportable(file);
  return file;
}

export interface CheckedDrawing {
  market: string;
  timeframe: string;
  kind: string;
  points: DrawingPoint[];
  style: Style;
  label?: string;
  tags: string[];
}

/**
 * A drawing file off the wire, or why not — the server's own shape rules,
 * checked here first so a bad file is refused before any call is made.
 * Points keep only time and price, as the server keeps only those.
 */
export function readDrawingFile(raw: unknown): Checked<CheckedDrawing> {
  if (!isObj(raw)) return bad('not a JSON object');
  if (raw.app !== APP || raw.format !== DRAWING_FORMAT || raw.version !== FILE_VERSION) return bad('not a clover-terminal drawing file');
  const denied = denyKey(raw);
  if (denied) return bad(`field "${denied}" could hold a secret`);
  const kind = typeof raw.kind === 'string' ? raw.kind : '';
  const arity = ARITY[kind];
  if (!arity) return bad(`unknown drawing kind "${kind}"`);
  if (!Array.isArray(raw.points)) return bad('points must be an array');
  const [expected, openEnded] = arity;
  if (openEnded ? raw.points.length < expected || raw.points.length > MAX_POINTS : raw.points.length !== expected) {
    return bad(openEnded ? `a ${kind} needs at least ${expected} points` : `a ${kind} needs exactly ${expected} points, got ${raw.points.length}`);
  }
  const points: DrawingPoint[] = [];
  for (let i = 0; i < raw.points.length; i++) {
    const p = raw.points[i];
    if (!isObj(p)) return bad(`points[${i}] must be an object with time and price`);
    const time = typeof p.time === 'number' && Number.isFinite(p.time) ? p.time : NaN;
    const price = typeof p.price === 'number' && Number.isFinite(p.price) ? p.price : NaN;
    if (!Number.isFinite(time) || !Number.isFinite(price)) return bad(`points[${i}] must hold finite time and price numbers`);
    points.push({ time, price });
  }
  const style = cleanStyle(raw.style);
  if (!style) return bad('style must be a flat object of text, numbers and yes/no values, within 8 KB');
  const label = typeof raw.label === 'string' && raw.label.trim() ? raw.label.trim().slice(0, MAX_LABEL) : undefined;
  if (kind === 'text' && !label) return bad('a text drawing needs a label');
  if (label && keyLike(label)) return bad('the file carries a key-like string');
  const market = typeof raw.market === 'string' ? raw.market.slice(0, 80) : '';
  const timeframe = typeof raw.timeframe === 'string' ? raw.timeframe.slice(0, 10) : '';
  return { ok: true, value: { market, timeframe, kind, points, style, label, tags: cleanTags(raw.tags) } };
}

/** Which of the two file kinds a parsed JSON value claims to be, if either. */
export function fileKindOf(raw: unknown): typeof SCRIPT_FORMAT | typeof DRAWING_FORMAT | null {
  if (!isObj(raw) || raw.app !== APP || raw.version !== FILE_VERSION) return null;
  return raw.format === SCRIPT_FORMAT ? SCRIPT_FORMAT : raw.format === DRAWING_FORMAT ? DRAWING_FORMAT : null;
}
