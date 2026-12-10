import { createRoot } from 'react-dom/client';
import { App } from './App';
import './styles.css';

// iPadOS Safari: never let a stray pinch or double-tap zoom the whole page.
for (const t of ['gesturestart', 'gesturechange', 'gestureend']) {
  document.addEventListener(t, (e) => e.preventDefault(), { passive: false } as AddEventListenerOptions);
}

createRoot(document.getElementById('root')!).render(<App />);
