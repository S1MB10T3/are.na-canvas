import { useEffect } from 'react';
import { store, useStore } from './store';
import { openChannel } from './actions';
import { Picker } from './Picker';
import { Board } from './Board';

/** The open channel is mirrored in the URL hash so a Home Screen bookmark can reopen it. */
export function App() {
  const slug = useStore((s) => s.slug);

  useEffect(() => {
    const fromHash = () => {
      const h = decodeURIComponent(location.hash.replace(/^#\/?/, ''));
      if (h && h !== store.get().slug) openChannel(h);
    };
    fromHash();
    window.addEventListener('hashchange', fromHash);
    return () => window.removeEventListener('hashchange', fromHash);
  }, []);

  useEffect(() => {
    const want = slug ? `#/${slug}` : '';
    if (location.hash !== want) history.replaceState(null, '', want || location.pathname + location.search);
  }, [slug]);

  return slug ? <Board /> : <Picker onOpen={(s) => openChannel(s)} />;
}
