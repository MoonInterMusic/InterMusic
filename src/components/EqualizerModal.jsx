import { useEffect, useMemo, useRef, useState } from 'react';
import useSettings, { updateSettings } from '../useSettings';
import { FREQS, LABELS, MAX_DB, PRESETS, ZERO, normalizeEq, responseDb } from '../eq';

// Graph geometry (SVG user units).
const W = 600, H = 180, PAD_X = 14, PAD_Y = 14;
const F_MIN = 20, F_MAX = 20000, DB_RANGE = 15;
const xOf = f => PAD_X + ((Math.log10(f) - Math.log10(F_MIN)) / (Math.log10(F_MAX) - Math.log10(F_MIN))) * (W - 2 * PAD_X);
const yOf = db => H / 2 - (db / DB_RANGE) * (H / 2 - PAD_Y);
const dbOfY = y => ((H / 2 - y) / (H / 2 - PAD_Y)) * DB_RANGE;
const CURVE_FREQS = Array.from({ length: 160 }, (_, i) => F_MIN * (F_MAX / F_MIN) ** (i / 159));
const GRID_F = [50, 100, 200, 500, 1000, 2000, 5000, 10000];
const GRID_LBL = { 100: '100', 1000: '1k', 10000: '10k' };
const fmtDb = v => `${v > 0 ? '+' : ''}${Number.isInteger(v) ? v : v.toFixed(1)}`;

function Spectrum({ on }) {
  const ref = useRef(null);
  useEffect(() => {
    const cv = ref.current;
    if (!cv) return;
    const ctx = cv.getContext('2d');
    let raf = 0;
    let bins = null;
    const draw = () => {
      raf = requestAnimationFrame(draw);
      const an = window.__imAnalyser;
      const dpr = window.devicePixelRatio || 1;
      const w = cv.clientWidth * dpr, h = cv.clientHeight * dpr;
      if (cv.width !== w || cv.height !== h) { cv.width = w; cv.height = h; }
      ctx.clearRect(0, 0, w, h);
      if (!an || !on) return;
      if (!bins || bins.length !== an.frequencyBinCount) bins = new Uint8Array(an.frequencyBinCount);
      an.getByteFrequencyData(bins);
      const nyq = an.context.sampleRate / 2;
      const accent = getComputedStyle(cv).getPropertyValue('--accent').trim() || '#e5484d';
      ctx.fillStyle = accent;
      ctx.globalAlpha = 0.22;
      ctx.beginPath();
      ctx.moveTo(0, h);
      for (let i = 1; i < bins.length; i++) {
        const f = (i / bins.length) * nyq;
        if (f < F_MIN) continue;
        if (f > F_MAX) break;
        const x = (xOf(f) / W) * w;
        const y = h - (bins[i] / 255) * h * 0.9;
        ctx.lineTo(x, y);
      }
      ctx.lineTo(w, h);
      ctx.closePath();
      ctx.fill();
    };
    raf = requestAnimationFrame(draw);
    return () => cancelAnimationFrame(raf);
  }, [on]);
  return <canvas ref={ref} className="eq-spectrum" aria-hidden="true" />;
}

export default function EqualizerModal({ onClose }) {
  const s = useSettings();
  const eq = useMemo(() => normalizeEq(s.eq), [s.eq]);
  const on = s.eqEnabled !== false;
  const preamp = Number(s.eqPreamp) || 0;
  const svgRef = useRef(null);
  const [drag, setDrag] = useState(-1);

  useEffect(() => {
    const esc = e => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', esc);
    return () => window.removeEventListener('keydown', esc);
  }, [onClose]);

  const curve = useMemo(() => {
    const db = responseDb(on ? eq : ZERO, on ? preamp : 0, CURVE_FREQS);
    const pts = CURVE_FREQS.map((f, i) => `${xOf(f).toFixed(1)},${yOf(Math.max(-DB_RANGE, Math.min(DB_RANGE, db[i]))).toFixed(1)}`);
    const line = `M ${pts.join(' L ')}`;
    return { line, area: `${line} L ${xOf(F_MAX)},${yOf(0)} L ${xOf(F_MIN)},${yOf(0)} Z` };
  }, [eq, preamp, on]);

  const setBand = (idx, val) => {
    const next = [...eq];
    next[idx] = Math.max(-MAX_DB, Math.min(MAX_DB, Math.round(val * 2) / 2));
    updateSettings({ eq: next, eqEnabled: true });
  };

  // Drag a node vertically on the graph to set its band.
  const onPointerMove = e => {
    if (drag < 0 || !svgRef.current) return;
    const r = svgRef.current.getBoundingClientRect();
    setBand(drag, dbOfY(((e.clientY - r.top) / r.height) * H));
  };

  const activePreset = on ? PRESETS.find(p => p.vals.every((v, i) => v === eq[i]))?.name : null;

  return (
    <div className="modal-back" onMouseDown={e => e.target === e.currentTarget && onClose()}>
      <div className="modal eq-modal" role="dialog" aria-label="Égaliseur">
        <div className="st-head">
          <div className="eq-title-row">
            <h3 className="modal-title">Égaliseur</h3>
            <button
              type="button"
              className={`eq-power${on ? ' on' : ''}`}
              onClick={() => updateSettings({ eqEnabled: !on })}
              aria-pressed={on}
            >
              {on ? 'Actif' : 'Désactivé'}
            </button>
          </div>
          <div className="eq-head-actions">
            <button type="button" className="btn ghost" onClick={() => updateSettings({ eq: [...ZERO], eqPreamp: 0, eqEnabled: true })}>
              Réinitialiser
            </button>
            <button className="btn ghost" onClick={onClose}>Fermer</button>
          </div>
        </div>

        <div className={`eq-graph${on ? '' : ' off'}`}>
          <Spectrum on={on} />
          <svg
            ref={svgRef}
            viewBox={`0 0 ${W} ${H}`}
            preserveAspectRatio="none"
            onPointerMove={onPointerMove}
            onPointerUp={() => setDrag(-1)}
            onPointerLeave={() => setDrag(-1)}
          >
            <defs>
              <linearGradient id="eqFill" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stopColor="var(--accent)" stopOpacity=".32" />
                <stop offset="50%" stopColor="var(--accent)" stopOpacity=".04" />
                <stop offset="100%" stopColor="var(--accent)" stopOpacity=".32" />
              </linearGradient>
            </defs>
            {GRID_F.map(f => (
              <g key={f}>
                <line x1={xOf(f)} x2={xOf(f)} y1={PAD_Y / 2} y2={H - PAD_Y / 2} className="eq-grid" />
                {GRID_LBL[f] && <text x={xOf(f) + 4} y={H - 6} className="eq-grid-lbl">{GRID_LBL[f]}</text>}
              </g>
            ))}
            {[-12, -6, 6, 12].map(db => (
              <g key={db}>
                <line x1={PAD_X} x2={W - PAD_X} y1={yOf(db)} y2={yOf(db)} className="eq-grid" />
                <text x={PAD_X + 2} y={yOf(db) - 3} className="eq-grid-lbl">{fmtDb(db)}</text>
              </g>
            ))}
            <line x1={PAD_X} x2={W - PAD_X} y1={yOf(0)} y2={yOf(0)} className="eq-grid zero" />
            <path d={curve.area} fill="url(#eqFill)" />
            <path d={curve.line} className="eq-line" vectorEffect="non-scaling-stroke" />
          </svg>
          {/* Nodes are HTML so they stay round whatever the graph's aspect ratio. */}
          {FREQS.map((f, i) => (
            <button
              key={f}
              type="button"
              className={`eq-node${drag === i ? ' drag' : ''}`}
              style={{ left: `${(xOf(f) / W) * 100}%`, top: `${(yOf(on ? eq[i] : 0) / H) * 100}%` }}
              disabled={!on}
              aria-label={`${LABELS[i]} Hz : ${fmtDb(eq[i])} dB`}
              title={`${LABELS[i]} Hz · ${fmtDb(eq[i])} dB (double-clic : 0)`}
              onPointerDown={e => { e.preventDefault(); setDrag(i); }}
              onDoubleClick={() => setBand(i, 0)}
              onKeyDown={e => {
                if (e.key === 'ArrowUp') { e.preventDefault(); setBand(i, eq[i] + 0.5); }
                if (e.key === 'ArrowDown') { e.preventDefault(); setBand(i, eq[i] - 0.5); }
              }}
            />
          ))}
        </div>

        <div className="eq-presets">
          {PRESETS.map(p => (
            <button
              key={p.name}
              type="button"
              className={`eq-preset${activePreset === p.name ? ' active' : ''}`}
              onClick={() => updateSettings({ eq: [...p.vals], eqEnabled: true })}
            >
              {p.name}
            </button>
          ))}
        </div>

        <div className={`eq-bands${on ? '' : ' off'}`}>
          {FREQS.map((f, i) => {
            const val = eq[i];
            return (
              <div key={f} className="eq-band">
                <span className={`eq-db${val !== 0 ? ' set' : ''}`}>{fmtDb(val)}</span>
                <div className="eq-slider-wrap">
                  <span className="eq-zero" aria-hidden="true" />
                  <input
                    className="eq-slider"
                    type="range"
                    min={-MAX_DB}
                    max={MAX_DB}
                    step="0.5"
                    value={val}
                    disabled={!on}
                    aria-label={`${LABELS[i]} Hz`}
                    style={{ '--v': `${((val + MAX_DB) / (2 * MAX_DB)) * 100}%` }}
                    onChange={e => setBand(i, Number(e.target.value))}
                    onDoubleClick={() => setBand(i, 0)}
                  />
                </div>
                <span className="eq-freq">{LABELS[i]}</span>
              </div>
            );
          })}
        </div>

        <div className="eq-extra">
          <label className={`eq-pre${on ? '' : ' off'}`}>
            <span className="eq-extra-lbl">Préampli</span>
            <input
              className="eq-hslider"
              type="range"
              min="-12"
              max="6"
              step="0.5"
              value={preamp}
              disabled={!on}
              style={{ '--v': `${((preamp + 12) / 18) * 100}%`, '--z': `${(12 / 18) * 100}%` }}
              onChange={e => updateSettings({ eqPreamp: Number(e.target.value) })}
              onDoubleClick={() => updateSettings({ eqPreamp: 0 })}
            />
            <span className="eq-extra-val">{fmtDb(preamp)} dB</span>
          </label>
          <label className="eq-norm">
            <input type="checkbox" checked={!!s.normalize} onChange={e => updateSettings({ normalize: e.target.checked })} />
            <span>
              <span className="eq-extra-lbl">Normaliser le volume</span>
              <span className="eq-extra-sub">Même niveau sonore d'un morceau à l'autre</span>
            </span>
          </label>
        </div>
        <p className="eq-foot">Limiteur anti-saturation actif · flux Opus 48 kHz quand disponible</p>
      </div>
    </div>
  );
}
