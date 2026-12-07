import { useState, useRef, useEffect } from 'react';
import { fmt } from '../api';
import { Play, Pause, Prev, Next, Queue, Volume, Heart, LyricsIcon, Plus, EqSliders } from './Icons';
import useList, { openPlaylistPicker } from '../useList';
import useSettings from '../useSettings';
import { playScrub } from '../scrubSound';

export default function Player({ track, yt, onPrev, onNext, hasNext, panel, onPanel, lyrics, onLyrics, eqOpen, onEq, onArtist }) {
  // Volume survives restarts; a click on the speaker mutes / restores the previous level.
  const [vol, setVolState] = useState(() => {
    const v = Number(localStorage.getItem('intermusic-volume'));
    return Number.isFinite(v) && localStorage.getItem('intermusic-volume') !== null ? Math.max(0, Math.min(100, v)) : 80;
  });
  const lastVol = useRef(vol || 80);
  const setVol = v => {
    const n = Math.max(0, Math.min(100, Math.round(v)));
    setVolState(n);
    yt.setVolume(n);
    if (n > 0) lastVol.current = n;
    try { localStorage.setItem('intermusic-volume', String(n)); } catch {}
  };
  useEffect(() => { yt.setVolume(vol); }, []);

  // Wheel over the volume changes it without scrolling the page (React wheel listeners are passive).
  const volRef = useRef(null);
  const wheelRef = useRef(null);
  wheelRef.current = e => { e.preventDefault(); setVol(vol + (e.deltaY < 0 ? 5 : -5)); };
  useEffect(() => {
    const el = volRef.current;
    if (!el) return;
    const fn = e => wheelRef.current(e);
    el.addEventListener('wheel', fn, { passive: false });
    return () => el.removeEventListener('wheel', fn);
  }, []);
  const [dragRatio, setDragRatio] = useState(null);
  const { has, toggle } = useList();
  const settings = useSettings();
  const barRef = useRef(null);
  const lastSeek = useRef(0);
  const prevRatio = useRef(0);

  const liked = track && has('track', track.id);
  const totalDur = yt.duration || track?.duration || 0;
  const ytRatio = totalDur ? Math.min(1, yt.time / totalDur) : 0;
  const ratio = dragRatio !== null ? dragRatio : ytRatio;

  const ratioFromClientX = x => {
    const r = barRef.current?.getBoundingClientRect();
    if (!r || !r.width) return 0;
    return Math.max(0, Math.min(1, (x - r.left) / r.width));
  };

  function onPointerDown(e) {
    if (!track || !totalDur) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    const r = ratioFromClientX(e.clientX);
    prevRatio.current = r;
    setDragRatio(r);
    yt.seek(r);
  }

  function onPointerMove(e) {
    if (dragRatio === null) return;
    const r = ratioFromClientX(e.clientX);
    const delta = r - prevRatio.current;
    prevRatio.current = r;
    setDragRatio(r);
    if (settings.scrubSound) playScrub(delta);
    window.dispatchEvent(new CustomEvent('intermusic-scrub', { detail: delta }));
    const now = performance.now();
    if (now - lastSeek.current > 80) {
      lastSeek.current = now;
      yt.seek(r);
    }
  }

  function onPointerUp(e) {
    if (dragRatio === null) return;
    const r = ratioFromClientX(e.clientX);
    yt.seek(r);
    setDragRatio(null);
    try { e.currentTarget.releasePointerCapture(e.pointerId); } catch {}
  }

  return (
    <div id="player" className={track ? 'on' : ''}>
      {track?.imgUrl && <div className="pl-tint" style={{ backgroundImage: `url('${track.imgUrl}')` }} aria-hidden="true" />}
      <div className="pl-track">
        <button className="pl-art" onClick={onLyrics} disabled={!track} aria-label="Afficher les paroles" title="Paroles">
          {track && <img src={track.imgUrl} alt="" />}
        </button>
        <div className="pl-text">
          {track
            ? <button className="pl-name pl-title-btn" onClick={onLyrics} title="Ouvrir les paroles">{track.name}</button>
            : <div className="pl-name">Choisis un morceau</div>}
          {track
            ? <button className="pl-artist pl-link" onClick={onArtist} title={`Voir le profil de ${track.artist}`}>{track.artist}</button>
            : <div className="pl-artist">Morceaux complets, gratuits, sans compte</div>}
        </div>
        {track && (
          <>
            <button className={`like${liked ? ' on' : ''}`} onClick={() => toggle('track', track)} aria-label="Ma liste" title="J'aime">
              <Heart on={liked} />
            </button>
            <button className="like" onClick={() => openPlaylistPicker(track)} aria-label="Ajouter à une playlist" title="Ajouter à une playlist">
              <Plus size={16} />
            </button>
          </>
        )}
      </div>

      <div className="pl-center">
        <div className="pl-ctrls">
          <button className="pl-btn" onClick={onPrev} disabled={!track} aria-label="Précédent"><Prev /></button>
          <button
            className={`pl-play${yt.playing ? ' is-playing' : ''}${yt.buffering ? ' loading' : ''}`}
            onClick={yt.toggle}
            disabled={!track}
            aria-label={yt.playing ? 'Pause' : 'Lecture'}
          >
            <span className="pl-play-morph" aria-hidden="true">
              <span className="pl-ico pl-ico-play"><Play size={20} /></span>
              <span className="pl-ico pl-ico-pause"><Pause size={20} /></span>
            </span>
          </button>
          <button className="pl-btn" onClick={onNext} disabled={!hasNext} aria-label="Suivant"><Next /></button>
        </div>
        <div className="pl-progress">
          <span>{fmt(dragRatio !== null ? dragRatio * totalDur : yt.time)}</span>
          <div
            ref={barRef}
            className={`pl-bar${dragRatio !== null ? ' scrubbing' : ''}`}
            onPointerDown={onPointerDown}
            onPointerMove={onPointerMove}
            onPointerUp={onPointerUp}
            onPointerCancel={onPointerUp}
          >
            <div className="pl-fill" style={{ width: `${ratio * 100}%` }} />
          </div>
          <span>{fmt(totalDur)}</span>
        </div>
      </div>

      <div className="pl-right">
        <div className="pl-vol" ref={volRef}>
          <button type="button" className="pl-btn pl-mute" onClick={() => setVol(vol ? 0 : lastVol.current)}
            aria-label={vol ? 'Couper le son' : 'Rétablir le son'} title={vol ? 'Couper le son' : 'Rétablir le son'}>
            <Volume size={18} level={vol === 0 ? 0 : vol < 50 ? 1 : 2} />
          </button>
          <input type="range" min="0" max="100" value={vol} aria-label="Volume" title={`Volume ${vol} %`}
            style={{ '--v': `${vol}%` }}
            onChange={e => setVol(+e.target.value)} />
        </div>
        <button className={`pl-btn${eqOpen || (settings.eqEnabled !== false && (settings.eq || []).some(v => v !== 0)) ? ' active' : ''}`} onClick={onEq} aria-label="Égaliseur" title="Égaliseur">
          <EqSliders size={18} />
        </button>
        <button className={`pl-btn${lyrics ? ' active' : ''}`} onClick={onLyrics} disabled={!track} aria-label="Paroles" title="Paroles">
          <LyricsIcon size={18} />
        </button>
        <button className={`pl-btn${panel ? ' active' : ''}`} onClick={onPanel} aria-label="File d'attente" title="File d'attente"><Queue /></button>
      </div>
    </div>
  );
}
