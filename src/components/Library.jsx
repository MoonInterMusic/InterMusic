import { useMemo, useState } from 'react';
import TrackList from './TrackList';
import { Play, Shuffle } from './Icons';

const durationOf = tracks => tracks.reduce((s, t) => s + (t?.duration || 0), 0);
export const fmtTotal = s => {
  const m = Math.round(s / 60);
  if (!m) return '';
  return m >= 60 ? `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, '0')}` : `${m} min`;
};
const plural = (n, w) => `${n} ${w}${n > 1 ? 's' : ''}`;

// Cover from the playlist's own tracks: 2x2 mosaic when there are 4 different covers.
export function PlaylistCover({ pl, className = '' }) {
  const covers = useMemo(() => {
    const seen = new Set();
    const out = [];
    for (const t of pl.tracks || []) {
      if (t.imgUrl && !seen.has(t.imgUrl)) { seen.add(t.imgUrl); out.push(t.imgUrl); }
      if (out.length === 4) break;
    }
    return out;
  }, [pl.tracks]);
  if (covers.length === 4) {
    return <div className={`lib-cover mosaic ${className}`}>{covers.map(c => <img key={c} src={c} alt="" loading="lazy" />)}</div>;
  }
  const one = covers[0] || pl.imgUrl;
  return <div className={`lib-cover ${className}`}>{one ? <img src={one} alt="" loading="lazy" /> : <span className="lib-cover-empty" />}</div>;
}

export function LibraryView({ liked, current, playing, onOpenPlaylist, onPlayAlbum, onPlayTracks, onReorderTracks, onImport, onToggleAlbum }) {
  const [filter, setFilter] = useState('all');
  const { playlist, album, track } = liked;
  const empty = !playlist.length && !album.length && !track.length;
  const show = k => filter === 'all' || filter === k;
  const tabs = [['all', 'Tout'], ['playlist', 'Playlists', playlist.length], ['album', 'Albums', album.length], ['track', 'Titres', track.length]];

  return (
    <main className="view lib">
      <header className="lib-head">
        <div>
          <span className="section-kicker">Sur cet ordi</span>
          <h1 className="lib-title">Ma liste</h1>
          {!empty && (
            <p className="lib-sum">{[plural(playlist.length, 'playlist'), plural(album.length, 'album'), plural(track.length, 'titre')].join(' · ')}</p>
          )}
        </div>
        <button className="btn ghost lib-import" onClick={onImport}>
          <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round"><path d="M12 4v11" /><path d="m7 10 5 5 5-5" /><path d="M5 20h14" /></svg>
          Importer une playlist
        </button>
      </header>

      {empty ? (
        <div className="lib-empty">
          <p className="lib-empty-title">Rien ici pour l'instant</p>
          <p className="lib-empty-sub">Clique sur ♡ à côté d'un morceau ou d'un album pour le garder, ou importe une playlist Deezer, Spotify ou YouTube.</p>
          <button className="btn primary" onClick={onImport}>Importer une playlist</button>
        </div>
      ) : (
        <>
          <div className="lib-tabs" role="tablist">
            {tabs.map(([id, label, n]) => (
              <button key={id} type="button" role="tab" aria-selected={filter === id}
                className={`lib-tab${filter === id ? ' active' : ''}`} onClick={() => setFilter(id)} disabled={n === 0}>
                {label}{n ? <em>{n}</em> : null}
              </button>
            ))}
          </div>

          {show('playlist') && playlist.length > 0 && (
            <section className="lib-sec">
              {filter === 'all' && <h2 className="lib-sec-title">Playlists</h2>}
              <div className="lib-grid">
                {playlist.map(pl => (
                  <button key={pl.id} type="button" className="lib-card" onClick={() => onOpenPlaylist(pl.id)}>
                    <div className="lib-card-art">
                      <PlaylistCover pl={pl} />
                      <span className="lib-card-play" onClick={e => { e.stopPropagation(); onPlayTracks(pl.tracks, false); }}><Play size={18} /></span>
                    </div>
                    <span className="lib-card-name">{pl.name}</span>
                    <span className="lib-card-sub">{plural(pl.tracks.length, 'titre')}{fmtTotal(durationOf(pl.tracks)) && ` · ${fmtTotal(durationOf(pl.tracks))}`}</span>
                  </button>
                ))}
              </div>
            </section>
          )}

          {show('album') && album.length > 0 && (
            <section className="lib-sec">
              {filter === 'all' && <h2 className="lib-sec-title">Albums</h2>}
              <div className="lib-grid">
                {album.map(a => (
                  <div key={a.id} className="lib-card">
                    <button type="button" className="lib-card-art" onClick={() => onPlayAlbum(a)}>
                      <div className="lib-cover"><img src={a.imgUrl} alt="" loading="lazy" /></div>
                      <span className="lib-card-play"><Play size={18} /></span>
                    </button>
                    <span className="lib-card-name">{a.name}</span>
                    <span className="lib-card-sub">
                      {a.artist}
                      <button type="button" className="lib-unsave" onClick={() => onToggleAlbum(a)}>Retirer</button>
                    </span>
                  </div>
                ))}
              </div>
            </section>
          )}

          {show('track') && track.length > 0 && (
            <section className="lib-sec">
              <div className="lib-sec-head">
                {filter === 'all' ? <h2 className="lib-sec-title">Titres aimés</h2> : <span />}
                <div className="lib-sec-actions">
                  <button className="lib-round" onClick={() => onPlayTracks(track, false)} aria-label="Écouter" title="Écouter"><Play size={16} /></button>
                  <button className="lib-icon" onClick={() => onPlayTracks(track, true)} aria-label="Lecture aléatoire" title="Lecture aléatoire"><Shuffle size={16} /></button>
                </div>
              </div>
              <TrackList tracks={track} currentId={current?.id} playing={playing}
                onPick={i => onPlayTracks(track.slice(i).concat(track.slice(0, i)), false)}
                onReorder={onReorderTracks} />
            </section>
          )}
        </>
      )}
    </main>
  );
}

export function PlaylistView({ pl, current, playing, onBack, onPlay, onPickTrack, onReorder, onRemoveTrack, onDelete }) {
  const [q, setQ] = useState('');
  const [confirm, setConfirm] = useState(false);
  const total = fmtTotal(durationOf(pl.tracks));
  const firstCover = pl.tracks.find(t => t.imgUrl)?.imgUrl || pl.imgUrl;

  // Filtering keeps the original positions so play / remove still target the right track.
  const shown = useMemo(() => {
    const needle = q.trim().toLowerCase();
    const all = pl.tracks.map((t, i) => ({ t, i }));
    return needle ? all.filter(({ t }) => `${t.name} ${t.artist} ${t.album || ''}`.toLowerCase().includes(needle)) : all;
  }, [pl.tracks, q]);
  const filtering = q.trim().length > 0;

  return (
    <main key={pl.id} className="view lib">
      <button type="button" className="lib-back" onClick={onBack}>
        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M15 18l-6-6 6-6" /></svg>
        Ma liste
      </button>

      <header className="pls-head">
        {firstCover && <div className="pls-tint" style={{ backgroundImage: `url('${firstCover}')` }} aria-hidden="true" />}
        <PlaylistCover pl={pl} className="pls-cover" />
        <div className="pls-meta">
          <span className="section-kicker">Playlist{pl.source ? ` · ${pl.source}` : ''}</span>
          <h1 className="pls-title">{pl.name}</h1>
          <span className="pls-count">{plural(pl.tracks.length, 'titre')}{total && ` · ${total}`}</span>
          <div className="pls-actions">
            <button className="lib-round big" onClick={() => onPlay(false)} disabled={!pl.tracks.length} aria-label="Écouter" title="Écouter"><Play size={20} /></button>
            <button className="lib-icon" onClick={() => onPlay(true)} disabled={!pl.tracks.length} aria-label="Lecture aléatoire" title="Lecture aléatoire"><Shuffle size={18} /></button>
            {confirm ? (
              <span className="pls-confirm">
                Supprimer cette playlist ?
                <button className="btn ghost lib-sm" onClick={() => setConfirm(false)}>Annuler</button>
                <button className="btn lib-sm lib-danger" onClick={onDelete}>Supprimer</button>
              </span>
            ) : (
              <button className="lib-icon" onClick={() => setConfirm(true)} aria-label="Supprimer la playlist" title="Supprimer la playlist">
                <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3" /></svg>
              </button>
            )}
          </div>
        </div>
      </header>

      {pl.tracks.length > 8 && (
        <div className="pls-filter">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><circle cx="11" cy="11" r="7" /><path d="m20 20-3.5-3.5" /></svg>
          <input type="search" value={q} onChange={e => setQ(e.target.value)} placeholder="Filtrer dans la playlist" />
          {filtering && <span className="pls-filter-n">{shown.length}</span>}
        </div>
      )}

      {filtering && !shown.length ? (
        <p className="lib-none">Aucun titre ne correspond à « {q.trim()} ».</p>
      ) : (
        <TrackList tracks={shown.map(x => x.t)} currentId={current?.id} playing={playing}
          onPick={i => onPickTrack(shown[i].i)}
          onReorder={filtering ? undefined : onReorder}
          onRemove={i => onRemoveTrack(shown[i].i)} />
      )}
    </main>
  );
}
