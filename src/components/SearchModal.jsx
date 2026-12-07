import { useEffect, useMemo, useRef, useState } from 'react';
import { getJSON, mapDzAlbum, mapDzTrack, mapDzArtist, fmt, prefetch } from '../api';
import { listenAndIdentify, preloadWhisper, releaseWhisper } from '../recognizer';

const MIC = (
  <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <rect x="9" y="3" width="6" height="11" rx="3" /><path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21" />
  </svg>
);
const LISTEN_MAX = 10;

const RECENT_KEY = 'intermusic-recent-searches';
const loadRecent = () => { try { return JSON.parse(localStorage.getItem(RECENT_KEY)) || []; } catch { return []; } };
const saveRecent = q => {
  const list = [q, ...loadRecent().filter(x => x.toLowerCase() !== q.toLowerCase())].slice(0, 6);
  try { localStorage.setItem(RECENT_KEY, JSON.stringify(list)); } catch {}
};

export default function SearchModal({ onClose, onPlayTrack, onPick, onArtist }) {
  const [query, setQuery] = useState('');
  const [results, setResults] = useState({ tracks: [], albums: [], artists: [] });
  const [searching, setSearching] = useState(false);
  const [sel, setSel] = useState(0);
  const [recent, setRecent] = useState(loadRecent);
  const inputRef = useRef(null);
  const timer = useRef(null);
  const seq = useRef(0);
  // Listening mode: null | { phase, level, elapsed, text, result, error, dl }
  const [listen, setListen] = useState(null);
  const abortRef = useRef(null);

  useEffect(() => () => { abortRef.current?.abort(); releaseWhisper(); }, []);

  async function startListening() {
    abortRef.current?.abort();
    const ac = new AbortController();
    abortRef.current = ac;
    setListen({ phase: 'listening', level: 0, elapsed: 0 });
    // Whisper loads in parallel while Shazam listens (download happens only the first time).
    // Several model files download at once: report the overall progress.
    const files = {};
    preloadWhisper(m => {
      files[m.file] = m;
      const all = Object.values(files);
      const dl = all.reduce((a, f) => a + f.loaded, 0) / Math.max(1, all.reduce((a, f) => a + f.total, 0));
      setListen(l => (l ? { ...l, dl: Math.max(l.dl || 0, dl) } : l));
    });
    try {
      const result = await listenAndIdentify({
        signal: ac.signal,
        maxSeconds: LISTEN_MAX,
        onState: st => !ac.signal.aborted && setListen(l => ({ ...(l || {}), ...st })),
      });
      if (!ac.signal.aborted) setListen(l => ({ ...(l || {}), phase: 'done', result }));
    } catch (err) {
      if (ac.signal.aborted) return;
      const denied = /denied|permission|notallowed/i.test(String(err?.name || err?.message));
      setListen({ phase: 'done', error: denied ? "L'accès au micro est refusé. Autorise InterMusic dans les paramètres de confidentialité de Windows (Micro)." : "Impossible d'utiliser le micro." });
    }
  }
  const stopListening = () => { abortRef.current?.abort(); setListen(null); setTimeout(() => inputRef.current?.focus(), 0); };

  useEffect(() => { inputRef.current?.focus(); }, []);
  useEffect(() => () => clearTimeout(timer.current), []);

  async function search(q) {
    const trimmed = q.trim();
    const id = ++seq.current;
    if (trimmed.length < 2) { setResults({ tracks: [], albums: [], artists: [] }); setSearching(false); return; }
    setSearching(true);
    const enc = encodeURIComponent(trimmed);
    const [tr, al, ar] = await Promise.allSettled([
      getJSON(`/search/track?q=${enc}&limit=6`),
      getJSON(`/search/album?q=${enc}&limit=4`),
      getJSON(`/search/artist?q=${enc}&limit=4`),
    ]);
    if (id !== seq.current) return;
    const tracks = tr.status === 'fulfilled' ? (tr.value?.data || []).map(mapDzTrack) : [];
    setResults({
      tracks,
      albums: al.status === 'fulfilled' ? (al.value?.data || []).map(r => mapDzAlbum(r, 'Album')) : [],
      artists: ar.status === 'fulfilled' ? (ar.value?.data || []).map(mapDzArtist) : [],
    });
    setSel(0);
    setSearching(false);
    if (tracks[0]) prefetch(tracks[0]);
  }

  const onChange = e => {
    const q = e.target.value;
    setQuery(q);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => search(q), 200);
  };

  const runRecent = q => { setQuery(q); search(q); inputRef.current?.focus(); };

  // Flat list of actions for keyboard navigation, in display order.
  const items = useMemo(() => [
    ...results.tracks.map((t, i) => ({ key: `t${t.id}`, run: () => onPlayTrack(results.tracks, i) })),
    ...results.albums.map(a => ({ key: `a${a.id}`, run: () => onPick(a) })),
    ...results.artists.map(ar => ({ key: `r${ar.id}`, run: () => onArtist(ar) })),
  ], [results]);

  const choose = i => {
    const it = items[i];
    if (!it) return;
    if (query.trim()) saveRecent(query.trim());
    it.run();
    onClose();
  };

  const onKeyDown = e => {
    if (e.key === 'Escape') { e.preventDefault(); listen ? stopListening() : onClose(); }
    else if (e.key === 'ArrowDown') { e.preventDefault(); setSel(s => Math.min(items.length - 1, s + 1)); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); setSel(s => Math.max(0, s - 1)); }
    else if (e.key === 'Enter') { e.preventDefault(); choose(sel); }
  };

  useEffect(() => {
    document.querySelector(`.sm-item[data-i="${sel}"]`)?.scrollIntoView({ block: 'nearest' });
  }, [sel]);

  const hasAny = items.length > 0;
  const typed = query.trim().length >= 2;
  let n = -1;
  const idx = () => ++n;

  return (
    <div className="modal-back sm-back" onMouseDown={e => e.target === e.currentTarget && onClose()}>
      <div className="search-modal" role="dialog" aria-label="Recherche">
        <div className="sm-bar">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <circle cx="11" cy="11" r="7.5" /><path d="m20.5 20.5-4.2-4.2" />
          </svg>
          <input
            ref={inputRef}
            type="search"
            value={query}
            onChange={onChange}
            onKeyDown={onKeyDown}
            placeholder="Titre, artiste, album…"
            autoComplete="off"
            spellCheck={false}
          />
          {searching && <span className="search-spin" aria-hidden="true" />}
          <button type="button" className={`sm-mic${listen ? ' on' : ''}`} onClick={() => (listen ? stopListening() : startListening())}
            title={listen ? 'Arrêter' : 'Identifier un morceau ou une chanson fredonnée'} aria-label="Identifier avec le micro">
            {MIC}
          </button>
          <kbd className="sm-esc">Échap</kbd>
        </div>

        {listen ? <ListenView listen={listen} onRetry={startListening} onCancel={stopListening}
          onPlay={(list, i) => { onPlayTrack(list, i); onClose(); }} /> : (
        <div className="sm-body">
          {!typed && (
            recent.length ? (
              <div className="sm-group">
                <div className="sm-head">
                  <span>Recherches récentes</span>
                  <button type="button" className="sm-clear" onClick={() => { localStorage.removeItem(RECENT_KEY); setRecent([]); }}>Effacer</button>
                </div>
                <div className="sm-chips">
                  {recent.map(r => <button key={r} type="button" className="sm-chip" onClick={() => runRecent(r)}>{r}</button>)}
                </div>
              </div>
            ) : (
              <p className="sm-hint">Tape le nom d'un morceau, d'un artiste ou d'un album.</p>
            )
          )}

          {typed && !searching && !hasAny && <p className="sm-hint">Aucun résultat pour « {query.trim()} »</p>}

          {results.tracks.length > 0 && typed && (
            <div className="sm-group">
              <div className="sm-head"><span>Titres</span></div>
              {results.tracks.map(t => {
                const i = idx();
                return (
                  <button type="button" key={t.id} data-i={i} className={`sm-item${sel === i ? ' sel' : ''}`}
                    onMouseEnter={() => { setSel(i); prefetch(t); }} onClick={() => choose(i)}>
                    <img src={t.imgUrl} alt="" loading="lazy" />
                    <span className="sm-text"><span className="sm-name">{t.name}</span><span className="sm-sub">{t.artist}</span></span>
                    <span className="sm-meta">{fmt(t.duration)}</span>
                  </button>
                );
              })}
            </div>
          )}
          {results.albums.length > 0 && typed && (
            <div className="sm-group">
              <div className="sm-head"><span>Albums</span></div>
              {results.albums.map(a => {
                const i = idx();
                return (
                  <button type="button" key={a.id} data-i={i} className={`sm-item${sel === i ? ' sel' : ''}`}
                    onMouseEnter={() => setSel(i)} onClick={() => choose(i)}>
                    <img src={a.imgUrl} alt="" loading="lazy" />
                    <span className="sm-text"><span className="sm-name">{a.name}</span><span className="sm-sub">{a.artist}</span></span>
                    <span className="sm-meta">Album</span>
                  </button>
                );
              })}
            </div>
          )}
          {results.artists.length > 0 && typed && (
            <div className="sm-group">
              <div className="sm-head"><span>Artistes</span></div>
              {results.artists.map(ar => {
                const i = idx();
                return (
                  <button type="button" key={ar.id} data-i={i} className={`sm-item${sel === i ? ' sel' : ''}`}
                    onMouseEnter={() => setSel(i)} onClick={() => choose(i)}>
                    <img className="round" src={ar.imgUrl} alt="" loading="lazy" />
                    <span className="sm-text"><span className="sm-name">{ar.name}</span><span className="sm-sub">Artiste</span></span>
                  </button>
                );
              })}
            </div>
          )}
        </div>

        )}

        <footer className="sm-foot">
          <span><kbd>↑</kbd><kbd>↓</kbd> naviguer</span>
          <span><kbd>Entrée</kbd> lancer</span>
          <span className="sm-foot-mic">{MIC} reconnaître un son ou une chanson</span>
        </footer>
      </div>
    </div>
  );
}

function ListenView({ listen, onRetry, onCancel, onPlay }) {
  const { phase, level = 0, elapsed = 0, text, result, error, dl } = listen;
  if (phase === 'done') {
    if (error) return <div className="sm-listen"><p className="sm-l-title">Micro indisponible</p><p className="sm-l-sub">{error}</p><button type="button" className="btn ghost" onClick={onRetry}>Réessayer</button></div>;
    const { via, tracks = [], heard } = result || {};
    if (!tracks.length) {
      return (
        <div className="sm-listen">
          <p className="sm-l-title">Rien trouvé</p>
          <p className="sm-l-sub">{heard ? `J'ai entendu « ${heard} », sans trouver le morceau.` : 'Rapproche le micro de la musique, ou chante quelques mots des paroles.'}</p>
          <button type="button" className="btn ghost" onClick={onRetry}>Réessayer</button>
        </div>
      );
    }
    return (
      <div className="sm-body">
        <div className="sm-head">
          <span>{via === 'shazam' ? 'Reconnu' : `D'après « ${heard.length > 60 ? heard.slice(0, 58) + '…' : heard} »`}</span>
          <button type="button" className="sm-clear" onClick={onRetry}>Réécouter</button>
        </div>
        {tracks.map((t, i) => (
          <button type="button" key={t.id + i} className={`sm-item${i === 0 ? ' sel' : ''}`} onClick={() => onPlay(tracks, i)}>
            {t.imgUrl ? <img src={t.imgUrl} alt="" loading="lazy" /> : <span className="sm-noimg" />}
            <span className="sm-text"><span className="sm-name">{t.name}</span><span className="sm-sub">{t.artist}</span></span>
            <span className="sm-meta">{i === 0 ? (via === 'shazam' ? 'Shazam' : 'Paroles') : fmt(t.duration)}</span>
          </button>
        ))}
      </div>
    );
  }
  const label = phase === 'listening' ? "J'écoute…" : phase === 'transcribing' ? 'Je déchiffre ce que tu chantes…' : 'Je cherche le morceau…';
  const sub = phase === 'listening'
    ? 'Fais écouter un morceau, ou chante quelques mots des paroles.'
    : phase === 'transcribing'
      ? (dl !== undefined && dl < 1 ? `Première utilisation : téléchargement du modèle de voix (${Math.round(dl * 100)} %)` : 'Transcription sur cet ordi, rien n\'est envoyé.')
      : `« ${text && text.length > 90 ? text.slice(0, 88) + '…' : text} »`;
  return (
    <div className="sm-listen">
      <div className={`sm-orb${phase !== 'listening' ? ' busy' : ''}`} style={{ '--lv': phase === 'listening' ? level : 0 }}>
        <span className="sm-orb-ring" />
        <span className="sm-orb-core">{MIC}</span>
      </div>
      <p className="sm-l-title">{label}</p>
      <p className="sm-l-sub">{sub}</p>
      {phase === 'listening' && <div className="sm-l-bar"><span style={{ width: `${Math.min(100, (elapsed / LISTEN_MAX) * 100)}%` }} /></div>}
      <button type="button" className="sm-clear" onClick={onCancel}>Annuler</button>
    </div>
  );
}
