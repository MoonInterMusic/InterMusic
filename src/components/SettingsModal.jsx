import { useEffect, useState } from 'react';
import useSettings, { updateSettings, SURFACE_THEMES } from '../useSettings';
import useHistory, { clearHistory } from '../useHistory';
import { version } from '../../package.json';

const ACCENTS = [
  { name: 'Vermillon', color: '#e04f33' },
  { name: 'Ambre', color: '#d97706' },
  { name: 'Sauge', color: '#16a34a' },
  { name: 'Cobalt', color: '#2563eb' },
  { name: 'Pourpre', color: '#c026d3' },
];

const BTN_COLORS = [
  { name: 'Corail vif', color: '#ff3b5c' },
  { name: 'Cyan néon', color: '#06b6d4' },
  { name: 'Émeraude', color: '#10b981' },
  { name: 'Or solaire', color: '#f59e0b' },
  { name: 'Violet', color: '#8b5cf6' },
];

const ic = d => (
  <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">{d}</svg>
);
const TABS = [
  ['look', 'Apparence', ic(<><circle cx="13.5" cy="6.5" r="1.5" /><circle cx="17.5" cy="10.5" r="1.5" /><circle cx="8.5" cy="7.5" r="1.5" /><circle cx="6.5" cy="12.5" r="1.5" /><path d="M12 2a10 10 0 0 0 0 20c.9 0 1.6-.7 1.6-1.6 0-.4-.2-.8-.4-1.1-.3-.3-.4-.7-.4-1.1 0-.9.7-1.6 1.6-1.6H16a6 6 0 0 0 6-6c0-4.9-4.5-8.6-10-8.6z" /></>)],
  ['play', 'Lecture', ic(<><circle cx="12" cy="12" r="9" /><path d="m10 8.5 5.5 3.5-5.5 3.5z" /></>)],
  ['audio', 'Audio', ic(<><path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6" /></>)],
  ['discord', 'Discord', ic(<><path d="M8 12h.01M16 12h.01" /><path d="M7.5 17c-1.5 1-3.5 1-3.5 1-.7-3.7-.6-7.2 1-10.5C6.3 6.3 8 6 9 6l.5 1h5l.5-1c1 0 2.7.3 4 1.5 1.6 3.3 1.7 6.8 1 10.5 0 0-2 0-3.5-1" /><path d="M8.5 16.5c2.3.7 4.7.7 7 0" /></>)],
  ['data', 'Données', ic(<><ellipse cx="12" cy="5" rx="8" ry="3" /><path d="M4 5v6c0 1.7 3.6 3 8 3s8-1.3 8-3V5" /><path d="M4 11v6c0 1.7 3.6 3 8 3s8-1.3 8-3v-6" /></>)],
];

function Toggle({ checked, onChange, disabled }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={!!checked}
      disabled={disabled}
      className={`st-switch${checked ? ' on' : ''}`}
      onClick={() => onChange(!checked)}
    >
      <span />
    </button>
  );
}

function Row({ label, sub, children, sub2 }) {
  return (
    <div className={`st-row${sub2 ? ' st-row-sub' : ''}`}>
      <div className="st-text">
        <div className="st-label">{label}</div>
        {sub && <div className="st-sub">{sub}</div>}
      </div>
      <div className="st-ctrl">{children}</div>
    </div>
  );
}

function Swatches({ items, value, onPick, customValue, onCustom, customLabel, lead }) {
  return (
    <div className="st-swatches">
      {lead}
      {items.map(it => (
        <button
          key={it.id || it.color}
          type="button"
          className={`st-swatch${value === (it.id || it.color) ? ' active' : ''}`}
          style={{ '--sw': it.color }}
          title={it.name}
          aria-label={it.name}
          onClick={() => onPick(it.id || it.color)}
        />
      ))}
      <label className="st-color-pick" title={customLabel} aria-label={customLabel}>
        <input type="color" value={customValue} onChange={e => onCustom(e.target.value)} />
        <span style={{ '--sw': customValue }}>+</span>
      </label>
    </div>
  );
}

export default function SettingsModal({ onClose, onCleared, onOpenEq }) {
  const s = useSettings();
  const history = useHistory();
  const [tab, setTab] = useState('look');
  const [confirmWipe, setConfirmWipe] = useState(false);
  const [cacheDone, setCacheDone] = useState(false);

  useEffect(() => {
    const esc = e => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', esc);
    return () => window.removeEventListener('keydown', esc);
  }, [onClose]);

  useEffect(() => { setConfirmWipe(false); }, [tab]);

  const surfaces = Object.entries(SURFACE_THEMES).map(([id, t]) => ({ id, name: t.name, color: t.bg }));
  const current = TABS.find(t => t[0] === tab);

  return (
    <div className="modal-back" onMouseDown={e => e.target === e.currentTarget && onClose()}>
      <div className="settings-modal" role="dialog" aria-label="Paramètres">
        <aside className="st-side">
          <h3 className="st-title">Paramètres</h3>
          <div className="st-tabs" role="tablist">
            {TABS.map(([id, label, icon]) => (
              <button
                key={id}
                type="button"
                role="tab"
                aria-selected={tab === id}
                className={`st-tab${tab === id ? ' active' : ''}`}
                onClick={() => setTab(id)}
              >
                {icon}<span>{label}</span>
              </button>
            ))}
          </div>
          <div className="st-version">InterMusic · v{version}</div>
        </aside>

        <section className="st-main" role="tabpanel">
          <header className="st-main-head">
            <h4 className="st-section">{current[1]}</h4>
            <button type="button" className="st-close" onClick={onClose} aria-label="Fermer">
              <svg width="14" height="14" viewBox="0 0 14 14"><path d="M3 3l8 8M11 3l-8 8" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" /></svg>
            </button>
          </header>

          <div className="st-body" key={tab}>
            {tab === 'look' && <>
              <Row label="Couleur d'interface" sub="Fond et panneaux de l'app">
                <Swatches
                  items={surfaces}
                  value={s.surface}
                  onPick={id => updateSettings({ surface: id })}
                  customValue={SURFACE_THEMES[s.surface]?.bg || s.surfaceColor || '#0c0c0e'}
                  onCustom={c => updateSettings({ surface: 'custom', surfaceColor: c })}
                  customLabel="Couleur d'interface personnalisée"
                />
              </Row>
              <Row label="Couleur d'accent" sub="Surbrillance, éléments actifs et barre">
                <Swatches
                  items={ACCENTS}
                  value={s.accent}
                  onPick={c => updateSettings({ accent: c })}
                  customValue={s.accent}
                  onCustom={c => updateSettings({ accent: c })}
                  customLabel="Couleur d'accent personnalisée"
                />
              </Row>
              <Row label="Couleur des boutons" sub="Boutons principaux et lecture">
                <Swatches
                  items={BTN_COLORS}
                  value={s.btnColor}
                  onPick={c => updateSettings({ btnColor: c })}
                  customValue={s.btnColor || s.accent}
                  onCustom={c => updateSettings({ btnColor: c })}
                  customLabel="Couleur de bouton personnalisée"
                  lead={
                    <button type="button" className={`st-pill${!s.btnColor ? ' active' : ''}`} onClick={() => updateSettings({ btnColor: '' })}>
                      Accent
                    </button>
                  }
                />
              </Row>
              <Row label="Couleurs vives" sub="Sature et illumine les accents, boutons et pochettes">
                <Toggle checked={s.vivid} onChange={v => updateSettings({ vivid: v })} />
              </Row>
              <Row label="Réduire les animations" sub="Limite les mouvements et effets visuels">
                <Toggle checked={s.reduceMotion} onChange={v => updateSettings({ reduceMotion: v })} />
              </Row>
            </>}

            {tab === 'play' && <>
              <Row label="Mini-lecteur quand l'app est réduite" sub="Une barre compacte reste au premier plan">
                <Toggle checked={s.miniPlayer} onChange={v => updateSettings({ miniPlayer: v })} />
              </Row>
              <Row label="Animation des paroles" sub="Style de la ligne en cours">
                <div className="st-seg" role="radiogroup">
                  {[['classic', 'Classique'], ['polaris', 'Polaris Mono']].map(([id, label]) => (
                    <button key={id} type="button" role="radio" aria-checked={(s.lyricsAnim || 'classic') === id}
                      className={(s.lyricsAnim || 'classic') === id ? 'active' : ''} onClick={() => updateSettings({ lyricsAnim: id })}>
                      {label}
                    </button>
                  ))}
                </div>
              </Row>
              <Row label="Son de platine au scrub" sub="Effet vinyle en faisant glisser la barre">
                <Toggle checked={s.scrubSound} onChange={v => updateSettings({ scrubSound: v })} />
              </Row>
              <Row label="Tremblement sur les basses" sub="Légère vibration de l'app synchronisée aux basses">
                <Toggle checked={s.bassShake} onChange={v => updateSettings({ bassShake: v })} />
              </Row>
              <Row label="Puissance" sub={s.reduceMotion ? 'Désactivé avec « Réduire les animations »' : `${s.bassPower ?? 100} %`} sub2>
                <input
                  className="st-range"
                  type="range"
                  min="20"
                  max="250"
                  step="10"
                  value={s.bassPower ?? 100}
                  disabled={!s.bassShake || s.reduceMotion}
                  style={{ '--v': `${(((s.bassPower ?? 100) - 20) / 230) * 100}%` }}
                  onChange={e => updateSettings({ bassPower: Number(e.target.value) })}
                />
              </Row>
            </>}

            {tab === 'audio' && <>
              <Row label="Normaliser le volume" sub="Même niveau sonore d'un morceau à l'autre">
                <Toggle checked={s.normalize} onChange={v => updateSettings({ normalize: v })} />
              </Row>
              <Row label="Égaliseur" sub={s.eqEnabled !== false ? '10 bandes, préampli et préréglages' : 'Désactivé'}>
                <div className="st-inline-ctrl">
                  <Toggle checked={s.eqEnabled !== false} onChange={v => updateSettings({ eqEnabled: v })} />
                  {onOpenEq && <button type="button" className="btn ghost st-btn" onClick={() => { onClose(); onOpenEq(); }}>Ouvrir</button>}
                </div>
              </Row>
              <p className="st-note">Le son est lu en Opus 48 kHz quand YouTube le propose, avec un limiteur anti-saturation.</p>
            </>}

            {tab === 'discord' && <>
              <Row label="Paroles en direct" sub="Affiche la ligne en cours dans ton statut Discord">
                <Toggle checked={s.discordLyrics !== false} onChange={v => updateSettings({ discordLyrics: v })} />
              </Row>
              <p className="st-note">Ton statut montre le titre, l'artiste et la progression dès que Discord est ouvert sur cet ordi. Discord limite les mises à jour : sur les morceaux rapides, certaines lignes sont sautées.</p>
            </>}

            {tab === 'data' && <>
              <Row label="Cache YouTube" sub={cacheDone ? 'Cache vidé' : 'À vider si un titre est mal associé'}>
                <button
                  type="button"
                  className="btn ghost st-btn"
                  onClick={async () => {
                    await window.api?.clearYtCache?.();
                    setCacheDone(true);
                    onCleared?.();
                  }}
                >
                  Vider
                </button>
              </Row>
              <Row label="Historique d'écoute" sub={`${history.length} écoute${history.length > 1 ? 's' : ''} sur cet ordi · sert à tes mix`}>
                {confirmWipe ? (
                  <div className="st-inline-ctrl">
                    <button type="button" className="btn ghost st-btn" onClick={() => setConfirmWipe(false)}>Annuler</button>
                    <button type="button" className="btn st-btn st-danger" onClick={() => {
                      clearHistory();
                      try { localStorage.removeItem('intermusic-mixes'); } catch {}
                      setConfirmWipe(false);
                    }}>Effacer</button>
                  </div>
                ) : (
                  <button type="button" className="btn ghost st-btn" disabled={!history.length} onClick={() => setConfirmWipe(true)}>Effacer…</button>
                )}
              </Row>
              <p className="st-note">Tes réglages, ta liste et ton historique restent uniquement sur cet ordi.</p>
            </>}
          </div>
        </section>
      </div>
    </div>
  );
}
