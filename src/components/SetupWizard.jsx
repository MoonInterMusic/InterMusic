import { useEffect, useState } from 'react';

const STEPS = ['Bienvenue', 'Options', 'Installation', 'Terminé'];

function Check({ checked, onChange, label, sub }) {
  return (
    <button type="button" className={`sw-opt${checked ? ' on' : ''}`} onClick={() => onChange(!checked)} role="switch" aria-checked={checked}>
      <span className="sw-opt-text">
        <span className="sw-opt-label">{label}</span>
        {sub && <span className="sw-opt-sub">{sub}</span>}
      </span>
      <span className="sw-switch"><span /></span>
    </button>
  );
}

export default function SetupWizard() {
  const [info, setInfo] = useState({ version: '', existing: null });
  const [dir, setDir] = useState('');
  const [desktopShortcut, setDesktopShortcut] = useState(true);
  const [startShortcut, setStartShortcut] = useState(true);
  const [step, setStep] = useState(0); // 0 welcome, 1 options, 2 installing, 3 done
  const [pct, setPct] = useState(0);
  const [status, setStatus] = useState('');
  const [error, setError] = useState('');

  useEffect(() => {
    document.documentElement.classList.add('setup-mode');
    window.api?.setupInfo?.().then(i => {
      if (!i) return;
      setInfo(i);
      if (i.defaultDir) setDir(i.defaultDir);
    });
    return window.api?.onSetupProgress?.(p => {
      if (typeof p?.pct === 'number') setPct(p.pct);
      if (p?.status) setStatus(p.status);
    });
  }, []);

  const update = !!info.existing;
  const pickDir = async () => {
    const picked = await window.api?.setupPickDir?.();
    if (picked) setDir(picked);
  };

  const install = async () => {
    setStep(2);
    setError('');
    setPct(0);
    const res = await window.api?.setupInstall?.({ dir, desktopShortcut, startShortcut });
    if (res?.ok) setStep(3);
    else { setError(res?.error || 'Erreur inconnue.'); setStep(1); }
  };

  return (
    <div className="sw">
      <aside className="sw-art">
        <div className="sw-glow" />
        <div className={`sw-vinyl${step === 2 ? ' fast' : ''}`}><span className="sw-label" /></div>
        <div className="sw-brand">
          <span className="sw-dot" />
          <span>InterMusic</span>
        </div>
        <p className="sw-tag">Morceaux complets,<br />gratuits, sans pub.</p>
        <span className="sw-ver">v{info.version}</span>
      </aside>

      <section className="sw-main">
        <header className="sw-bar">
          <ol className="sw-steps">
            {STEPS.map((s, i) => (
              <li key={s} className={i === step ? 'cur' : i < step ? 'done' : ''}><span>{i + 1}</span>{s}</li>
            ))}
          </ol>
          <div className="sw-win">
            <button type="button" onClick={() => window.api?.winAction?.('min')} aria-label="Réduire">
              <svg width="11" height="11" viewBox="0 0 12 12"><path d="M2 6h8" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" /></svg>
            </button>
            <button type="button" className="close" onClick={() => window.api?.winAction?.('close')} aria-label="Fermer" disabled={step === 2}>
              <svg width="11" height="11" viewBox="0 0 12 12"><path d="M2.5 2.5l7 7M9.5 2.5l-7 7" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" /></svg>
            </button>
          </div>
        </header>

        <div className="sw-body" key={step}>
          {step === 0 && <>
            <span className="sw-kicker">{update ? 'Mise à jour' : 'Installation'}</span>
            <h1 className="sw-title">{update ? <>Une nouvelle version<br />t'attend.</> : <>Bienvenue dans<br /><em>InterMusic</em>.</>}</h1>
            <p className="sw-text">
              {update
                ? `InterMusic ${info.existing !== 'ancienne version' ? info.existing + ' ' : ''}est déjà installé. Cette mise à jour le remplace par la v${info.version} ; ta liste, tes playlists et tes réglages sont conservés.`
                : 'Des morceaux complets, gratuits et sans pub, avec les paroles synchronisées, tes mix perso et la reconnaissance de chansons au micro.'}
            </p>
            <ul className="sw-points">
              <li>Aucun compte, aucune pub</li>
              <li>Installation pour toi seul, sans droits administrateur</li>
              <li>Désinstallable depuis les paramètres de Windows</li>
            </ul>
            <div className="sw-actions">
              <button type="button" className="sw-primary" onClick={() => setStep(1)}>{update ? 'Continuer' : 'Commencer'}</button>
            </div>
          </>}

          {step === 1 && <>
            <span className="sw-kicker">Options</span>
            <h1 className="sw-title">Où l'installer ?</h1>
            <div className="sw-path">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" /></svg>
              <input value={dir} onChange={e => setDir(e.target.value)} spellCheck={false} />
              <button type="button" onClick={pickDir}>Parcourir</button>
            </div>
            <div className="sw-opts">
              <Check checked={desktopShortcut} onChange={setDesktopShortcut} label="Raccourci sur le Bureau" />
              <Check checked={startShortcut} onChange={setStartShortcut} label="Raccourci dans le menu Démarrer" />
            </div>
            {error && <p className="sw-error">{error}</p>}
            <div className="sw-actions">
              <button type="button" className="sw-ghost" onClick={() => setStep(0)}>Retour</button>
              <button type="button" className="sw-primary" onClick={install} disabled={!dir.trim()}>{update ? 'Mettre à jour' : 'Installer'}</button>
            </div>
          </>}

          {step === 2 && <>
            <span className="sw-kicker">{update ? 'Mise à jour' : 'Installation'} en cours</span>
            <h1 className="sw-title">{pct}<span className="sw-pct">%</span></h1>
            <div className="sw-track"><span style={{ width: `${pct}%` }} /></div>
            <p className="sw-text sw-status">{status || 'Préparation…'}</p>
          </>}

          {step === 3 && <>
            <span className="sw-kicker">Terminé</span>
            <h1 className="sw-title">C'est prêt.</h1>
            <p className="sw-text">InterMusic v{info.version} est {update ? 'à jour' : 'installé'}. Bonne écoute.</p>
            <div className="sw-actions">
              <button type="button" className="sw-ghost" onClick={() => window.api?.winAction?.('close')}>Fermer</button>
              <button type="button" className="sw-primary" onClick={() => window.api?.setupLaunch?.()}>Lancer InterMusic</button>
            </div>
          </>}
        </div>
      </section>
    </div>
  );
}
