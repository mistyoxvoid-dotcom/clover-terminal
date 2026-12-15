import { render } from 'solid-js/web';
import { App } from './app/App';
import { warmEngine } from './engine/client';
import { loadOtherStreams } from './engine/streams';
import './styles.css';
import { installTooltips } from './lib/tooltip';
import { startLang } from './lib/i18n';
import { collectDiscord, keepSessionInCookie, LOCAL_SIGN_IN } from './lib/owner';
// MODIFIED by Clover Terminal (feature 2): native network path state for the offline footer.
import { installConnectivity } from './lib/connectivity';
// MODIFIED by Clover Terminal (feature 3): clover:// URL scheme actions.
import { installShortcuts } from './lib/shortcuts';
import { installBackups } from './lib/backup';

// MODIFIED by Clover Terminal: the old-address redirect is gone with Tradoor's domains.
start();

function start(): void {
  // The language first: its words load while the page does.
  startLang();
  installTooltips();
  installConnectivity();
  installShortcuts();
  installBackups();
  // A server in local mode turned this browser away: its sign-in loads only then.
  addEventListener(LOCAL_SIGN_IN, () => void import('./components/LocalSignIn').then((m) => m.signInLocally()), { once: true });
  render(() => <App />, document.getElementById('root')!);
  void collectDiscord();
  void keepSessionInCookie();

  // What every first screen needs, begun before the layout has loaded to ask for
  // it — once the page is up, so a failure here costs the head start and not the
  // page: a broken lazy import once threw here and left every new visitor blank.
  for (const warm of [warmEngine, loadOtherStreams]) {
    try {
      warm();
    } catch (e) {
      console.warn('clover: could not start early', e);
    }
  }
}
