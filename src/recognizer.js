import { getJSON, mapDzTrack } from './api';

const RATE = 16000;
let worker = null;
const pending = new Set();

function getWorker() {
  if (!worker) {
    worker = new Worker(new URL('./whisperWorker.js', import.meta.url), { type: 'module' });
    worker.onmessage = e => pending.forEach(fn => fn(e.data));
  }
  return worker;
}

// Start downloading / loading Whisper early (first use only downloads the model).
export function preloadWhisper(onProgress) {
  const w = getWorker();
  return new Promise(resolve => {
    const fn = m => {
      if (m.type === 'progress') onProgress?.(m);
      if (m.type === 'ready' || m.type === 'error') { pending.delete(fn); resolve(m.type === 'ready'); }
    };
    pending.add(fn);
    w.postMessage({ type: 'load' });
  });
}

function transcribe(float32) {
  const w = getWorker();
  return new Promise(resolve => {
    const fn = m => {
      if (m.type === 'text' || m.type === 'error') { pending.delete(fn); resolve(m.type === 'text' ? m.text : ''); }
    };
    pending.add(fn);
    w.postMessage({ type: 'transcribe', audio: float32 });
  });
}

// Frees the model's memory (it stays in the download cache).
export function releaseWhisper() {
  worker?.terminate();
  worker = null;
  pending.clear();
}

const toInt16 = f => {
  const out = new Int16Array(f.length);
  for (let i = 0; i < f.length; i++) out[i] = Math.max(-32768, Math.min(32767, Math.round(f[i] * 32767)));
  return out;
};
const concat = chunks => {
  const out = new Float32Array(chunks.reduce((s, c) => s + c.length, 0));
  let o = 0;
  for (const c of chunks) { out.set(c, o); o += c.length; }
  return out;
};

const clean = s => String(s || '')
  .replace(/\(([^)]*?(paroles|lyrics|clip|officiel|official|audio|video|vidéo|visuali[sz]er|lyric)[^)]*)\)/gi, '')
  .replace(/\[([^\]]*)\]/g, '')
  .replace(/\|.*$/, '')
  .replace(/\b(paroles|lyrics|clip officiel|official (music )?video|audio officiel)\b/gi, '')
  .replace(/\s{2,}/g, ' ')
  .trim();

async function deezerFind(q, n = 3) {
  try { return ((await getJSON(`/search?q=${encodeURIComponent(q)}&limit=${n}`))?.data || []).map(mapDzTrack); } catch { return []; }
}

/**
 * Listens to the microphone and identifies a song.
 * onState({ phase: 'listening'|'thinking'|'transcribing', level, elapsed, text })
 * Resolves to { via: 'shazam'|'lyrics'|null, tracks: [...], heard?: string }.
 */
export async function listenAndIdentify({ onState, signal, maxSeconds = 10 }) {
  const stream = await navigator.mediaDevices.getUserMedia({
    audio: { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: true },
  });
  const ctx = new AudioContext({ sampleRate: RATE });
  const src = ctx.createMediaStreamSource(stream);
  const analyser = ctx.createAnalyser();
  analyser.fftSize = 512;
  const proc = ctx.createScriptProcessor(4096, 1, 1);
  const chunks = [];
  proc.onaudioprocess = e => chunks.push(new Float32Array(e.inputBuffer.getChannelData(0)));
  src.connect(analyser);
  src.connect(proc);
  proc.connect(ctx.destination);

  const level = new Uint8Array(analyser.fftSize);
  const t0 = performance.now();
  let raf = 0;
  const tick = () => {
    analyser.getByteTimeDomainData(level);
    let peak = 0;
    for (const v of level) peak = Math.max(peak, Math.abs(v - 128));
    onState?.({ phase: 'listening', level: Math.min(1, peak / 70), elapsed: (performance.now() - t0) / 1000 });
    raf = requestAnimationFrame(tick);
  };
  tick();

  const stop = () => {
    cancelAnimationFrame(raf);
    proc.disconnect(); src.disconnect();
    stream.getTracks().forEach(t => t.stop());
    ctx.close().catch(() => {});
  };

  const fromShazam = async m => {
    const main = m.artist.split(/,|&| feat\.?| ft\.?/i)[0].trim();
    const seen = new Set();
    const found = (await deezerFind(`${main} ${m.title}`, 8)).filter(t => { const k = `${t.artist}::${t.name}`.toLowerCase(); return !seen.has(k) && seen.add(k); }).slice(0, 5);
    const tracks = found.length ? found : [{ id: `shz-${m.title}`, name: m.title, artist: m.artist, imgUrl: m.cover, duration: 0 }];
    return { via: 'shazam', tracks, match: m };
  };

  try {
    // Ask Shazam while still listening; stop as soon as it knows.
    for (const at of [4, 7, maxSeconds]) {
      while ((performance.now() - t0) / 1000 < at) {
        if (signal?.aborted) return { via: null, tracks: [] };
        await new Promise(r => setTimeout(r, 120));
      }
      const pcm = toInt16(concat(chunks));
      const res = await window.api?.recognize?.(pcm.buffer).catch(() => null);
      if (signal?.aborted) return { via: null, tracks: [] };
      if (res?.match) { stop(); return await fromShazam(res.match); }
    }
  } finally {
    stop();
  }

  // Not a recording Shazam knows: treat it as singing and look the words up.
  onState?.({ phase: 'transcribing' });
  const audio = concat(chunks);
  const heard = await transcribe(audio);
  if (signal?.aborted) return { via: null, tracks: [] };
  const words = heard.replace(/[[(][^\])]*[\])]/g, '').replace(/[♪♫]/g, '').trim();
  if (words.split(/\s+/).length < 3) return { via: null, tracks: [], heard: words };

  onState?.({ phase: 'thinking', text: words });
  const vids = await window.api?.lyricsSearch?.(words).catch(() => []) || [];
  const seen = new Set();
  const tracks = [];
  for (const v of vids.slice(0, 4)) {
    const q = clean(v.title);
    if (!q) continue;
    for (const t of await deezerFind(q, 2)) {
      const k = `${t.artist}::${t.name}`.toLowerCase();
      if (seen.has(k)) continue;
      seen.add(k);
      tracks.push(t);
    }
    if (tracks.length >= 5) break;
  }
  return { via: tracks.length ? 'lyrics' : null, tracks: tracks.slice(0, 5), heard: words };
}
