import { useState } from 'react';
import { getToken, parseChannelInput, setToken } from './arena';
import { deleteBoard, getRecents } from './store';

const EXAMPLES = ['arena-influences'];

export function Picker({ onOpen }: { onOpen: (slug: string) => void }) {
  const [value, setValue] = useState('');
  const [recents, setRecents] = useState(getRecents);
  const [token, setTok] = useState(getToken);
  const [showToken, setShowToken] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    const slug = parseChannelInput(value);
    if (!slug) return setErr('Paste an Are.na channel link or slug.');
    onOpen(slug);
  };

  return (
    <div className="picker">
      <div className="picker-inner">
        <h1>
          Are.na <span>Canvas</span>
        </h1>
        <p className="lede">Lay out any Are.na channel on an infinite board — drag, pinch, arrange, annotate.</p>
        <form onSubmit={submit} className="open-form">
          <input
            value={value}
            onChange={(e) => {
              setValue(e.target.value);
              setErr(null);
            }}
            placeholder="are.na/someone/channel-slug"
            autoCapitalize="none"
            autoCorrect="off"
            spellCheck={false}
            inputMode="url"
            enterKeyHint="go"
          />
          <button type="submit" className="primary">
            Open
          </button>
        </form>
        {err && <div className="err">{err}</div>}
        <div className="examples">
          Try:{' '}
          {EXAMPLES.map((s) => (
            <button key={s} className="link" onClick={() => onOpen(s)}>
              {s}
            </button>
          ))}
        </div>

        {recents.length > 0 && (
          <>
            <h2>Your boards</h2>
            <ul className="recents">
              {recents.map((r) => (
                <li key={r.slug}>
                  <button className="recent" onClick={() => onOpen(r.slug)}>
                    <span className="r-title">{r.title}</span>
                    <span className="r-meta">
                      {r.owner ? `${r.owner} · ` : ''}
                      {r.count} blocks
                    </span>
                  </button>
                  <button
                    className="r-del"
                    aria-label={`Forget layout for ${r.title}`}
                    onClick={() => {
                      if (confirm(`Forget your layout for “${r.title}”? The Are.na channel is not touched.`)) {
                        deleteBoard(r.slug);
                        setRecents(getRecents());
                      }
                    }}
                  >
                    ×
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}

        <div className="token">
          <button className="link" onClick={() => setShowToken((v) => !v)}>
            {token ? 'Access token saved' : 'Private channels? Add an access token'}
          </button>
          {showToken && (
            <div className="token-row">
              <input
                type="password"
                value={token}
                onChange={(e) => setTok(e.target.value)}
                placeholder="Personal access token"
                autoCapitalize="none"
                autoCorrect="off"
              />
              <button
                onClick={() => {
                  setToken(token);
                  setShowToken(false);
                }}
              >
                Save
              </button>
              <p className="hint">
                Create one at are.na/developers. It stays on this device and is only sent to api.are.na.
              </p>
            </div>
          )}
        </div>
        <p className="foot">
          Tip: in Safari tap Share → <b>Add to Home Screen</b> for a full-screen app.
        </p>
      </div>
    </div>
  );
}
