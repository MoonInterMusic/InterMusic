import { useEffect, useRef, useState } from 'react';
import { Play, Pause, Prev, Next, Heart } from './Icons';

const EMPTY = { track: null, playing: false, liked: false, time: 0, duration: 0, at: 0 };

export default function MiniPlayer() {
  const [state, setState] = useState(EMPTY);
  const barRef = useRef(null);

  useEffect(() => {
    document.documentElement.classList.add('mini-mode');
    const off = window.api?.onMiniState?.(s => setState(s || EMPTY));
    // The push from the main process can arrive before React mounts: ask for the current state too.
    window.api?.getMiniState?.().then(s => s && setState(s)).catch(() => {});
    return off;
  }, []);

  // Extrapolate the progress bar between state updates.
  useEffect(() => {
    let raf = 0;
    const tick = () => {
      const { time = 0, duration = 0, at = 0, playing } = state;
      const t = playing && at ? time + (Date.now() - at) / 1000 : time;
      if (barRef.current) barRef.current.style.setProperty('--p', `${duration > 0 ? Math.min(100, (t / duration) * 100) : 0}%`);
      if (playing) raf = requestAnimationFrame(tick);
    };
    tick();
    return () => cancelAnimationFrame(raf);
  }, [state]);

  const act = a => window.api?.sendMiniAction?.(a);
  const { track, playing, liked } = state;

  return (
    <div className={`mini-pill${playing ? ' is-playing' : ''}`}>
      {track?.imgUrl && <img className="mini-bg" src={track.imgUrl} alt="" aria-hidden="true" />}

      <button className="mini-info" onClick={() => act('restore')} title="Agrandir InterMusic">
        <div className="mini-art">
          {track?.imgUrl && <img src={track.imgUrl} alt="" />}
        </div>
        <div className="mini-text">
          <div className="mini-name">{track?.name || 'InterMusic'}</div>
          <div className="mini-artist">
            {playing && (
              <span className="mini-eq" aria-hidden="true"><i /><i /><i /></span>
            )}
            <span>{track ? track.artist : 'Aucune lecture'}</span>
          </div>
        </div>
      </button>

      <div className="mini-ctrls">
        <button className={`mini-btn mini-like${liked ? ' on' : ''}`} onClick={() => act('like')} aria-label="Ma liste">
          <Heart on={liked} size={15} />
        </button>
        <button className="mini-btn" onClick={() => act('prev')} aria-label="Précédent">
          <Prev size={15} />
        </button>
        <button className="mini-play" onClick={() => act('toggle')} aria-label={playing ? 'Pause' : 'Lecture'}>
          {playing ? <Pause size={16} /> : <Play size={16} />}
        </button>
        <button className="mini-btn" onClick={() => act('next')} aria-label="Suivant">
          <Next size={15} />
        </button>
      </div>

      <div className="mini-progress" aria-hidden="true"><div ref={barRef} /></div>
    </div>
  );
}
