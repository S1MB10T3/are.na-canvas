import { useEffect } from 'react';
import { store, useStore } from './store';
import { openChannel, openShared } from './actions';
import { shareDataFromHash } from './share';
import { Picker } from './Picker';
import { Board } from './Board';
import { Viewer } from './Viewer';

/**
 * Routes (in the URL hash):
 *   #/<channel-slug>   edit your own board for a channel
 *   #view=<data>       read-only board from a share link
 */
export function App() {
  const slug = useStore((s) => s.slug);
  const readOnly = useStore((s) => s.readOnly);

  useEffect(() => {
    const fromHash = () => {
      const shared = shareDataFromHash(location.hash);
      if (shared) {
        openShared(shared);
        return;
      }
      const h = decodeURIComponent(location.hash.replace(/^#\/?/, ''));
      if (h && (h !== store.get().slug || store.get().readOnly)) openChannel(h);
    };
    fromHash();
    window.addEventListener('hashchange', fromHash);
    return () => window.removeEventListener('hashchange', fromHash);
  }, []);

  useEffect(() => {
    if (readOnly || store.get().readOnly) return; // keep the share link intact
    const want = slug ? `#/${slug}` : '';
    if (location.hash !== want) history.replaceState(null, '', want || location.pathname + location.search);
  }, [slug, readOnly]);

  if (readOnly) return <Viewer />;
  return slug ? <Board /> : <Picker onOpen={(s) => openChannel(s)} />;
}
