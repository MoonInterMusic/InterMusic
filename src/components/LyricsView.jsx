import { useEffect, useMemo, useRef, useState } from 'react';
import { fetchLyrics, fmt } from '../api';
import { Close } from './Icons';
import useSettings, { updateSettings } from '../useSettings';

function parseLrc(lrc) {
  if (!lrc) return [];
  const lines = [];
  for (const raw of lrc.split('\n')) {
    const matches = [...raw.matchAll(/\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]/g)];
    if (!matches.length) continue;
    const text = raw.replace(/\[[^\]]*\]/g, '').trim();
    for (const m of matches) {
      const ms = m[3] ? Number(m[3].padEnd(3, '0')) : 0;
      const time = Number(m[1]) * 60 + Number(m[2]) + ms / 1000;
      lines.push({ time, text: text || '···' });
    }
  }
  return lines.sort((a, b) => a.time - b.time);
}

export default function LyricsView({ open, track, yt, onClose, onArtist }) {
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(false);
  const [discFront, setDiscFront] = useState(false);
  const [swapped, setSwapped] = useState(false);
  const [offset, setOffset] = useState(0);
  const [now, setNow] = useState(0);
  const clockRef = useRef({ t: 0, at: 0 });
  const settings = useSettings();
  const playDur = Math.round(yt.duration || 0);
  const activeRef = useRef(null);
  const scrollRef = useRef(null);
  const discRotRef = useRef(null);
  const angleRef = useRef(0);
  const scrubVelRef = useRef(0);

  useEffect(() => {
    if (!open || !track) return;
    let cancelled = false;
    setLoading(true);
    setData(null);
    setOffset(Number(localStorage.getItem('intermusic-lyrics-offset:' + track.id)) || 0);
    fetchLyrics({ ...track, duration: playDur || track.duration })
      .then(res => { if (!cancelled) setData(res); })
      .catch(() => { if (!cancelled) setData(null); })
      .finally(() => { if (!cancelled) setLoading(false); });
    return () => { cancelled = true; };
  }, [open, track?.id, track?.name, track?.artist, playDur]);

  // Player reports time every ~250-400 ms: extrapolate between reports so lines switch on time.
  // Clock read straight from the audio element every frame (no 250 ms timeupdate steps),
  // re-rendering ~30 times a second at most.
  useEffect(() => {
    setNow(yt.getTime ? yt.getTime() : yt.time);
    if (!open || !yt.playing) return;
    let raf = 0, last = 0;
    const tick = ts => {
      if (ts - last > 33) { last = ts; setNow(yt.getTime ? yt.getTime() : yt.time); }
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [open, yt.playing, yt.playing ? 0 : yt.time]);
  const t = now + 0.1 + offset;
  // The manual offset is remembered per track.
  const offsetFor = useRef(null);
  useEffect(() => {
    if (!track?.id) return;
    // First run for a new track: its saved offset is being loaded, nothing to save yet.
    if (offsetFor.current !== track.id) { offsetFor.current = track.id; return; }
    const k = 'intermusic-lyrics-offset:' + track.id;
    if (offset) localStorage.setItem(k, String(offset)); else localStorage.removeItem(k);
  }, [offset, track?.id]);

  useEffect(() => {
    if (!open) return;
    const onKey = e => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  useEffect(() => {
    if (!open) return;
    const onScrub = e => {
      const d = Number(e.detail) || 0;
      scrubVelRef.current = Math.max(-1400, Math.min(1400, scrubVelRef.current + d * 4500));
    };
    window.addEventListener('intermusic-scrub', onScrub);
    let raf = 0;
    let last = performance.now();
    const tick = now => {
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      const base = yt.playing && !settings.reduceMotion ? 80 : 0;
      const vel = base + scrubVelRef.current;
      scrubVelRef.current *= 0.88;
      if (Math.abs(scrubVelRef.current) < 1) scrubVelRef.current = 0;
      if (vel !== 0 && discRotRef.current) {
        angleRef.current = (angleRef.current + vel * dt) % 360;
        discRotRef.current.style.transform = `rotate(${angleRef.current.toFixed(2)}deg)`;
      }
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('intermusic-scrub', onScrub);
    };
  }, [open, yt.playing, settings.reduceMotion]);

  const synced = useMemo(() => parseLrc(data?.synced), [data?.synced]);
  const plainLines = useMemo(
    () => (data?.plain ? data.plain.split('\n') : []),
    [data?.plain]
  );

  const activeIdx = useMemo(() => {
    if (!synced.length) return -1;
    let idx = -1;
    for (let i = 0; i < synced.length; i++) {
      if (synced[i].time <= t) idx = i;
      else break;
    }
    return idx;
  }, [synced, t]);

  useEffect(() => {
    if (!open || activeIdx < 0 || !activeRef.current) return;
    activeRef.current.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }, [open, activeIdx]);

  if (!open || !track) return null;

  const totalDur = yt.duration || track.duration || 0;
  const anim = settings.lyricsAnim === 'polaris' ? 'polaris' : 'classic';

  return (
    <section className={`lv${yt.playing ? ' is-playing' : ''} anim-${anim}`} aria-label="Paroles en plein écran">
      <div className="lv-bg" aria-hidden="true">
        {track.imgUrl && <img key={track.imgUrl} src={track.imgUrl} alt="" />}
      </div>
      <div className="lv-top">
        <button className="lv-close" onClick={onClose}>
          <Close size={16} />
          <span>Fermer</span>
        </button>
        <div className="lv-controls">
          <div className="lv-anim-switch" role="group" aria-label="Animation des paroles">
            <button
              type="button"
              className={`lv-anim-btn${anim === 'classic' ? ' active' : ''}`}
              onClick={() => updateSettings({ lyricsAnim: 'classic' })}
            >
              Classique
            </button>
            <button
              type="button"
              className={`lv-anim-btn${anim === 'polaris' ? ' active' : ''}`}
              onClick={() => updateSettings({ lyricsAnim: 'polaris' })}
            >
              Polaris Mono
            </button>
          </div>
          {synced.length > 0 && (
            <div className="lv-anim-switch" role="group" aria-label="Décalage des paroles">
              <button type="button" className="lv-anim-btn" title="Paroles plus tôt" onClick={() => setOffset(o => +(o + 0.25).toFixed(2))}>−</button>
              <button type="button" className="lv-anim-btn" title="Réinitialiser le décalage" onClick={() => setOffset(0)}>
                {offset > 0 ? '+' : ''}{offset.toFixed(2)} s
              </button>
              <button type="button" className="lv-anim-btn" title="Paroles plus tard" onClick={() => setOffset(o => +(o - 0.25).toFixed(2))}>+</button>
            </div>
          )}
          <div className="lv-badge">
            {yt.playing && <span className="lv-dot" aria-hidden="true" />}
            {synced.length > 0 ? 'Paroles synchronisées' : plainLines.length > 0 ? 'Paroles non synchronisées' : 'Paroles'}
          </div>
        </div>
      </div>

      <div className="lv-grid">
        <div className="lv-left">
          <button
            type="button"
            className={`lv-stage${yt.playing ? ' spin' : ''}${discFront ? ' disc-front' : ''}${swapped ? ' swapped' : ''}`}
            onClick={() => { setSwapped(true); setDiscFront(f => !f); }}
            title={discFront ? 'Mettre la pochette en avant' : 'Mettre le vinyle en avant'}
          >
            <div className="lv-disc" aria-hidden="true">
              <div className="lv-disc-rot" ref={discRotRef}>
                <div className="lv-disc-label">
                  {track.imgUrl && <img src={track.imgUrl} alt="" />}
                  <span className="lv-spindle" />
                </div>
              </div>
            </div>
            <div className="lv-sleeve">
              {track.imgUrl && <img src={track.imgUrl} alt={track.name} />}
            </div>
          </button>

          <div className="lv-meta">
            <h1 className="lv-title">{track.name}</h1>
            <button className="lv-artist" onClick={() => { onClose(); onArtist(); }}>
              {track.artist}
            </button>
            {track.album && <p className="lv-album">{track.album}</p>}
          </div>
        </div>

        <div className="lv-right" ref={scrollRef}>
          {loading ? (
            <div className="lv-skel">
              {Array.from({ length: 10 }, (_, i) => (
                <div key={i} className="skel lv-skel-line" style={{ width: `${52 + ((i * 19) % 38)}%` }} />
              ))}
            </div>
          ) : synced.length > 0 ? (
            <div className={`lv-lines lv-lines-${anim}`}>
              {synced.map((line, i) => {
                const state = i === activeIdx ? 'cur' : i < activeIdx ? 'past' : 'next';
                let content = line.text;
                if (i === activeIdx) {
                  const nextTime = synced[i + 1]?.time ?? (totalDur > line.time ? totalDur : line.time + 4);
                  const dur = Math.max(0.6, nextTime - line.time);
                  const prog = Math.max(0, Math.min(1, (t - line.time) / dur));
                  if (anim === 'polaris') {
                    const chars = [...line.text];
                    const litCount = Math.max(1, Math.round(chars.length * Math.min(1, prog * 1.08)));
                    content = (
                      <span className="lv-polaris-line">
                        <span className="lv-polaris-lit">{chars.slice(0, litCount).join('')}</span>
                        <span className="lv-polaris-cursor" aria-hidden="true">▋</span>
                        <span className="lv-polaris-dim">{chars.slice(litCount).join('')}</span>
                      </span>
                    );
                  } else {
                    const words = line.text.split(/\s+/).filter(Boolean);
                    const totalChars = words.reduce((s, w) => s + w.length, 0) || 1;
                    let acc = 0;
                    content = words.map((w, wi) => {
                      const start = (acc / totalChars) * 0.92;
                      acc += w.length;
                      const end = Math.max(start + 0.04, (acc / totalChars) * 0.92);
                      const wp = Math.max(0, Math.min(1, (prog - start) / (end - start)));
                      const cls = wp >= 0.98 ? 'lv-word lit' : wp > 0 ? 'lv-word now' : 'lv-word';
                      return (
                        <span key={wi}>
                          <span className={cls} style={{ '--wp': `${(wp * 100).toFixed(1)}%` }}>{w}</span>
                          {wi < words.length - 1 ? ' ' : ''}
                        </span>
                      );
                    });
                  }
                }
                return (
                  <button
                    key={`${line.time}-${i}`}
                    ref={i === activeIdx ? activeRef : null}
                    className={`lv-line ${state}`}
                    onClick={() => totalDur > 0 && yt.seek(Math.min(1, line.time / totalDur))}
                  >
                    {anim === 'polaris' && <span className="lv-ts">{fmt(line.time)}</span>}
                    <span>{content}</span>
                  </button>
                );
              })}
            </div>
          ) : plainLines.length > 0 ? (
            <div className={`lv-lines plain lv-lines-${anim}`}>
              {plainLines.map((line, i) => (
                <p key={i} className={line.trim() ? 'lv-plain' : 'lv-gap'}>{line}</p>
              ))}
            </div>
          ) : (
            <div className="lv-empty">
              <p className="lv-empty-title">
                {data?.instrumental ? 'Morceau instrumental' : 'Paroles indisponibles'}
              </p>
              <p className="lv-empty-sub">
                {data?.instrumental
                  ? 'Ce titre ne contient pas de paroles.'
                  : 'Aucune transcription trouvée dans la base LRCLIB pour ce titre.'}
              </p>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}
