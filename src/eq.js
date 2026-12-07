// 10-band graphic EQ shared by the audio engine (useYouTube) and the UI (EqualizerModal).
export const FREQS = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
export const LABELS = ['32', '64', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];
export const Q = 1.41; // one octave per band
export const MAX_DB = 12;
export const ZERO = FREQS.map(() => 0);

export const bandType = i => (i === 0 ? 'lowshelf' : i === FREQS.length - 1 ? 'highshelf' : 'peaking');

const clampDb = v => Math.max(-MAX_DB, Math.min(MAX_DB, Number(v) || 0));

// Old 5-band settings (60/230/910/3.6k/14k Hz) are mapped onto the 10 bands by log-frequency interpolation.
const OLD_FREQS = [60, 230, 910, 3600, 14000];
export function normalizeEq(eq) {
  if (!Array.isArray(eq)) return [...ZERO];
  if (eq.length === FREQS.length) return eq.map(clampDb);
  if (eq.length !== OLD_FREQS.length) return [...ZERO];
  const lo = OLD_FREQS.map(Math.log);
  return FREQS.map(f => {
    const x = Math.log(f);
    if (x <= lo[0]) return clampDb(eq[0]);
    if (x >= lo[lo.length - 1]) return clampDb(eq[lo.length - 1]);
    const i = lo.findIndex((v, k) => x >= v && x <= lo[k + 1]);
    const t = (x - lo[i]) / (lo[i + 1] - lo[i]);
    return Math.round(clampDb(eq[i] + (eq[i + 1] - eq[i]) * t) * 2) / 2;
  });
}

export const PRESETS = [
  { name: 'Plat', vals: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
  { name: 'Bass Boost', vals: [7, 6, 4, 2, 0, 0, 0, 0, 0, 0] },
  { name: 'Rap', vals: [5, 5, 3, 1, -1, -1, 1, 1, 2, 2] },
  { name: 'Phonk', vals: [8, 7, 3, 0, -2, -1, 1, 3, 4, 4] },
  { name: 'Pop', vals: [-1, 0, 2, 3, 4, 3, 2, 1, 0, -1] },
  { name: 'Rock', vals: [5, 4, 2, -1, -2, -1, 2, 3, 4, 4] },
  { name: 'Électro', vals: [6, 5, 1, 0, -2, 0, 1, 3, 4, 5] },
  { name: 'Vocal', vals: [-3, -2, -1, 1, 3, 4, 4, 3, 1, 0] },
  { name: 'Acoustique', vals: [3, 3, 2, 1, 1, 1, 2, 3, 3, 2] },
  { name: 'Aigus', vals: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6] },
];

// Real magnitude response of the filter chain (dB) at the given frequencies, computed with the same
// biquads the engine uses, so the curve on screen is exactly what is heard.
let offline = null;
export function responseDb(eq, preamp, freqs) {
  try {
    offline ||= new OfflineAudioContext(1, 1, 48000);
    const hz = new Float32Array(freqs);
    const mag = new Float32Array(freqs.length);
    const phase = new Float32Array(freqs.length);
    const total = new Float32Array(freqs.length).fill(0);
    FREQS.forEach((f, i) => {
      const b = offline.createBiquadFilter();
      b.type = bandType(i);
      b.frequency.value = f;
      b.Q.value = Q;
      b.gain.value = eq[i] || 0;
      b.getFrequencyResponse(hz, mag, phase);
      for (let k = 0; k < mag.length; k++) total[k] += 20 * Math.log10(mag[k] || 1e-6);
    });
    return Array.from(total, v => v + (preamp || 0));
  } catch {
    return freqs.map(() => preamp || 0);
  }
}
