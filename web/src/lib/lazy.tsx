/* MODIFIED by Clover Terminal: rebranded; behaviour unchanged. */
import { lazy as solidLazy, type Component } from 'solid-js';
import { tl } from '../lib/i18n';

/**
 * In place of a part of the page whose code could not be fetched. A browser holds
 * a failed import against the page for as long as it stays open, so asking again
 * from here would fail too: only loading the page anew can cure it.
 */
function NotLoaded() {
  return (
    <div class="not-loaded" role="alert">
      <span>{tl('This part of Clover did not load: the connection to the server dropped.')}</span>
      <button class="tb" onClick={() => location.reload()}>
        {tl('Reload the page')}
      </button>
    </div>
  );
}

// biome-ignore lint/suspicious/noExplicitAny: the same bound as Solid's own lazy.
// MODIFIED by Clover Terminal: an import that never answers (the server or
// the network stalls) fails after LOAD_MS into the box below, instead of
// leaving the panel blank for as long as the page stays open.
const LOAD_MS = 15_000;
export function lazy<T extends Component<any>>(load: () => Promise<{ default: T }>) {
  return solidLazy(() =>
    Promise.race([load(), new Promise<never>((_, reject) => setTimeout(() => reject(new Error('chunk load timed out')), LOAD_MS))]).catch(() => ({ default: NotLoaded as unknown as T })),
  );
}