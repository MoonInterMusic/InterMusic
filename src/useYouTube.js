import { useEffect, useRef, useState, useCallback } from 'react';
import { getSettings } from './useSettings';
import { FREQS, Q, bandType, normalizeEq } from './eq';

// Ad-free audio only: InnerTube (VISIONOS) stream URLs played by a single <audio> element.
export default function useYouTube({ onEnded, onFail }) {
  const audioRef = useRef(null);
  const cands = useRef({ ids: [], i: 0, retried: false });
  const loadSeq = useRef(0);
  const volRef = useRef(80);
  const latRef = useRef(0); // seconds between the audio clock and what the speakers play
  const handlers = useRef({});
  handlers.current = { onEnded, onFail };

  const [playing, setPlaying] = useState(false);
  const [buffering, setBuffering] = useState(false);
  const [time, setTime] = useState(0);
  const [duration, setDuration] = useState(0);
  const [directAudio, setDirectAudio] = useState(false);

  // Resolve and start candidate ids from index `from`; returns true once one plays.
  const playFrom = useCallback(async (seq, from, startAt = 0) => {
    const a = audioRef.current;
    const { ids } = cands.current;
    for (let i = from; i < Math.min(from + 4, ids.length); i++) {
      if (seq !== loadSeq.current) return true;
      const stream = await window.api?.ytAudio?.(ids[i]).catch(() => null);
      if (seq !== loadSeq.current) return true;
      if (!stream?.url || !a) continue;
      cands.current.i = i;
      setDirectAudio(true);
      if (stream.duration) setDuration(stream.duration);
      window.dispatchEvent(new CustomEvent('intermusic-loudness', { detail: stream.loudnessGain || 0 }));
      a.src = stream.url;
      a.volume = volRef.current / 100;
      if (startAt > 0) a.currentTime = startAt;
      try {
        await a.play();
        return true;
      } catch {
        a.removeAttribute('src');
      }
    }
    return false;
  }, []);

  useEffect(() => {
    const a = new Audio();
    if (window.api) a.crossOrigin = 'anonymous';
    a.preload = 'auto';
    audioRef.current = a;
    let analyser = null;
    let actx = null;
    let filters = [];
    let preGain = null;
    let trackGain = 0; // dB from YouTube loudness metadata, used when normalization is on
    let bins = null;
    let rafId = 0;
    let avgBass = 0;
    let shake = 0;
    let phase = 0;
    let wasZero = true;

    const setShaking = on => document.documentElement.classList.toggle('shaking', on);
    const resetShake = () => {
      if (wasZero) return;
      wasZero = true;
      shake = 0;
      document.documentElement.style.setProperty('--bx', '0px');
      document.documentElement.style.setProperty('--by', '0px');
    };

    // Chain: source → pre-gain (preamp + loudness normalization) → 10 biquads → limiter → analyser → out.
    const applyEq = (detail = {}) => {
      if (!actx || !filters.length) return;
      const st = getSettings();
      const enabled = (detail.enabled ?? st.eqEnabled) !== false;
      const vals = normalizeEq(detail.eq ?? st.eq);
      const preamp = enabled ? Number(detail.preamp ?? st.eqPreamp) || 0 : 0;
      const norm = (detail.normalize ?? st.normalize) ? Math.max(-12, Math.min(6, trackGain)) : 0;
      const t = actx.currentTime;
      filters.forEach((f, i) => f.gain.setTargetAtTime(enabled ? vals[i] : 0, t, 0.03));
      preGain.gain.setTargetAtTime(10 ** ((preamp + norm) / 20), t, 0.05);
    };

    const onEq = e => applyEq(e.detail);
    const onLoudness = e => { trackGain = Number(e.detail) || 0; applyEq(); };
    window.addEventListener('intermusic-eq', onEq);
    window.addEventListener('intermusic-loudness', onLoudness);

    const ensureAnalyser = () => {
      if (analyser || !window.api) return;
      try {
        const AC = window.AudioContext || window.webkitAudioContext;
        if (!AC) return;
        // 48 kHz matches the Opus stream: no resampling before the filters.
        try { actx = new AC({ latencyHint: 'balanced', sampleRate: 48000 }); } catch { actx = new AC({ latencyHint: 'balanced' }); }
        latRef.current = (actx.outputLatency || 0) + (actx.baseLatency || 0);
        const src = actx.createMediaElementSource(a);
        preGain = actx.createGain();
        filters = FREQS.map((freq, i) => {
          const f = actx.createBiquadFilter();
          f.type = bandType(i);
          f.frequency.value = freq;
          f.Q.value = Q;
          f.gain.value = 0;
          return f;
        });
        // Brick-wall style limiter: EQ boosts and preamp can no longer clip.
        const limiter = actx.createDynamicsCompressor();
        limiter.threshold.value = -1;
        limiter.knee.value = 0;
        limiter.ratio.value = 20;
        limiter.attack.value = 0.002;
        limiter.release.value = 0.12;
        analyser = actx.createAnalyser();
        analyser.fftSize = 1024;
        analyser.minDecibels = -62;
        analyser.maxDecibels = -12;
        analyser.smoothingTimeConstant = 0.55;
        let node = src;
        node.connect(preGain); node = preGain;
        for (const f of filters) { node.connect(f); node = f; }
        node.connect(limiter);
        limiter.connect(analyser);
        analyser.connect(actx.destination);
        bins = new Uint8Array(analyser.frequencyBinCount);
        window.__imAnalyser = analyser;
        applyEq();
      } catch {}
    };

    const tickShake = () => {
      if (a.paused || !analyser || !bins) { rafId = 0; resetShake(); return; }
      const { bassShake, bassPower = 100, reduceMotion } = getSettings();
      if (!bassShake || reduceMotion) {
        resetShake();
      } else {
        if (actx?.state === 'suspended') actx.resume().catch(() => {});
        analyser.getByteFrequencyData(bins);
        const sub = (bins[0] + bins[1] + bins[2]) / (3 * 255);
        avgBass = avgBass * 0.94 + sub * 0.06;
        const heavy = Math.max(0, sub - 0.72);
        const punch = sub > 0.65 ? Math.max(0, sub - avgBass * 1.06) : 0;
        const mult = Math.max(0.2, Math.min(2.5, bassPower / 100));
        const target = Math.min(1.8 * mult, (heavy * 5 + punch * 8) * mult);
        shake = target > shake ? target : shake * 0.8;
        if (shake > 0.15) {
          wasZero = false;
          phase = (phase + 2.39996) % (Math.PI * 2);
          document.documentElement.style.setProperty('--bx', `${(Math.cos(phase) * shake).toFixed(2)}px`);
          document.documentElement.style.setProperty('--by', `${(Math.sin(phase) * shake).toFixed(2)}px`);
        } else {
          resetShake();
        }
      }
      rafId = requestAnimationFrame(tickShake);
    };

    const onPlay = () => {
      setPlaying(true); setBuffering(false);
      const st = getSettings();
      setShaking(!!st.bassShake && !st.reduceMotion);
      ensureAnalyser();
      if (actx?.state === 'suspended') actx.resume().catch(() => {});
      if (!rafId) rafId = requestAnimationFrame(tickShake);
    };
    const onPause = () => { setPlaying(false); if (rafId) { cancelAnimationFrame(rafId); rafId = 0; } resetShake(); setShaking(false); };
    const onWaiting = () => setBuffering(true);
    const onPlaying = () => {
      setPlaying(true); setBuffering(false);
      cands.current.retried = false;
      if (!rafId && analyser) rafId = requestAnimationFrame(tickShake);
    };
    const onTime = () => setTime(a.currentTime || 0);
    const onMeta = () => { if (Number.isFinite(a.duration) && a.duration > 0) setDuration(a.duration); };
    const onEnd = () => handlers.current.onEnded?.();
    // Stream error (e.g. expired URL after a long pause): re-resolve the same video once and resume
    // where it stopped, then try the next candidates, then give up.
    const onErr = async () => {
      if (!a.getAttribute('src')) return;
      const seq = loadSeq.current;
      const c = cands.current;
      const at = a.currentTime || 0;
      setBuffering(true);
      if (!c.retried) {
        c.retried = true;
        if (await playFrom(seq, c.i, at)) return;
      }
      if (seq !== loadSeq.current) return;
      if (!(await playFrom(seq, c.i + 1))) {
        if (seq !== loadSeq.current) return;
        setBuffering(false);
        setDirectAudio(false);
        handlers.current.onFail?.();
      }
    };
    a.addEventListener('play', onPlay);
    a.addEventListener('pause', onPause);
    a.addEventListener('waiting', onWaiting);
    a.addEventListener('playing', onPlaying);
    a.addEventListener('timeupdate', onTime);
    a.addEventListener('loadedmetadata', onMeta);
    a.addEventListener('ended', onEnd);
    a.addEventListener('error', onErr);
    return () => {
      window.removeEventListener('intermusic-eq', onEq);
      window.removeEventListener('intermusic-loudness', onLoudness);
      if (window.__imAnalyser === analyser) window.__imAnalyser = null;
      if (rafId) cancelAnimationFrame(rafId);
      resetShake();
      setShaking(false);
      try { actx?.close(); } catch {}
      a.pause();
      a.removeAttribute('src');
      a.removeEventListener('play', onPlay);
      a.removeEventListener('pause', onPause);
      a.removeEventListener('waiting', onWaiting);
      a.removeEventListener('playing', onPlaying);
      a.removeEventListener('timeupdate', onTime);
      a.removeEventListener('loadedmetadata', onMeta);
      a.removeEventListener('ended', onEnd);
      a.removeEventListener('error', onErr);
    };
  }, [playFrom]);

  const load = useCallback(async ids => {
    const seq = ++loadSeq.current;
    const a = audioRef.current;
    if (a) { a.pause(); a.removeAttribute('src'); a.load(); }
    cands.current = { ids, i: 0, retried: false };
    setDirectAudio(false);
    setTime(0);
    setDuration(0);
    setBuffering(true);
    if (await playFrom(seq, 0)) return;
    if (seq !== loadSeq.current) return;
    setBuffering(false);
    handlers.current.onFail?.();
  }, [playFrom]);

  const toggle = useCallback(() => {
    const a = audioRef.current;
    if (!a || !a.getAttribute('src')) return;
    a.paused ? a.play().catch(() => {}) : a.pause();
  }, []);

  const seek = useCallback(ratio => {
    const a = audioRef.current;
    if (!duration || !a) return;
    const target = ratio * duration;
    a.currentTime = target;
    setTime(target);
  }, [duration]);

  const setVolume = useCallback(v => {
    volRef.current = v;
    if (audioRef.current) audioRef.current.volume = v / 100;
  }, []);

  // Precise position of what is heard right now (read per frame, minus the output latency).
  const getTime = useCallback(() => {
    const a = audioRef.current;
    return a ? Math.max(0, (a.currentTime || 0) - latRef.current) : 0;
  }, []);

  return { load, toggle, seek, setVolume, getTime, playing, buffering, time, duration, directAudio };
}
