import { useEffect, useRef } from 'react';
import { fmt } from '../api';

const total = list => list.reduce((s, t) => s + (t?.duration || 0), 0);
const fmtLong = s => {
  const m = Math.round(s / 60);
  return m >= 60 ? `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, '0')}` : `${m} min`;
};

export default function NowPlaying({ track, open, onToggle, queue, index, onPick, playing }) {
  const curRef = useRef(null);
  const upcoming = queue.slice(index + 1);
  // One album (same cover everywhere): covers add nothing, keep the list clean.
  const sameCover = queue.length > 1 && queue.every(t => t.imgUrl === queue[0].imgUrl);

  useEffect(() => {
    // Scroll only the list (scrollIntoView would also move the page behind the panel).
    const li = curRef.current;
    if (open && li?.parentElement) li.parentElement.scrollTop = li.offsetTop - li.parentElement.offsetTop - li.parentElement.clientHeight / 2 + li.clientHeight / 2;
  }, [open, index]);

  return (
    <aside id="now" className={`${track ? 'on' : ''}${open ? ' open' : ''}`} aria-label="File d'attente">
      <header className="now-head">
        <div>
          <h3 className="now-title">File d'attente</h3>
          <span className="now-meta">
            {upcoming.length ? `${upcoming.length} à suivre · ${fmtLong(total(upcoming))}` : 'Rien à suivre'}
          </span>
        </div>
        <button className="now-close" onClick={onToggle} aria-label="Fermer">
          <svg width="14" height="14" viewBox="0 0 14 14"><path d="M3 3l8 8M11 3l-8 8" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" /></svg>
        </button>
      </header>

      {track && (
        <div className="now-current">
          <img src={track.imgUrl} alt="" />
          <div className="now-current-text">
            <span className={`now-kicker${playing ? ' on' : ''}`}>
              {playing && <span className="eq" aria-hidden="true"><i /><i /><i /></span>}
              {playing ? 'En lecture' : 'En pause'}
            </span>
            <span className="now-current-name">{track.name}</span>
            <span className="now-current-artist">{track.artist}{track.album ? ` · ${track.album}` : ''}</span>
          </div>
        </div>
      )}

      {open && (
        <ol className={`now-queue${sameCover ? ' no-cover' : ''}`}>
          {queue.map((t, i) => (
            <li
              key={t.id + i}
              ref={i === index ? curRef : null}
              className={i === index ? 'cur' : i < index ? 'past' : ''}
              onClick={() => onPick(i)}
            >
              <span className="q-num">
                {i === index && playing ? <span className="eq" aria-hidden="true"><i /><i /><i /></span> : i + 1}
              </span>
              {!sameCover && <img src={t.imgUrl} alt="" loading="lazy" />}
              <div className="q-text">
                <div className="q-name">{t.name}</div>
                <div className="q-artist">{t.artist}</div>
              </div>
              <span className="q-dur">{fmt(t.duration)}</span>
            </li>
          ))}
        </ol>
      )}
    </aside>
  );
}
