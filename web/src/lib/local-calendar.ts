/* MODIFIED by Clover Terminal: new file; user-added and imported calendar events (feature 4). */
/**
 * Local calendar events: added by hand or imported from a local .ics or .csv
 * file the user supplies. No network. Kept in localStorage `clover:calendarLocal`.
 */
import { readJson, writePref } from './prefs';

export type Impact = 'high' | 'medium' | 'low';

export interface LocalEvent {
  id: string;
  at: number;
  title: string;
  impact: Impact;
  allDay: boolean;
}

const KEY = 'calendarLocal';
const MAX_EVENTS = 500;

export function localEvents(): LocalEvent[] {
  const raw = readJson(KEY);
  if (!Array.isArray(raw)) return [];
  const out: LocalEvent[] = [];
  for (const item of raw) {
    if (!item || typeof item !== 'object') continue;
    const e = item as Record<string, unknown>;
    if (typeof e.at !== 'number' || !Number.isFinite(e.at)) continue;
    if (typeof e.title !== 'string' || !e.title.trim()) continue;
    const impact: Impact = e.impact === 'high' || e.impact === 'low' ? e.impact : 'medium';
    out.push({ id: typeof e.id === 'string' ? e.id : `local-${out.length}`, at: e.at, title: e.title.trim().slice(0, 200), impact, allDay: e.allDay === true });
  }
  return out.slice(0, MAX_EVENTS);
}

export function saveLocalEvents(list: LocalEvent[]): void {
  writePref(KEY, JSON.stringify(list.slice(0, MAX_EVENTS)));
}

export function newLocalEvent(input: { at: number; title: string; impact: Impact; allDay?: boolean }): LocalEvent {
  return { id: `local:${Date.now()}:${Math.random().toString(36).slice(2, 8)}`, at: input.at, title: input.title.trim().slice(0, 200), impact: input.impact, allDay: input.allDay === true };
}

export interface ParsedCalendar {
  events: Omit<LocalEvent, 'id'>[];
  skipped: number;
  error?: string;
}

const DATE = /^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?Z?)?$/;

function icsDate(value: string): { at: number; allDay: boolean } | null {
  const v = value.trim().split(':').pop()!.trim();
  const m = DATE.exec(v);
  if (!m) return null;
  const [, y, mo, d, h, mi, s] = m;
  const at = Date.UTC(+y!, +mo! - 1, +d!, h ? +h : 0, mi ? +mi : 0, s ? +s : 0);
  return Number.isFinite(at) ? { at, allDay: !h } : null;
}

/** Reads VEVENT blocks from an .ics text. Times without `Z` are read as UTC (no zone guessing). */
export function parseIcs(text: string): ParsedCalendar {
  const unfolded: string[] = [];
  for (const line of text.replace(/\r\n?/g, '\n').split('\n')) {
    if (/^[ \t]/.test(line) && unfolded.length) unfolded[unfolded.length - 1] += line.slice(1);
    else unfolded.push(line);
  }
  const events: Omit<LocalEvent, 'id'>[] = [];
  let skipped = 0;
  let inEvent = false;
  let start: { at: number; allDay: boolean } | null = null;
  let title = '';
  let seen = 0;
  const flush = () => {
    if (start && title.trim()) {
      seen += 1;
      if (events.length < MAX_EVENTS) events.push({ at: start.at, title: title.trim().slice(0, 200), impact: 'medium', allDay: start.allDay });
      else skipped += 1;
    } else if (start || title) skipped += 1;
  };
  for (const line of unfolded) {
    const upper = line.toUpperCase();
    if (upper.startsWith('BEGIN:VEVENT')) {
      inEvent = true;
      start = null;
      title = '';
    } else if (upper.startsWith('END:VEVENT')) {
      if (inEvent) flush();
      inEvent = false;
    } else if (inEvent) {
      const colon = line.indexOf(':');
      if (colon < 0) continue;
      const key = line.slice(0, colon).toUpperCase();
      const value = line.slice(colon + 1).replace(/\\,/g, ',').replace(/\\n/g, ' ').replace(/\\;/g, ';').replace(/\\\\/g, '\\');
      if (key === 'DTSTART' || key.startsWith('DTSTART;')) start = icsDate(value);
      else if (key === 'SUMMARY') title = value;
    }
  }
  if (inEvent) flush();
  if (events.length === 0 && seen === 0) return { events, skipped, error: 'No VEVENT with a date and summary was found.' };
  return { events, skipped };
}

function csvRows(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let quoted = false;
  for (let i = 0; i < text.length; i += 1) {
    const c = text[i]!;
    if (quoted) {
      if (c === '"' && text[i + 1] === '"') {
        cell += '"';
        i += 1;
      } else if (c === '"') quoted = false;
      else cell += c;
    } else if (c === '"') quoted = true;
    else if (c === ',') {
      row.push(cell);
      cell = '';
    } else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i += 1;
      row.push(cell);
      if (row.some((v) => v.trim() !== '')) rows.push(row);
      row = [];
      cell = '';
    } else cell += c;
  }
  row.push(cell);
  if (row.some((v) => v.trim() !== '')) rows.push(row);
  return rows;
}

function parseImpact(v: string): Impact {
  const s = v.trim().toLowerCase();
  if (s === 'high' || s === '3' || s === 'red') return 'high';
  if (s === 'low' || s === '1' || s === 'green') return 'low';
  return 'medium';
}

/** CSV with a header row: title/event/name, date (or datetime), optional time and impact/importance. Dates are UTC. */
export function parseCsv(text: string): ParsedCalendar {
  const rows = csvRows(text.replace(/^\uFEFF/, ''));
  if (rows.length === 0) return { events: [], skipped: 0, error: 'The file is empty.' };
  const header = rows[0]!.map((h) => h.trim().toLowerCase());
  const find = (...names: string[]) => header.findIndex((h) => names.includes(h));
  const ti = find('title', 'event', 'name');
  const di = find('date', 'datetime', 'at', 'time');
  const hi = find('time');
  const ii = find('impact', 'importance');
  if (ti < 0 || di < 0) return { events: [], skipped: 0, error: 'The CSV needs a header with title (or event) and date columns.' };
  const events: Omit<LocalEvent, 'id'>[] = [];
  let skipped = 0;
  for (const r of rows.slice(1)) {
    const title = (r[ti] ?? '').trim();
    let d = (r[di] ?? '').trim();
    const t = hi >= 0 ? (r[hi] ?? '').trim() : '';
    let allDay = true;
    if (/^\d{4}-\d{2}-\d{2}$/.test(d) && t) {
      d = `${d} ${t}`;
      allDay = false;
    }
    if (!title) {
      skipped += 1;
      continue;
    }
    let at: number;
    if (/^\d{4}-\d{2}-\d{2}$/.test(d)) at = Date.parse(`${d}T00:00:00Z`);
    else if (/^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}/.test(d)) at = Date.parse(`${d.replace(' ', 'T')}${/[Zz]|[+-]\d{2}:?\d{2}$/.test(d) ? '' : 'Z'}`);
    else at = Number.NaN;
    if (!Number.isFinite(at)) {
      skipped += 1;
      continue;
    }
    if (events.length >= MAX_EVENTS) {
      skipped += 1;
      continue;
    }
    events.push({ at, title: title.slice(0, 200), impact: parseImpact(ii >= 0 ? (r[ii] ?? '') : ''), allDay });
  }
  if (events.length === 0 && skipped === 0) return { events, skipped, error: 'No event rows were found.' };
  return { events, skipped };
}
