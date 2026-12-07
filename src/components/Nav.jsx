import { useState, useEffect } from 'react';
import useList from '../useList';
import { version } from '../../package.json';

const ic = d => (
  <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">{d}</svg>
);
const DISCOVER = [
  ['top', 'Accueil', ic(<><path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z" /></>)],
  ['albums', 'Albums', ic(<><circle cx="12" cy="12" r="9" /><circle cx="12" cy="12" r="2.5" /></>)],
  ['artistes', 'Artistes', ic(<><circle cx="12" cy="8" r="4" /><path d="M4 21a8 8 0 0 1 16 0" /></>)],
  ['morceaux', 'Morceaux', ic(<><path d="M9 18V5l12-2v13" /><circle cx="6" cy="18" r="3" /><circle cx="18" cy="16" r="3" /></>)],
  ['genres', 'Genres', ic(<><rect x="3" y="3" width="7" height="7" rx="1" /><rect x="14" y="3" width="7" height="7" rx="1" /><rect x="3" y="14" width="7" height="7" rx="1" /><rect x="14" y="14" width="7" height="7" rx="1" /></>)],
];
const HEART = ic(<path d="M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z" />);
const IMPORT = ic(<><path d="M12 3v12" /><path d="m7 10 5 5 5-5" /><path d="M5 21h14" /></>);

export default function Nav({ onHome, onList, onImport, onSettings, onSearch }) {
  const [active, setActive] = useState('top');
  const { items } = useList();
  const saved = items.track.length + items.album.length + items.playlist.length;

  // Ctrl+K / Cmd+K opens the search from anywhere.
  useEffect(() => {
    const onKey = e => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); onSearch(); }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onSearch]);

  // Leaves the artist profile if open, then scrolls once the home sections are rendered.
  function go(id) {
    setActive(id);
    if (id === 'liste') { onList(); window.scrollTo({ top: 0 }); return; }
    onHome();
    requestAnimationFrame(() => id === 'top'
      ? window.scrollTo({ top: 0, behavior: 'smooth' })
      : document.getElementById(id)?.scrollIntoView({ behavior: 'smooth' }));
  }

  return (
    <>
      <nav>
        <button className="nav-logo" onClick={() => go('top')}>
          <span className="nav-dot" />
          <span>InterMusic</span>
        </button>
        <button type="button" className="nav-search" onClick={e => { e.currentTarget.blur(); onSearch(); }} title="Rechercher (Ctrl+K)">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
            <circle cx="11" cy="11" r="8"/><path d="m21 21-4.35-4.35"/>
          </svg>
          <span>Rechercher</span>
        </button>

        <div className="nav-group">
          <div className="nav-label">Découvrir</div>
          <div className="nav-links">
            {DISCOVER.map(([id, label, icon]) => (
              <button key={id} className={`nav-link${active === id ? ' active' : ''}`} onClick={e => { e.currentTarget.blur(); go(id); }} title={label}>
                {icon}<span>{label}</span>
              </button>
            ))}
          </div>
        </div>

        <div className="nav-group">
          <div className="nav-label">Bibliothèque</div>
          <div className="nav-links">
            <button className={`nav-link${active === 'liste' ? ' active' : ''}`} onClick={e => { e.currentTarget.blur(); go('liste'); }} title="Ma liste">
              {HEART}<span>Ma liste</span>
              {saved > 0 && <em className="nav-count">{saved}</em>}
            </button>
            <button className="nav-link" onClick={e => { e.currentTarget.blur(); onImport(); }} title="Importer une playlist">
              {IMPORT}<span>Importer une playlist</span>
            </button>
          </div>
        </div>

        <button className="nav-link nav-settings" onClick={e => { e.currentTarget.blur(); onSettings(); }} title="Paramètres">
          {ic(<><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.77 1 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" /></>)}<span>Paramètres</span>
        </button>
        <div className="nav-note">InterMusic · v{version}</div>
      </nav>
    </>
  );
}
