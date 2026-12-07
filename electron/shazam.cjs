// Shazam-style recognition: builds the audio signature Shazam's own apps send (algorithm documented by the
// open-source SongRec / shazamio projects) from 16 kHz mono PCM, then queries Shazam's public endpoint.
// Unofficial: Shazam may change or block it at any time.
const crypto = require('crypto');
const zlib = require('zlib');

const RATE = 16000;
const HANNING = Float64Array.from({ length: 2048 }, (_, i) => 0.5 - 0.5 * Math.cos((2 * Math.PI * (i + 1)) / 2049));

// In-place iterative radix-2 FFT on (re, im).
function fft(re, im) {
  const n = re.length;
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]]; }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const ang = (-2 * Math.PI) / len;
    const wr = Math.cos(ang), wi = Math.sin(ang);
    for (let i = 0; i < n; i += len) {
      let cr = 1, ci = 0;
      for (let k = 0; k < len / 2; k++) {
        const a = i + k, b = a + len / 2;
        const tr = re[b] * cr - im[b] * ci, ti = re[b] * ci + im[b] * cr;
        re[b] = re[a] - tr; im[b] = im[a] - ti;
        re[a] += tr; im[a] += ti;
        const ncr = cr * wr - ci * wi;
        ci = cr * wi + ci * wr; cr = ncr;
      }
    }
  }
}

class Ring {
  constructor(size, make) { this.size = size; this.buf = Array.from({ length: size }, make); this.pos = 0; this.written = 0; }
  at(i) { return this.buf[((i % this.size) + this.size) % this.size]; }
  push(v) { this.buf[this.pos] = v; this.pos = (this.pos + 1) % this.size; this.written++; }
}

function makeSignature(samples) {
  const ringSamples = new Int16Array(2048);
  let ringPos = 0;
  const ffts = new Ring(256, () => new Float64Array(1025));
  const spread = new Ring(256, () => new Float64Array(1025));
  const peaks = [[], [], [], []];
  const re = new Float64Array(2048), im = new Float64Array(2048);
  let numberSamples = 0;

  const usable = samples.length - (samples.length % 128);
  for (let off = 0; off < usable; off += 128) {
    numberSamples += 128;
    // FFT over the last 2048 samples
    ringSamples.set(samples.subarray(off, off + 128), ringPos);
    ringPos = (ringPos + 128) % 2048;
    for (let i = 0; i < 2048; i++) { re[i] = ringSamples[(ringPos + i) % 2048] * HANNING[i]; im[i] = 0; }
    fft(re, im);
    const out = new Float64Array(1025);
    for (let i = 0; i < 1025; i++) out[i] = Math.max((re[i] * re[i] + im[i] * im[i]) / (1 << 17), 1e-10);
    ffts.push(out);

    // Peak spreading (frequency, then time)
    const sp = Float64Array.from(out);
    for (let p = 0; p < 1022; p++) sp[p] = Math.max(sp[p], sp[p + 1], sp[p + 2]);
    for (let p = 0; p < 1025; p++) {
      let max = sp[p];
      for (const back of [-1, -3, -6]) {
        const former = spread.at(spread.pos + back);
        if (former[p] > max) max = former[p];
        former[p] = max;
      }
    }
    spread.push(sp);

    // Peak recognition, 46 FFTs behind
    if (spread.written < 46) continue;
    const f46 = ffts.at(ffts.pos - 46);
    const s49 = spread.at(spread.pos - 49);
    for (let bin = 10; bin < 1015; bin++) {
      const v = f46[bin];
      if (v < 1 / 64 || v < s49[bin - 1]) continue;
      let maxN = 0;
      for (const o of [-10, -7, -4, -3, 1, 2, 5, 8]) maxN = Math.max(maxN, s49[bin + o]);
      if (v <= maxN) continue;
      let maxOther = maxN;
      for (const o of [-53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249]) {
        maxOther = Math.max(maxOther, spread.at(spread.pos + o)[bin - 1]);
      }
      if (v <= maxOther) continue;
      const mag = b => Math.log(Math.max(1 / 64, f46[b])) * 1477.3 + 6144;
      const m = mag(bin), before = mag(bin - 1), after = mag(bin + 1);
      const var1 = m * 2 - before - after;
      if (var1 <= 0) continue;
      const var2 = ((after - before) * 32) / var1;
      const correctedBin = bin * 64 + var2;
      const hz = correctedBin * (RATE / 2 / 1024 / 64);
      const band = hz > 250 && hz < 520 ? 0 : hz >= 520 && hz < 1450 ? 1 : hz >= 1450 && hz < 3500 ? 2 : hz >= 3500 && hz <= 5500 ? 3 : -1;
      if (band < 0) continue;
      peaks[band].push({ pass: spread.written - 46, mag: Math.trunc(m), bin: Math.trunc(correctedBin) });
    }
  }
  return { peaks, numberSamples };
}

function encodeSignature({ peaks, numberSamples }) {
  const parts = [];
  peaks.forEach((list, band) => {
    if (!list.length) return;
    const bytes = [];
    let pass = 0;
    const u16 = v => bytes.push(v & 255, (v >> 8) & 255);
    const u32 = v => bytes.push(v & 255, (v >>> 8) & 255, (v >>> 16) & 255, (v >>> 24) & 255);
    for (const pk of list) {
      if (pk.pass - pass >= 255) { bytes.push(0xff); u32(pk.pass); pass = pk.pass; }
      bytes.push(pk.pass - pass);
      u16(pk.mag);
      u16(pk.bin);
      pass = pk.pass;
    }
    const head = Buffer.alloc(8);
    head.writeUInt32LE(0x60030040 + band, 0);
    head.writeUInt32LE(bytes.length, 4);
    parts.push(head, Buffer.from(bytes), Buffer.alloc((4 - (bytes.length % 4)) % 4));
  });
  const contents = Buffer.concat(parts);
  const header = Buffer.alloc(48);
  header.writeUInt32LE(0xcafe2580, 0);
  header.writeUInt32LE(contents.length + 8, 8);
  header.writeUInt32LE(0x94119c00, 12);
  header.writeUInt32LE(3 << 27, 28); // 16000 Hz
  header.writeUInt32LE(Math.trunc(numberSamples + RATE * 0.24), 40);
  header.writeUInt32LE((15 << 19) + 0x40000, 44);
  const tag = Buffer.alloc(8);
  tag.writeUInt32LE(0x40000000, 0);
  tag.writeUInt32LE(contents.length + 8, 4);
  const buf = Buffer.concat([header, tag, contents]);
  buf.writeUInt32LE(zlib.crc32(buf.subarray(8)) >>> 0, 4);
  return buf;
}

async function recognize(pcm, fetchT) {
  const samples = pcm instanceof Int16Array ? pcm : new Int16Array(pcm.buffer || pcm);
  const sig = makeSignature(samples.subarray(0, RATE * 12));
  const total = sig.peaks.reduce((s, l) => s + l.length, 0);
  if (total < 20) return { match: null, reason: 'silence' };
  const uri = `data:audio/vnd.shazam.sig;base64,${encodeSignature(sig).toString('base64')}`;
  const u1 = crypto.randomUUID().toUpperCase(), u2 = crypto.randomUUID();
  const url = `https://amp.shazam.com/discovery/v5/fr/FR/android/-/tag/${u1}/${u2}?sync=true&webv3=true&sampling=true&connected=&shazamapiversion=v3&sharehub=true&video=v3`;
  const res = await fetchT(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Content-Language': 'fr_FR',
      'User-Agent': 'Dalvik/2.1.0 (Linux; U; Android 13; Pixel 7 Build/TQ3A.230901.001)',
    },
    body: JSON.stringify({
      geolocation: {},
      signature: { uri, samplems: Math.round((sig.numberSamples / RATE) * 1000) },
      timestamp: Date.now(),
      timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'Europe/Paris',
      context: {},
    }),
  }, 8000);
  if (!res.ok) return { match: null, reason: `http ${res.status}` };
  const j = await res.json();
  const t = j?.track;
  if (!t?.title) return { match: null, reason: 'nomatch' };
  return { match: { title: t.title, artist: t.subtitle || '', cover: t.images?.coverart || '' } };
}

module.exports = { recognize, makeSignature, encodeSignature };
