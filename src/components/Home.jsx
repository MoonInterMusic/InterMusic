import { useEffect, useMemo, useRef, useState } from 'react';
import useHistory, { recentTracks, topArtists } from '../useHistory';
import { buildMixes, cachedMixes } from '../mixes';
import { Play, FlowIcon } from './Icons';

const greeting = () => {
  const h = new Date().getHours();
  if (h < 5) return 'Bonne nuit';
  if (h < 12) return 'Bonjour';
  if (h < 18) return 'Bon après-midi';
  return 'Bonsoir';
};
const today = () => new Date().toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' });

function Mosaic({ covers }) {
  const c = covers.filter(Boolean);
  if (c.length >= 4) {
    return <div className="mix-mosaic">{c.slice(0, 4).map((src, i) => <img key={i} src={src} alt="" loading="lazy" />)}</div>;
  }
  return <div className="mix-mosaic one">{c[0] && <img src={c[0]} alt="" loading="lazy" />}</div>;
}

function MixCard({ mix, big, onPlay }) {
  return (
    <button type="button" className={`mix-card${big ? ' big' : ''}${mix.kind === 'discover' ? ' discover' : ''}`} onClick={() => onPlay(mix)}>
      <div className="mix-cover">
        <Mosaic covers={mix.covers} />
        <div className="mix-shade" />
        <span className="mix-tag">{mix.kind === 'discover' ? 'Nouveau pour toi' : `${mix.tracks.length} titres`}</span>
        <span className="mix-name">{mix.title}</span>
        <span className="mix-play"><Play size={big ? 22 : 18} /></span>
      </div>
      <span className="mix-sub">{mix.subtitle}</span>
    </button>
  );
}

export default function Home({ currentId, playing, onPlayTrack, onPlayMix, onFlow, flowLoading, children }) {
  const history = useHistory();
  const recent = useMemo(() => recentTracks(history, 6), [history]);
  const favs = useMemo(() => topArtists(history, 3), [history]);
  const [mixes, setMixes] = useState(() => cachedMixes(history) || []);
  const [building, setBuilding] = useState(false);
  const buildingRef = useRef(false);

  const rebuild = async (force = false) => {
    if (buildingRef.current || history.length < 3) return;
    if (!force) {
      const c = cachedMixes(history);
      if (c) { setMixes(c); return; }
    }
    buildingRef.current = true;
    setBuilding(true);
    try { setMixes(await buildMixes(history)); } catch {} finally {
      buildingRef.current = false;
      setBuilding(false);
    }
  };

  // Recompute only when the favourite artists change (the cache keys on them), not on every play.
  const sig = favs.map(a => a.name).join('|');
  useEffect(() => { rebuild(); }, [sig]);

  const hasHistory = history.length >= 3;

  return (
    <main className="view home">
      <header className="home-head">
        <div className="home-hello">
          <span className="section-kicker">{today()}</span>
          <h1 className="home-title">{greeting()}<span className="home-dot">.</span></h1>
          <p className="home-sub">
            {favs.length
              ? <>Tu écoutes beaucoup {favs.map((a, i) => <span key={a.name}>{i > 0 && (i === favs.length - 1 ? ' et ' : ', ')}<b>{a.name}</b></span>)} en ce moment.</>
              : 'Lance un morceau, InterMusic apprend tes goûts au fil de tes écoutes.'}
          </p>
        </div>
        <button className="hero-flow home-flow" onClick={onFlow} disabled={flowLoading} title="Mix infini adapté à tes goûts">
          <FlowIcon size={18} />
          <span>{flowLoading ? 'Préparation…' : 'Lancer mon Flow'}</span>
        </button>
      </header>

      {recent.length > 0 && (
        <section className="quick" aria-label="Récemment écoutés">
          {recent.map((t, i) => (
            <button key={t.id} type="button" className={`quick-tile${t.id === currentId ? ' cur' : ''}`} onClick={() => onPlayTrack(recent, i)}>
              <img src={t.imgUrl} alt="" loading="lazy" />
              <span className="quick-text">
                <span className="quick-name">{t.name}</span>
                <span className="quick-artist">{t.artist}</span>
              </span>
              <span className="quick-play">
                {t.id === currentId && playing ? <span className="eq" aria-hidden="true"><i /><i /><i /></span> : <Play size={14} />}
              </span>
            </button>
          ))}
        </section>
      )}

      <section className="section" id="mix">
        <header className="section-head">
          <div className="section-head-l">
            <span className="section-kicker">Fait pour toi</span>
            <h2 className="section-title">Tes mix</h2>
          </div>
          {hasHistory && (
            <button type="button" className="btn ghost mix-refresh" onClick={() => rebuild(true)} disabled={building}>
              {building ? 'Mélange en cours…' : 'Nouveau mélange'}
            </button>
          )}
        </header>
        {!hasHistory ? (
          <div className="mix-empty">
            <div className="mix-empty-art" aria-hidden="true"><span /><span /><span /><span /></div>
            <div>
              <p className="mix-empty-title">Tes mix arrivent bientôt</p>
              <p className="mix-empty-sub">Écoute quelques titres : InterMusic regarde ce que tu écoutes sur cet ordi et te prépare des mix avec tes artistes et des découvertes proches de tes goûts.</p>
            </div>
          </div>
        ) : building && !mixes.length ? (
          <div className="mix-grid">
            {Array.from({ length: 5 }, (_, i) => (
              <div key={i} className={`mix-card${i === 0 ? ' big' : ''}`}><div className="skel mix-cover" /><div className="skel skel-line" style={{ width: '70%' }} /></div>
            ))}
          </div>
        ) : (
          <div className="mix-grid">
            {mixes.slice(0, 5).map((m, i) => <MixCard key={m.id} mix={m} big={i === 0} onPlay={onPlayMix} />)}
          </div>
        )}
      </section>

      {children}
    </main>
  );
}
