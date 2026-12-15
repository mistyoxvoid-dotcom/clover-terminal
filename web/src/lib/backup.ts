/* MODIFIED by Clover Terminal: new file; backup and restore helpers (feature 1). */
import { api } from './api';
import { setOverlay, setSettingsSection } from '../app/ui';
import { toast } from './toasts';
import { tl, tlf } from './i18n';

/** Ask the server for a safety snapshot before a destructive action. */
export async function snapshotBefore(reason: string): Promise<string | null> {
  try {
    const got = await api.backup.create({ reason });
    return got.backup?.name ?? 'snapshot';
  } catch {
    return null;
  }
}

/** Open Settings on the Backups section, from the native File menu or a command. */
export function openBackups(action?: string): void {
  setOverlay({ kind: 'settings' });
  setSettingsSection('backups');
  if (action === 'restore') queueMicrotask(() => document.getElementById('backup-restore-file')?.click());
}

export function installBackups(): void {
  window.addEventListener('cloverOpenBackups', (e) => {
    const action = (e as CustomEvent).detail as string | undefined;
    openBackups(action);
    if (action === 'backup') {
      void snapshotBefore('manual').then((name) => {
        if (name) toast({ tone: 'info', title: tl('Backup saved'), body: name });
        else toast({ tone: 'warn', title: tl('Backup failed') });
      });
    }
  });
  void tlf; // keep formatter import for future notices
}
