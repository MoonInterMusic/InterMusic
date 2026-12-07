import { useState, useEffect, useRef, useCallback } from 'react';
import { getJSON, trackIds, prefetch, mapDzAlbum, mapDzTrack, mapDzArtist, GENRES } from './api';
import useYouTube from './useYouTube';
import useList from './useList';
import { recordPlay } from './useHistory';
import Nav from './components/Nav';
import Hero from './components/Hero';
import Home from './components/Home';
import Carousel from './components/Carousel';
import Artists from './components/Artists';
import TrackList from './components/TrackList';
import GenreGrid from './components/GenreGrid';
import Player from './components/Player';
import NowPlaying from './components/NowPlaying';
import LyricsView from './components/LyricsView';
import ArtistProfile from './components/ArtistProfile';
import ImportModal from './components/ImportModal';
import SettingsModal from './components/SettingsModal';
import PlaylistPicker from './components/PlaylistPicker';
import EqualizerModal from './components/EqualizerModal';
import SearchModal from './components/SearchModal';
import { Play, Shuffle } from './components/Icons';

const trackKey = t => String(t?.id || `${t?.name || ''}::${t?.artist || ''}`).toLowerCase();

function shuffleUnique(list, excludeKeys = new Set()) {
  const seen = new Set(excludeKeys);
  const out = [];
  for (const t of list || []) {
    if (!t) continue;
    const k = trackKey(t);
    if (seen.has(k)) continue;
    seen.add(k);
    out.push(t);
  }
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}

async function fetchRelatedTracks(seedTracks, excludeKeys) {
  const byArtist = new Map();
  for (const t of shuffleUnique(seedTracks)) {
    const k = (t.artistId || t.artist || '').toLowerCase();
    if (k && !byArtist.has(k)) byArtist.set(k, t);
    if (byArtist.size >= 3) break;
  }

  const candidates = [];
  await Promise.allSettled([...byArtist.values()].map(async t => {
    let aid = t.artistId;
    if (!aid && t.artist) {
      try {
        const res = await getJSON(`/search/artist?q=${encodeURIComponent(t.artist)}&limit=1`);
        aid = res?.data?.[0]?.id ? String(res.data[0].id) : '';
      } catch {}
    }
    if (aid) {
      const [relRes, topRes] = await Promise.allSettled([
        getJSON(`/artist/${aid}/related?limit=8`),
        getJSON(`/artist/${aid}/top?limit=6`),
      ]);
      if (topRes.status === 'fulfilled') {
        candidates.push(...(topRes.value?.data || []).map(mapDzTrack));
      }
      const relArtists = relRes.status === 'fulfilled' ? (relRes.value?.data || []) : [];
      const picked = shuffleUnique(relArtists.map(a => ({ id: a.id, name: a.name }))).slice(0, 2);
      await Promise.allSettled(picked.map(async ra => {
        const r = await getJSON(`/artist/${ra.id}/top?limit=6`);
        candidates.push(...(r?.data || []).map(mapDzTrack));
      }));
    } else if (t.artist) {
      const r = await getJSON(`/search/track?q=${encodeURIComponent(t.artist)}&limit=8`);
      candidates.push(...(r?.data || []).map(mapDzTrack));
    }
  }));

  let mixed = shuffleUnique(candidates, excludeKeys);
  if (!mixed.length) {
    try {
      const chart = await getJSON('/chart/0/tracks?limit=25');
      mixed = shuffleUnique((chart?.data || []).map(mapDzTrack), excludeKeys);
    } catch {}
  }
  return mixed.slice(0, 20);
}

function Section({ id, title, kicker, children }) {
  return (
    <section className="section" id={id}>
      <header className="section-head">
        <div className="section-head-l">
          {kicker && <span className="section-kicker">{kicker}</span>}
          <h2 className="section-title">{title}</h2>
        </div>
      </header>
      {children}
    </section>
  );
}

export default function App() {
  const [albums, setAlbums] = useState([]);
  const [tracks, setTracks] = useState([]);
  const [artists, setArtists] = useState([]);
  const [genre, setGenre] = useState(null);
  const [queue, setQueue] = useState([]);
  const [index, setIndex] = useState(-1);
  const [panel, setPanel] = useState(false);
  const [lyricsOpen, setLyricsOpen] = useState(false);
  const [toast, setToast] = useState('');
  const [profile, setProfile] = useState(null);
  const [view, setView] = useState('home');
  const [importing, setImporting] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [eqOpen, setEqOpen] = useState(false);
  const [searchOpen, setSearchOpen] = useState(false);
  const openSearch = useCallback(() => setSearchOpen(true), []);
  const [openPlId, setOpenPlId] = useState(null);
  const [flowLoading, setFlowLoading] = useState(false);
  const { items: liked, has, toggle, reorderTracks, reorderPlaylist, removeFromPlaylist } = useList();
  const openPl = openPlId ? liked.playlist.find(p => p.id === openPlId) || null : null;
  const toastTimer = useRef(null);
  const reqId = useRef(0);
  const nav = useRef({});
  const autoThemeRef = useRef(null);
  const extendingRef = useRef(false);

  const showToast = useCallback(msg => {
    setToast(msg);
    clearTimeout(toastTimer.current);
    toastTimer.current = setTimeout(() => setToast(''), 2600);
  }, []);

  const yt = useYouTube({
    onEnded: () => nav.current.next(),
    onFail: () => { showToast('Introuvable sur YouTube, morceau suivant'); nav.current.next(); },
  });

  const playAt = useCallback(async (list, i) => {
    const t = list[i];
    if (!t) return;
    const id = ++reqId.current;
    setQueue(list);
    setIndex(i);
    prefetch(list[i + 1], list[i + 2]);
    try {
      const ids = await trackIds(t);
      if (id !== reqId.current) return;
      if (ids.length) return yt.load(ids);
    } catch {}
    if (id !== reqId.current) return;
    showToast(`Introuvable : ${t.name}`);
    playAt(list, i + 1);
  }, [yt.load, showToast]);

  nav.current = {
    next: async () => {
      if (index + 1 < queue.length) return playAt(queue, index + 1);
      if (!autoThemeRef.current || extendingRef.current) return;
      extendingRef.current = true;
      try {
        const exclude = new Set(queue.map(trackKey));
        const more = await fetchRelatedTracks(autoThemeRef.current.tracks, exclude);
        if (more.length) {
          const nextQ = [...queue, ...more];
          autoThemeRef.current = { tracks: more };
          showToast('Continuation sur le même thème');
          playAt(nextQ, queue.length);
        }
      } finally {
        extendingRef.current = false;
      }
    },
    prev: () => (yt.time > 3 || index <= 0 ? yt.seek(0) : playAt(queue, index - 1)),
  };

  function startPlaylist(list, shuffled = false) {
    const next = shuffled ? shuffleUnique(list) : list;
    if (!next.length) return;
    autoThemeRef.current = { tracks: next };
    playAt(next, 0);
    if (shuffled) showToast('Lecture aléatoire activée');
  }

  async function startFlow() {
    if (flowLoading) return;
    setFlowLoading(true);
    try {
      const seeds = [...liked.track, ...liked.playlist.flatMap(p => p.tracks || [])];
      let flowList = [];
      if (seeds.length) {
        const related = await fetchRelatedTracks(seeds, new Set());
        const favSample = shuffleUnique(seeds).slice(0, 8);
        flowList = shuffleUnique([...favSample, ...related]);
      } else {
        const g1 = GENRES[Math.floor(Math.random() * GENRES.length)];
        const g2 = GENRES[Math.floor(Math.random() * GENRES.length)];
        const [c0, c1, c2] = await Promise.allSettled([
          getJSON('/chart/0/tracks?limit=25'),
          getJSON(`/chart/${g1.id}/tracks?limit=15`),
          getJSON(`/chart/${g2.id}/tracks?limit=15`),
        ]);
        const pool = [
          ...(c0.status === 'fulfilled' ? c0.value?.data || [] : []),
          ...(c1.status === 'fulfilled' ? c1.value?.data || [] : []),
          ...(c2.status === 'fulfilled' ? c2.value?.data || [] : []),
        ].map(mapDzTrack);
        flowList = shuffleUnique(pool);
      }
      if (!flowList.length) return showToast('Impossible de lancer le Flow');
      autoThemeRef.current = { tracks: flowList };
      playAt(flowList, 0);
      showToast('Flow lancé — mix continu');
    } catch {
      showToast('Impossible de lancer le Flow');
    } finally {
      setFlowLoading(false);
    }
  }

  async function playTracks(path, override) {
    try {
      const data = await getJSON(path);
      const list = (data?.data || []).map(r => ({ ...mapDzTrack(r), ...override }));
      if (list.length) {
        autoThemeRef.current = null;
        return playAt(list, 0);
      }
    } catch {}
    showToast('Impossible de charger les morceaux');
  }

  const playAlbum = a => playTracks(`/album/${a.id}/tracks?limit=50`, { imgUrl: a.imgUrl, album: a.name });
  const openArtist = a => setProfile({ id: a.id, name: a.name, imgUrl: a.imgUrl });
  const closeArtist = useCallback(() => setProfile(null), []);

  async function loadGenre(g) {
    setGenre({ ...g, items: [] });
    requestAnimationFrame(() => document.getElementById('genre')?.scrollIntoView({ behavior: 'smooth' }));
    try {
      const data = await getJSON(`/chart/${g.id}/albums?limit=25`);
      setGenre({ ...g, items: (data?.data || []).map(r => mapDzAlbum(r, g.name)) });
    } catch {
      showToast('Erreur de chargement');
    }
  }

  useEffect(() => {
    Promise.allSettled([
      getJSON('/chart/0/albums?limit=25'),
      getJSON('/chart/0/tracks?limit=30'),
      getJSON('/chart/0/artists?limit=20'),
    ]).then(([a, t, ar]) => {
      if (a.status === 'fulfilled') setAlbums((a.value?.data || []).map(r => mapDzAlbum(r, 'Top album')));
      if (t.status === 'fulfilled') setTracks((t.value?.data || []).map(mapDzTrack));
      if (ar.status === 'fulfilled') setArtists((ar.value?.data || []).map(mapDzArtist));
    });
  }, []);

  const current = queue[index] || null;

  // A play counts for the history (and the personal mixes) after 30 s, or half of a short track.
  const recordedRef = useRef('');
  useEffect(() => {
    if (!current || !yt.playing) return;
    const key = `${reqId.current}:${current.id}`;
    if (recordedRef.current === key) return;
    const need = Math.min(30, (yt.duration || current.duration || 60) / 2);
    if (yt.time >= need) { recordedRef.current = key; recordPlay(current); }
  }, [yt.time, yt.playing, current]);
  const currentLiked = current ? has('track', current.id) : false;

  useEffect(() => {
    const t = setTimeout(() => {
      window.api?.discordRpc?.({
        track: current,
        playing: yt.playing,
        time: yt.time,
        duration: yt.duration || current?.duration || 0,
      }).catch(() => {});
    }, yt.playing ? 350 : 600);
    return () => clearTimeout(t);
  }, [current?.id, yt.playing, yt.duration]);

  const rpcClock = useRef({ t: 0, at: 0 });
  useEffect(() => {
    if (!current || !yt.playing) return;
    const c = rpcClock.current;
    const expected = c.t + (Date.now() - c.at) / 1000;
    const drift = Math.abs(yt.time - expected);
    if (c.at && drift < 1.5 && Date.now() - c.at < 10000) return;
    rpcClock.current = { t: yt.time, at: Date.now() };
    if (!c.at) return;
    window.api?.discordRpc?.({ track: current, playing: true, time: yt.time, duration: yt.duration || current?.duration || 0, positionOnly: true }).catch(() => {});
  }, [yt.time]);
  useEffect(() => { rpcClock.current = { t: yt.time, at: Date.now() }; }, [current?.id, yt.playing]);

  useEffect(() => {
    window.api?.sendMiniState?.({
      track: current, playing: yt.playing, liked: currentLiked,
      time: yt.time, duration: yt.duration || current?.duration || 0, at: Date.now(),
    });
  }, [current?.id, yt.playing, currentLiked, yt.duration, Math.floor(yt.time / 3)]);

  const [winMax, setWinMax] = useState(false);
  const hasTb = !!window.api?.winAction;

  useEffect(() => {
    document.documentElement.classList.toggle('has-tb', hasTb);
    return window.api?.onWinMax?.(setWinMax);
  }, [hasTb]);

  useEffect(() => {
    return window.api?.onMiniAction?.(action => {
      if (action === 'toggle') yt.toggle();
      else if (action === 'prev') nav.current.prev();
      else if (action === 'next') nav.current.next();
      else if (action === 'like' && current) toggle('track', current);
    });
  }, [yt.toggle, current, toggle]);

  return (
    <>
      {hasTb && (
        <header className="tb" onDoubleClick={() => window.api.winAction('max')}>
          <div className="tb-brand">
            <span className="tb-dot" />
            <span>InterMusic</span>
          </div>
          <div className="tb-now">
            {current ? `${current.name} — ${current.artist}` : ''}
          </div>
          <div className="tb-ctrls">
            <button type="button" className="tb-btn" onClick={() => window.api.winAction('min')} aria-label="Réduire" title="Réduire">
              <svg width="12" height="12" viewBox="0 0 12 12"><path d="M2 6h8" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" /></svg>
            </button>
            <button type="button" className="tb-btn" onClick={() => window.api.winAction('max')} aria-label={winMax ? 'Restaurer' : 'Agrandir'} title={winMax ? 'Restaurer' : 'Agrandir'}>
              {winMax
                ? <svg width="12" height="12" viewBox="0 0 12 12" fill="none"><rect x="3.5" y="1.5" width="7" height="7" rx="1" stroke="currentColor" strokeWidth="1.3" /><path d="M1.5 4.5v5a1 1 0 0 0 1 1h5" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" /></svg>
                : <svg width="12" height="12" viewBox="0 0 12 12" fill="none"><rect x="2" y="2" width="8" height="8" rx="1.2" stroke="currentColor" strokeWidth="1.3" /></svg>}
            </button>
            <button type="button" className="tb-btn tb-close" onClick={() => window.api.winAction('close')} aria-label="Fermer" title="Fermer">
              <svg width="12" height="12" viewBox="0 0 12 12"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" /></svg>
            </button>
          </div>
        </header>
      )}
      <div className="ambient" style={current ? { backgroundImage: `url('${current.imgUrl}')` } : undefined} />
      <Nav onSearch={openSearch}
        onHome={() => { setProfile(null); setView('home'); }}
        onList={() => { setProfile(null); setOpenPlId(null); setView('liste'); }}
        onImport={() => setImporting(true)}
        onSettings={() => setSettingsOpen(true)} />
      {profile ? (
        <ArtistProfile artist={profile} onClose={closeArtist} onPlay={playAt} onAlbum={playAlbum}
          onArtist={openArtist} currentId={current?.id} playing={yt.playing} />
      ) : view === 'liste' && openPl ? (
      <main key={openPl.id} className="view">
        <header className="pl-head">
          <img className="pl-cover" src={openPl.imgUrl} alt="" />
          <div className="pl-meta">
            <span className="section-kicker">Playlist {openPl.source}</span>
            <h1 className="pl-title">{openPl.name}</h1>
            <span className="pl-count">{openPl.tracks.length} titres</span>
            <div className="pl-actions">
              <button className="btn primary" onClick={() => startPlaylist(openPl.tracks, false)} disabled={!openPl.tracks.length}><Play size={16} /> Écouter</button>
              <button className="btn ghost" onClick={() => startPlaylist(openPl.tracks, true)} disabled={!openPl.tracks.length}><Shuffle size={15} /> Lecture aléatoire</button>
              <button className="btn ghost" onClick={() => setOpenPlId(null)}>Retour</button>
              <button className="btn ghost danger" onClick={() => { toggle('playlist', openPl); setOpenPlId(null); showToast('Playlist supprimée'); }}>Supprimer</button>
            </div>
          </div>
        </header>
        <TrackList tracks={openPl.tracks} currentId={current?.id} playing={yt.playing}
          onPick={i => { autoThemeRef.current = { tracks: openPl.tracks }; playAt(openPl.tracks, i); }}
          onReorder={(from, to) => reorderPlaylist(openPl.id, from, to)}
          onRemove={i => { removeFromPlaylist(openPl.id, i); showToast('Titre retiré de la playlist'); }} />
      </main>
      ) : view === 'liste' ? (
      <main className="view">
        <Section id="liste" kicker="Sauvegardé sur cet appareil" title="Ma liste">
          <button className="btn primary import-btn" onClick={() => setImporting(true)}>+ Importer une playlist</button>
          {liked.playlist.length > 0 && <>
            <h3 className="sub-title">Playlists</h3>
            <Carousel kind={null} onPick={pl => setOpenPlId(pl.id)}
              items={liked.playlist.map(p => ({ ...p, artist: `${p.source} · ${p.tracks.length} titres` }))} />
          </>}
          {liked.album.length > 0 && <><h3 className="sub-title">Albums</h3><Carousel items={liked.album} onPick={playAlbum} /></>}
          {liked.track.length > 0 && <>
            <div className="sub-head">
              <h3 className="sub-title">Titres</h3>
              <button className="btn ghost" onClick={() => startPlaylist(liked.track, true)}><Shuffle size={15} /> Lecture aléatoire</button>
            </div>
            <TrackList tracks={liked.track} currentId={current?.id} playing={yt.playing}
              onPick={i => startPlaylist(liked.track.slice(i).concat(liked.track.slice(0, i)), false)}
              onReorder={reorderTracks} /></>}
          {!liked.album.length && !liked.track.length && !liked.playlist.length &&
            <p className="empty">Clique sur ♥ pour ajouter des titres ou des albums, ou importe une playlist.</p>}
        </Section>
      </main>
      ) : (<>
      <Home currentId={current?.id} playing={yt.playing} onFlow={startFlow} flowLoading={flowLoading}
        onPlayTrack={(list, i) => { autoThemeRef.current = { tracks: list }; playAt(list, i); }}
        onPlayMix={m => { startPlaylist(m.tracks, false); showToast(`${m.title} — c'est parti`); }}>
        <Section id="une" kicker="Cette semaine" title="À la une">
          <Hero items={albums.slice(0, 7)} onPick={playAlbum} spinning={yt.playing} />
        </Section>
        <Section id="albums" kicker="Classement" title="Top albums">
          <Carousel items={albums} onPick={playAlbum} loading={!albums.length} />
        </Section>
        <Section id="artistes" kicker="En ce moment" title="Artistes du moment">
          <Artists items={artists} onPick={openArtist} loading={!artists.length} />
        </Section>
        <Section id="morceaux" kicker="Classement" title="Top morceaux">
          <TrackList tracks={tracks} currentId={current?.id} playing={yt.playing}
            onPick={i => playAt(tracks, i)} loading={!tracks.length} />
        </Section>
        <Section id="genres" kicker="Explorer" title="Genres">
          <GenreGrid genres={GENRES} active={genre?.id} onSelect={loadGenre} />
        </Section>
        {genre && (
          <Section id="genre" kicker="Genre" title={genre.name}>
            <Carousel items={genre.items} onPick={playAlbum} loading={!genre.items.length} />
          </Section>
        )}
      </Home>
      </>)}
      <footer className="footer" />

      <LyricsView open={lyricsOpen} track={current} yt={yt} onClose={() => setLyricsOpen(false)}
        onArtist={() => current?.artistId && openArtist({ id: current.artistId, name: current.artist })} />
      <NowPlaying track={current} playing={yt.playing} open={panel} onToggle={() => setPanel(p => !p)}
        queue={queue} index={index} onPick={i => playAt(queue, i)} />
      <Player track={current} yt={yt} onPrev={() => nav.current.prev()} onNext={() => nav.current.next()}
        hasNext={index + 1 < queue.length} panel={panel} onPanel={() => setPanel(p => !p)}
        lyrics={lyricsOpen} onLyrics={() => setLyricsOpen(l => !l)}
        eqOpen={eqOpen} onEq={() => setEqOpen(e => !e)}
        onArtist={() => current?.artistId && openArtist({ id: current.artistId, name: current.artist })} />
      {importing && <ImportModal onClose={() => setImporting(false)} onDone={pl => {
        setImporting(false); setProfile(null); setView('liste'); setOpenPlId(pl.id);
        showToast(`${pl.tracks.length} titres importés`);
      }} />}
      {settingsOpen && <SettingsModal onClose={() => setSettingsOpen(false)} onCleared={() => showToast('Cache YouTube vidé')} onOpenEq={() => setEqOpen(true)} />}
      {eqOpen && <EqualizerModal onClose={() => setEqOpen(false)} />}
      {searchOpen && (
        <SearchModal onClose={() => setSearchOpen(false)}
          onPlayTrack={(list, i) => { setProfile(null); autoThemeRef.current = { tracks: list }; playAt(list, i); }}
          onPick={a => { setProfile(null); setView('home'); playAlbum(a); }}
          onArtist={ar => { setView('home'); openArtist(ar); }} />
      )}
      <PlaylistPicker onToast={showToast} />
      <div id="toast" className={toast ? 'show' : ''}>{toast}</div>
    </>
  );
}
