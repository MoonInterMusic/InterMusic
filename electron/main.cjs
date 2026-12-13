// InterMusic desktop: Deezer metadata + YouTube video search over IPC.
const { app, BrowserWindow, ipcMain, shell, session, screen, dialog } = require('electron');
const { registerSetupIpc, runUninstall } = require('./setup.cjs');
const http = require('http');
const dgram = require('dgram');
const os = require('os');
const fs = require('fs');
const path = require('path');
const discord = require('./discord.cjs');
const shazam = require('./shazam.cjs');
// The Windows release is a portable exe named InterMusic-Setup-x.y.z.exe: started under that name it is the installer.
const EXE_NAME = path.basename(process.env.PORTABLE_EXECUTABLE_FILE || process.env.APPIMAGE || process.execPath).toLowerCase();
const IS_UNINSTALL = process.argv.includes('--uninstall');
const IS_SETUP = !IS_UNINSTALL && (process.argv.includes('--setup') || process.env.INTERMUSIC_SETUP === '1' || EXE_NAME.includes('setup'));
// The installer must not share (and lock) the profile of an InterMusic that may be running.
if (IS_SETUP) app.setPath('userData', path.join(app.getPath('temp'), 'InterMusic-Setup-profile'));

// Reduce Chromium / V8 RAM footprint: cap V8 old-space, limit HTTP disk cache, disable unused subsystems.
app.commandLine.appendSwitch('js-flags', '--max-old-space-size=256');
app.commandLine.appendSwitch('disk-cache-size', String(50 * 1024 * 1024));
app.commandLine.appendSwitch('disable-features', 'Spellcheck,AutofillServerCommunication');
app.commandLine.appendSwitch('disable-background-networking');
app.commandLine.appendSwitch('disable-component-update');

// Fixed port: the YouTube embed needs an http origin, and localStorage ("Ma liste") is tied to it.
const PORT = 47831;
const DIST = path.join(__dirname, '..', 'dist');
const MIME = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.woff2': 'font/woff2', '.json': 'application/json' };

const fetchT = (url, opts = {}, ms = 5000) =>
  fetch(url, { ...opts, signal: AbortSignal.timeout(ms) });

ipcMain.handle('deezer', async (_, p) => (await fetchT(`https://api.deezer.com${p}`, {}, 6000)).json());

const UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
const RENDERER = /"videoRenderer":\{"videoId":"([\w-]{11})"/g;
const ANY_ID = /"videoId":"([\w-]{11})"/g;
const extract = (txt, re) => [...new Set([...txt.matchAll(re)].map(m => m[1]))].slice(0, 20);
const cleanQuery = q => q
  .replace(/\((?:feat\.?|ft\.?|with|remaster(?:ed)?|live|deluxe|version|edit|radio)[^)]*\)/gi, '')
  .replace(/\[[^\]]*\]/g, '')
  .replace(/\s+-\s+(?:remaster|live|radio|single|album|deluxe).*$/i, '')
  .replace(/\s{2,}/g, ' ')
  .trim();

// Search results survive restarts: a track already played starts instantly.
const CACHE_FILE = path.join(app.getPath('userData'), 'yt-cache.json');
const MAX_YT_CACHE = 500;
let ytCache = new Map();
try {
  const entries = Object.entries(JSON.parse(fs.readFileSync(CACHE_FILE, 'utf8')));
  ytCache = new Map(entries.slice(-MAX_YT_CACHE));
} catch {}
let saveTimer;
const saveCache = () => {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => fs.promises.writeFile(CACHE_FILE, JSON.stringify(Object.fromEntries(ytCache))).catch(() => {}), 2000);
};
const setYtCache = (key, val) => {
  ytCache.delete(key);
  ytCache.set(key, val);
  if (ytCache.size > MAX_YT_CACHE) ytCache.delete(ytCache.keys().next().value);
  saveCache();
};
const ytInFlight = new Map();

const norm = s => (s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9\s]/g, ' ').replace(/\s+/g, ' ').trim();
const parseLen = txt => {
  if (!txt) return 0;
  const p = txt.split(':').map(Number);
  if (p.some(Number.isNaN)) return 0;
  return p.length === 3 ? p[0] * 3600 + p[1] * 60 + p[2] : p.length === 2 ? p[0] * 60 + p[1] : 0;
};
const JUNK_WORDS = ['karaoke', 'instrumental', '8d audio', '8d', 'slowed', 'reverb', 'nightcore', 'sped up', 'speed up', 'reaction', 'tutorial', 'cover', 'live', 'concert', 'acoustic', 'acoustique', 'remix', 'mashup', 'bass boosted', 'extended', 'piano', 'lofi', 'version', 'skyrock', 'session', 'freestyle'];

function extractVideos(json) {
  const out = [];
  const walk = node => {
    if (!node || typeof node !== 'object') return;
    if (node.videoRenderer?.videoId) {
      const v = node.videoRenderer;
      out.push({
        id: v.videoId,
        title: (v.title?.runs || []).map(r => r.text).join(''),
        author: v.ownerText?.runs?.[0]?.text || '',
        dur: parseLen(v.lengthText?.simpleText),
      });
      return;
    }
    if (Array.isArray(node)) node.forEach(walk);
    else Object.values(node).forEach(walk);
  };
  walk(json);
  return out;
}

function rankVideos(videos, title, artist, targetDur) {
  const words = s => new Set(norm(s).split(' ').filter(w => w.length > 1));
  // Title words that actually identify the song (drop "feat", "remix" style noise kept in Deezer titles).
  const tWords = [...words(title)].filter(w => !['feat', 'ft', 'with', 'version', 'edit', 'radio', 'remaster', 'remastered', 'original', 'mix'].includes(w));
  const aWords = [...words(artist)].filter(w => w.length > 1);
  const nt = norm(title);
  const mainArtist = norm(String(artist || '').split(/,|&| feat.?| ft.?| x /i)[0]);
  const seen = new Set();
  const scored = [];

  for (const v of videos) {
    if (!v.id || seen.has(v.id)) continue;
    seen.add(v.id);
    const vt = norm(v.title);
    const va = norm(v.author);
    const vtW = words(v.title);
    const combinedW = new Set([...vtW, ...words(v.author)]);

    // Covers, live versions, sped up / slowed edits… unless the track itself is one.
    if (JUNK_WORDS.some(j => ` ${vt} ${va} `.includes(` ${j} `) && !nt.includes(j))) continue;
    if (targetDur > 45 && v.dur > 0 && (v.dur < 35 || v.dur > targetDur * 1.8)) continue;

    // Whole-word matches: the title must be there, and so must the artist.
    const matchedTitle = tWords.filter(w => vtW.has(w)).length;
    if (tWords.length && matchedTitle / tWords.length < 0.7) continue;
    const matchedArtist = aWords.filter(w => combinedW.has(w)).length;
    const topic = va.endsWith(' topic') && mainArtist && va.startsWith(mainArtist);
    if (aWords.length && !matchedArtist && !topic) continue;

    let score = (matchedTitle / Math.max(1, tWords.length)) * 40 + (matchedArtist / Math.max(1, aWords.length)) * 25;
    if (vt.includes(nt)) score += 15;
    // "Artist - Topic" channels carry the exact studio audio from YouTube Music.
    if (topic) score += 45;
    else if (mainArtist && (va === mainArtist || va.startsWith(mainArtist + ' ') || va.includes('vevo'))) score += 25;
    else if (va.includes('official') || va.includes('officiel')) score += 10;
    if (/(clip|music video|video officielle|official video)/.test(vt)) score -= 15; // clips often have intros / outros
    else if (/(audio|official audio|audio officiel|visualizer)/.test(vt)) score += 10;
    if (targetDur > 0 && v.dur > 0) {
      const diff = Math.abs(v.dur - targetDur);
      score += diff <= 2 ? 40 : diff <= 5 ? 30 : diff <= 10 ? 15 : diff <= 20 ? 0 : -40;
    }
    scored.push({ id: v.id, score });
  }
  scored.sort((a, b) => b.score - a.score);
  return scored.map(x => x.id).slice(0, 15);
}

// InnerTube JSON search (videos only) returning structured videoRenderer items.
async function innertubeVideos(q) {
  const res = await fetchT('https://www.youtube.com/youtubei/v1/search?prettyPrint=false', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'User-Agent': UA },
    body: JSON.stringify({ context: { client: { clientName: 'WEB', clientVersion: '2.20240101.00.00', hl: 'fr' } }, query: q, params: 'EgIQAQ%3D%3D' }),
  }, 4500);
  if (!res.ok) throw new Error(`YouTube ${res.status}`);
  return extractVideos(await res.json());
}

async function scrape(q) {
  const res = await fetchT(`https://www.youtube.com/results?search_query=${encodeURIComponent(q)}`, {
    headers: { 'User-Agent': UA, 'Accept-Language': 'fr-FR,fr;q=0.9,en;q=0.8', Cookie: 'CONSENT=YES+1; SOCS=CAI' },
  }, 5000);
  if (!res.ok) throw new Error(`YouTube ${res.status}`);
  const html = await res.text();
  const ids = extract(html, RENDERER);
  return ids.length ? ids : extract(html, ANY_ID);
}

async function resolveYt({ q, title, artist, duration }) {
  const simplified = cleanQuery(q).replace(/\baudio\b/gi, '').trim();
  const queries = [innertubeVideos(q)];
  if (simplified) queries.push(innertubeVideos(`${simplified} lyrics`));
  const settled = await Promise.allSettled(queries);
  const allVideos = settled.flatMap(r => (r.status === 'fulfilled' ? r.value : []));
  let ids = title ? rankVideos(allVideos, title, artist, duration) : [...new Set(allVideos.map(v => v.id))].slice(0, 15);
  if (!ids.length && allVideos.length && !title) ids = [...new Set(allVideos.map(v => v.id))].slice(0, 15);
  if (!ids.length) {
    const fallbacks = [scrape(q)];
    if (simplified && simplified.toLowerCase() !== q.toLowerCase()) fallbacks.push(scrape(simplified));
    const fb = await Promise.allSettled(fallbacks);
    ids = [...new Set(fb.flatMap(r => (r.status === 'fulfilled' ? r.value : [])))].slice(0, 15);
  }
  return ids;
}

// Up to 15 matched & ranked YouTube video ids for a query.
ipcMain.handle('yt', async (_, payload) => {
  const opts = typeof payload === 'string' ? { q: payload, title: '', artist: '', duration: 0 } : payload;
  const key = `v4:${opts.q.trim().toLowerCase()}:${opts.duration || 0}`; // v4: stricter matching, old picks ignored
  const cached = ytCache.get(key);
  if (cached && cached.length) return cached;
  if (!ytInFlight.has(key)) {
    ytInFlight.set(key, resolveYt(opts).then(ids => {
      if (ids.length) setYtCache(key, ids);
      return ids;
    }).finally(() => ytInFlight.delete(key)));
  }
  return ytInFlight.get(key);
});

// Direct ad-free audio stream resolution (VISIONOS InnerTube profile + visitorData, inspired by tryliner/desktop).
const VISITOR_RE = /Cg[s-v][A-Za-z0-9_-]{20,}(?:%3D|=){0,2}/;
let visitorCache = { value: '', expiresAt: 0 };
async function getVisitorData() {
  if (visitorCache.value && Date.now() < visitorCache.expiresAt) return visitorCache.value;
  const res = await fetchT('https://www.youtube.com/sw.js_data', { headers: { 'User-Agent': UA } }, 4500);
  const txt = await res.text();
  const m = txt.match(VISITOR_RE);
  if (m) visitorCache = { value: m[0], expiresAt: Date.now() + 6 * 3600_000 };
  return visitorCache.value;
}

const VISIONOS_UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
ipcMain.handle('yt-audio', async (_, videoId) => {
  try {
    const visitorData = await getVisitorData();
    const res = await fetchT('https://www.youtube.com/youtubei/v1/player?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': VISIONOS_UA,
        'X-YouTube-Client-Name': '101',
        'X-YouTube-Client-Version': '1.02',
        Origin: 'https://www.youtube.com',
      },
      body: JSON.stringify({
        videoId,
        contentCheckOk: true,
        racyCheckOk: true,
        context: {
          client: {
            clientName: 'VISIONOS',
            clientVersion: '1.02',
            hl: 'fr',
            gl: 'FR',
            visitorData,
            userAgent: VISIONOS_UA,
            osName: 'visionOS',
            osVersion: '26.5.23O471',
            deviceMake: 'Apple',
            deviceModel: 'RealityDevice17,1',
          },
        },
      }),
    }, 5000);
    if (!res.ok) return null;
    const j = await res.json();
    if (j.playabilityStatus?.status !== 'OK') return null;
    // Best audio first: Opus 48 kHz (itag 251) beats AAC 128k at the same bitrate; skip
    // dynamic-range-compressed (DRC) variants, then highest bitrate wins.
    const score = f => (f.mimeType.includes('opus') ? 1e7 : 0) + (f.isDrc || /drc/i.test(f.xtags || '') ? -2e7 : 0) + (f.averageBitrate || f.bitrate || 0);
    const formats = (j.streamingData?.adaptiveFormats || [])
      .filter(f => f.mimeType?.startsWith('audio/') && f.url)
      .sort((a, b) => score(b) - score(a));
    const ac = j.playerConfig?.audioConfig || {};
    const loud = Number(ac.trackAbsoluteLoudnessLkfs ?? ac.perceptualLoudnessDb);
    const target = Number(ac.loudnessTargetLkfs) || -14;
    for (const best of formats.slice(0, 3)) {
      const probe = await fetchT(best.url, { method: 'HEAD' }, 4000).catch(() => null);
      if (!probe?.ok) continue;
      return {
        url: best.url,
        mimeType: best.mimeType,
        bitrate: best.averageBitrate || best.bitrate || 0,
        sampleRate: Number(best.audioSampleRate) || 0,
        // dB to apply to reach YouTube's loudness target (negative = track is louder than target).
        loudnessGain: Number.isFinite(loud) ? target - loud : 0,
        duration: Number(j.videoDetails?.lengthSeconds || 0),
      };
    }
    return null;
  } catch {
    return null;
  }
});

// Live lyrics for Discord: follow the playback clock and push the current line.
let discordLyrics = true;
const rpcLyrics = { key: '', lines: [], pos: 0, at: 0, timer: null };

function parseLrc(lrc) {
  const out = [];
  for (const raw of String(lrc || '').split('\n')) {
    const ms = [...raw.matchAll(/\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]/g)];
    if (!ms.length) continue;
    const text = raw.replace(/\[[^\]]*\]/g, '').trim();
    for (const m of ms) out.push({ time: +m[1] * 60 + +m[2] + (m[3] ? +m[3].padEnd(3, '0') : 0) / 1000, text });
  }
  return out.sort((a, b) => a.time - b.time);
}

function stopRpcLyrics() {
  clearTimeout(rpcLyrics.timer);
  rpcLyrics.timer = null;
  discord.setLyric('');
}

// Discord takes ~1 s to show an update: aim slightly ahead.
const RPC_LEAD = 1.0;
const rpcLyricIndex = () => {
  const { lines } = rpcLyrics;
  const t = rpcLyrics.pos + (Date.now() - rpcLyrics.at) / 1000 + RPC_LEAD;
  let i = -1;
  while (i + 1 < lines.length && lines[i + 1].time <= t) i++;
  return { i, t };
};
discord.setLyricSource(() => {
  if (!discordLyrics || !rpcLyrics.lines.length) return '';
  const { i } = rpcLyricIndex();
  return i >= 0 ? rpcLyrics.lines[i].text : '';
});

function tickRpcLyrics() {
  clearTimeout(rpcLyrics.timer);
  const { lines } = rpcLyrics;
  if (!lines.length) return;
  const { i, t } = rpcLyricIndex();
  discord.setLyric(i >= 0 ? lines[i].text : '');
  const next = lines[i + 1];
  if (next) rpcLyrics.timer = setTimeout(tickRpcLyrics, Math.max(200, (next.time - t) * 1000 + 20));
}

ipcMain.handle('discord-rpc', async (_, payload) => {
  const t = payload?.track;
  if (!t || !payload?.playing) { stopRpcLyrics(); return discord.clear(); }
  rpcLyrics.pos = payload.time || 0;
  rpcLyrics.at = Date.now();
  const key = `${t.id || ''}::${t.artist}::${t.name}`;
  if (!payload.positionOnly) {
    discord.setActivity({
    title: t.name,
    artist: t.artist,
    artistId: t.artistId,
    cover: t.imgUrl,
    duration: payload.duration || t.duration || 0,
    position: payload.time || 0,
    playing: true,
  });
  }
  if (!discordLyrics) { stopRpcLyrics(); return; }
  if (key !== rpcLyrics.key) {
    rpcLyrics.key = key;
    rpcLyrics.lines = [];
    stopRpcLyrics();
    const lyr = await getLyrics({ artist: t.artist, title: t.name, album: t.album, duration: payload.duration || t.duration }).catch(() => null);
    if (rpcLyrics.key !== key) return;
    rpcLyrics.lines = parseLrc(lyr?.synced);
  }
  tickRpcLyrics();
});

// Song recognition from the microphone: 16 kHz mono PCM (Int16) -> Shazam match.
ipcMain.handle('recognize', async (_, pcm) => {
  try { return await shazam.recognize(new Int16Array(pcm), fetchT); } catch (e) { return { match: null, reason: String(e?.message || e) }; }
});

// Sung lyrics -> candidate songs: YouTube finds a song from a few words of its lyrics (lyric videos).
ipcMain.handle('lyrics-search', async (_, text) => {
  const q = String(text || '').trim();
  if (q.length < 6) return [];
  try {
    const vids = await innertubeVideos(`${q} paroles`);
    return vids.slice(0, 8).map(v => ({ title: v.title, author: v.author }));
  } catch { return []; }
});

// Fetch synced/plain lyrics from LRCLIB (no API key required).
const MAX_LYRICS_CACHE = 50;
const lyricsCache = new Map();
ipcMain.handle('lyrics', (_, payload) => getLyrics(payload));
async function getLyrics({ artist, title, album, duration }) {
  const cleanTitle = cleanQuery(title || '');
  const cleanArtist = cleanQuery(artist || '');
  const dur = Math.round(Number(duration) || 0);
  const key = `${cleanArtist.toLowerCase()}::${cleanTitle.toLowerCase()}::${dur}`;
  if (lyricsCache.has(key)) return lyricsCache.get(key);

  const params = new URLSearchParams({ artist_name: cleanArtist, track_name: cleanTitle });
  if (album) params.set('album_name', cleanQuery(album));
  if (dur) params.set('duration', String(dur));

  let hit = null;
  try {
    const res = await fetchT(`https://lrclib.net/api/get?${params}`, { headers: { 'User-Agent': 'InterMusic/1.0' } }, 5000);
    if (res.ok) hit = await res.json();
  } catch {}

  // No synced version for this exact edit: search and pick the synced entry whose length is closest to what's playing.
  if (!hit || !hit.syncedLyrics) {
    try {
      const sq = new URLSearchParams({ track_name: cleanTitle, artist_name: cleanArtist });
      const res = await fetchT(`https://lrclib.net/api/search?${sq}`, { headers: { 'User-Agent': 'InterMusic/1.0' } }, 5000);
      if (res.ok) {
        const list = await res.json();
        if (Array.isArray(list) && list.length) {
          const gap = x => (dur && x.duration ? Math.abs(x.duration - dur) : 0);
          const synced = list.filter(x => x.syncedLyrics).sort((a, b) => gap(a) - gap(b));
          hit = synced[0] || hit || list.find(x => x.plainLyrics) || null;
        }
      }
    } catch {}
  }

  const out = hit ? { synced: hit.syncedLyrics || '', plain: hit.plainLyrics || '', instrumental: !!hit.instrumental, duration: hit.duration || 0 } : null;
  if (out) {
    lyricsCache.delete(key);
    lyricsCache.set(key, out);
    if (lyricsCache.size > MAX_LYRICS_CACHE) lyricsCache.delete(lyricsCache.keys().next().value);
  }
  return out;
}

// Import a Spotify or Deezer playlist/album from its share link (no account needed).
const LINK = /(spotify|deezer)\.com\/(?:[\w-]+\/)*(playlist|album)\/(\w+)/;
ipcMain.handle('playlist', async (_, url) => {
  let m = url.match(LINK);
  if (!m) m = (await fetch(url.trim(), { headers: { 'User-Agent': UA } })).url.match(LINK); // short links
  if (!m) throw new Error('Lien non reconnu');
  const [, site, kind, id] = m;
  if (site === 'deezer') {
    const dz = p => fetch(`https://api.deezer.com/${kind}/${id}${p}`).then(r => r.json());
    const info = await dz('');
    if (info.error) throw new Error('Playlist introuvable');
    // Every track: follow Deezer's pages until the end (no size limit).
    const all = [];
    let next = `https://api.deezer.com/${kind}/${id}/tracks?limit=400&index=0`;
    for (let guard = 0; next && guard < 100; guard++) {
      const page = await fetch(next).then(r => r.json());
      if (page.error) break;
      all.push(...(page.data || []));
      next = page.next || null;
    }
    const list = { data: all };
    const cover = info.picture_xl || info.cover_xl;
    return {
      id: `dz-${id}`, name: info.title, imgUrl: cover, source: 'Deezer',
      tracks: (list.data || []).map(t => ({
        id: t.id, name: t.title, artist: t.artist?.name, artistId: t.artist?.id,
        imgUrl: t.album?.cover_big || cover, album: t.album?.title, duration: t.duration,
      })),
    };
  }
  const html = await (await fetch(`https://open.spotify.com/embed/${kind}/${id}`, { headers: { 'User-Agent': UA } })).text();
  const data = html.match(/<script id="__NEXT_DATA__" type="application\/json">([\s\S]*?)<\/script>/);
  const e = data && JSON.parse(data[1]).props?.pageProps?.state?.data?.entity;
  if (!e?.trackList) throw new Error('Playlist introuvable');
  const cover = e.coverArt?.sources?.at(-1)?.url;
  return {
    id: `sp-${id}`, name: e.name || e.title, imgUrl: cover, source: 'Spotify',
    tracks: e.trackList.map(t => ({ id: t.uid, name: t.title, artist: t.subtitle, imgUrl: cover, duration: Math.round(t.duration / 1000) })),
  };
});

function serve() {
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      let file = path.join(DIST, decodeURIComponent(req.url.split('?')[0]));
      if (!file.startsWith(DIST) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(DIST, 'index.html');
      res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream' });
      fs.createReadStream(file).pipe(res);
    });
    server.once('error', err => {
      if (err.code === 'EADDRINUSE') server.listen(0, '127.0.0.1', () => resolve(server.address().port));
      else reject(err);
    });
    server.listen(PORT, '127.0.0.1', () => resolve(PORT));
  });
}

let mainWin = null;
let miniWin = null;
let miniEnabled = true;
let latestMiniState = { track: null, playing: false, liked: false };
let activeBaseUrl = 'http://localhost:5173';

ipcMain.on('win-action', (_, action) => {
  if (!mainWin || mainWin.isDestroyed()) return;
  if (action === 'min') mainWin.minimize();
  else if (action === 'max') mainWin.isMaximized() ? mainWin.unmaximize() : mainWin.maximize();
  else if (action === 'close') mainWin.close();
});

function destroyMini() {
  if (miniWin && !miniWin.isDestroyed()) miniWin.destroy();
  miniWin = null;
}

ipcMain.handle('set-settings', (_, s) => {
  if (typeof s?.miniPlayer === 'boolean') miniEnabled = s.miniPlayer;
  if (typeof s?.discordLyrics === 'boolean') {
    discordLyrics = s.discordLyrics;
    if (!discordLyrics) stopRpcLyrics(); else tickRpcLyrics();
  }
  if (typeof s?.discordClientId === 'string') discord.setClientId(s.discordClientId);
  if (!miniEnabled) destroyMini();
});

ipcMain.handle('clear-yt-cache', () => {
  ytCache.clear();
  try { fs.unlinkSync(CACHE_FILE); } catch {}
});

ipcMain.on('mini-state', (_, state) => {
  latestMiniState = state || latestMiniState;
  if (miniWin && !miniWin.isDestroyed()) miniWin.webContents.send('mini-state', latestMiniState);
});

ipcMain.handle('mini-get-state', () => latestMiniState);

ipcMain.on('mini-action', (_, action) => {
  if (action === 'restore') {
    if (mainWin && !mainWin.isDestroyed()) {
      if (mainWin.isMinimized()) mainWin.restore();
      mainWin.show();
      mainWin.focus();
    }
    destroyMini();
    return;
  }
  if (mainWin && !mainWin.isDestroyed()) mainWin.webContents.send('mini-action', action);
});

function ensureMini() {
  if (miniWin && !miniWin.isDestroyed()) return miniWin;
  const wa = screen.getPrimaryDisplay().workArea;
  miniWin = new BrowserWindow({
    width: 380,
    height: 84,
    x: wa.x + wa.width - 396,
    y: wa.y + wa.height - 100,
    frame: false,
    transparent: true,
    alwaysOnTop: true,
    resizable: false,
    skipTaskbar: true,
    show: false,
    webPreferences: { preload: path.join(__dirname, 'preload.cjs'), spellcheck: false },
  });
  miniWin.loadURL(`${activeBaseUrl}?mini=1`);
  miniWin.webContents.once('did-finish-load', () => {
    if (!miniWin.isDestroyed()) miniWin.webContents.send('mini-state', latestMiniState);
  });
  return miniWin;
}

const ICON = path.join(__dirname, '..', 'build', 'icon.png');

// Local Wi-Fi Remote Control server (HTTP :47832 + UDP discovery beacon :47833) for InterMusic iOS.
let remoteServer = null;
let remoteBeaconTimer = null;
function startRemoteServer() {
  if (remoteServer) return;
  try {
    remoteServer = http.createServer((req, res) => {
      res.setHeader('Access-Control-Allow-Origin', '*');
      res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
      if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
      if (req.method === 'GET' && req.url === '/api/remote/state') {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        return res.end(JSON.stringify({ host: os.hostname(), state: latestMiniState || null }));
      }
      if (req.method === 'POST' && req.url === '/api/remote/action') {
        let body = '';
        req.on('data', chunk => { body += chunk; if (body.length > 4096) req.destroy(); });
        req.on('end', () => {
          try {
            const payload = JSON.parse(body || '{}');
            const action = payload.action;
            if (['toggle', 'next', 'prev', 'like', 'mute', 'seek', 'volume'].includes(action) && mainWin && !mainWin.isDestroyed()) {
              mainWin.webContents.send('mini-action', payload.value !== undefined ? payload : action);
            }
            res.writeHead(200, { 'Content-Type': 'application/json' });
            res.end(JSON.stringify({ ok: true }));
          } catch {
            res.writeHead(400); res.end();
          }
        });
        return;
      }
      res.writeHead(404); res.end();
    });
    remoteServer.on('error', () => {});
    remoteServer.listen(47832, '0.0.0.0');

    const sock = dgram.createSocket('udp4');
    sock.on('error', () => {});
    sock.bind(() => {
      try { sock.setBroadcast(true); } catch {}
      const payload = Buffer.from(JSON.stringify({ app: 'InterMusic', host: os.hostname(), port: 47832 }));
      const sendBeacon = () => { try { sock.send(payload, 0, payload.length, 47833, '255.255.255.255'); } catch {} };
      sendBeacon();
      remoteBeaconTimer = setInterval(sendBeacon, 2000);
      remoteBeaconTimer.unref();
    });
  } catch {}
}

async function createWindow() {
  if (IS_SETUP) {
    const win = new BrowserWindow({
      width: 880, height: 560, resizable: false, maximizable: false, frame: false,
      title: 'Installer InterMusic', backgroundColor: '#0c0c0e',
      ...(fs.existsSync(ICON) ? { icon: ICON } : {}),
      webPreferences: { preload: path.join(__dirname, 'preload.cjs') },
    });
    mainWin = win;
    registerSetupIpc(() => mainWin);
    activeBaseUrl = app.isPackaged ? `http://127.0.0.1:${await serve()}` : 'http://localhost:5173';
    win.loadURL(`${activeBaseUrl}?setup=1`);
    return;
  }
  const win = new BrowserWindow({
    width: 1280, height: 820, minWidth: 900, minHeight: 600,
    frame: false,
    title: 'InterMusic', backgroundColor: '#0c0c0e', autoHideMenuBar: true,
    ...(fs.existsSync(ICON) ? { icon: ICON } : {}),
    webPreferences: { preload: path.join(__dirname, 'preload.cjs'), spellcheck: false },
  });
  mainWin = win;
  win.on('maximize', () => win.webContents.send('win-max', true));
  win.on('unmaximize', () => win.webContents.send('win-max', false));
  win.webContents.setWindowOpenHandler(({ url }) => { shell.openExternal(url); return { action: 'deny' }; });
  if (app.isPackaged) {
    const port = await serve();
    activeBaseUrl = `http://127.0.0.1:${port}`;
  } else {
    activeBaseUrl = 'http://localhost:5173';
  }
  win.loadURL(activeBaseUrl);
  win.on('minimize', () => {
    if (miniEnabled && latestMiniState?.track) {
      const m = ensureMini();
      m.webContents.send('mini-state', latestMiniState);
      m.showInactive();
    }
  });
  win.on('restore', destroyMini);
  win.on('show', destroyMini);
  win.on('closed', () => {
    destroyMini();
    discord.clear();
  });
}

if (IS_UNINSTALL) {
  app.whenReady().then(() => runUninstall({ quiet: process.argv.includes('--quiet') }));
} else if (!IS_SETUP && !app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance', () => {
    const w = BrowserWindow.getAllWindows()[0];
    if (!w) return;
    if (w.isMinimized()) w.restore();
    w.show();
    w.focus();
  });
  app.whenReady().then(async () => {
    session.defaultSession.webRequest.onHeadersReceived({ urls: ['*://*.googlevideo.com/*'] }, (details, cb) => {
      const headers = { ...details.responseHeaders, 'Access-Control-Allow-Origin': ['*'] };
      cb({ responseHeaders: headers });
    });
    createWindow();
    if (!IS_SETUP) startRemoteServer();
    if (app.isPackaged && !IS_SETUP) {
      setTimeout(async () => {
        try {
          const r = await fetchT('https://api.github.com/repos/MoonInterMusic/InterMusic/releases?per_page=20', {
            headers: { 'User-Agent': 'InterMusic' },
          }, 6000);
          if (!r.ok) return;
          const list = await r.json();
          const rel = Array.isArray(list) ? list.find(x => !x.draft && !x.prerelease && /^v\d/.test(String(x.tag_name || ''))) : null;
          if (!rel) return;
          const latest = String(rel.tag_name || '').replace(/^v/, '');
          const cur = app.getVersion();
          const cmp = (a, b) => a.split('.').map(Number).reduce((acc, v, i) => acc || (v - (b.split('.').map(Number)[i] || 0)), 0);
          if (!latest || cmp(latest, cur) <= 0 || !mainWin || mainWin.isDestroyed()) return;
          const { response } = await dialog.showMessageBox(mainWin, {
            type: 'info',
            title: 'Mise à jour disponible',
            message: `InterMusic v${latest} est disponible (actuelle : v${cur}).`,
            buttons: ['Télécharger', 'Plus tard'],
            defaultId: 0,
          });
          if (response === 0 && rel.html_url) shell.openExternal(rel.html_url);
        } catch {}
      }, 4000).unref();
    }
  });
  app.on('window-all-closed', () => {
    discord.clear();
    app.quit();
    setTimeout(() => app.exit(0), 250).unref();
  });
}
