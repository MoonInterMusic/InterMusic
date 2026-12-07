import { getJSON, mapDzTrack } from './api';
import { topArtists } from './useHistory';

// Personal mixes built from this computer's listening history (Deezer artist graph, no account).
const KEY = 'intermusic-mixes';
const TTL = 12 * 3600_000;

const shuffle = arr => {
  const a = [...arr];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
};

const uniqTracks = list => {
  const seen = new Set();
  return list.filter(t => t?.id && !seen.has(t.id) && seen.add(t.id));
};

async function artistId(a) {
  if (a.id) return String(a.id);
  try {
    const r = await getJSON(`/search/artist?q=${encodeURIComponent(a.name)}&limit=1`);
    return r?.data?.[0]?.id ? String(r.data[0].id) : '';
  } catch { return ''; }
}

const topOf = async (id, n) => {
  try { return ((await getJSON(`/artist/${id}/top?limit=${n}`))?.data || []).map(mapDzTrack); } catch { return []; }
};
const relatedOf = async id => {
  try { return (await getJSON(`/artist/${id}/related?limit=12`))?.data || []; } catch { return []; }
};

// Spread tracks so the same artist never plays twice in a row when avoidable.
function interleave(groups) {
  const out = [];
  const qs = groups.map(g => [...g]).filter(g => g.length);
  while (qs.length) {
    for (let i = 0; i < qs.length; i++) {
      const t = qs[i].shift();
      if (t) out.push(t);
    }
    for (let i = qs.length - 1; i >= 0; i--) if (!qs[i].length) qs.splice(i, 1);
  }
  return out;
}

export function cachedMixes(history) {
  try {
    const c = JSON.parse(localStorage.getItem(KEY));
    const sig = topArtists(history, 4).map(a => a.name).join('|');
    if (c && c.sig === sig && Date.now() - c.at < TTL && Array.isArray(c.mixes)) return c.mixes;
  } catch {}
  return null;
}

export async function buildMixes(history) {
  const tops = topArtists(history, 5);
  if (!tops.length) return [];
  const known = new Set(topArtists(history, 200).map(a => String(a.name || '').toLowerCase()));
  const ids = await Promise.all(tops.map(artistId));
  const rel = await Promise.all(ids.map(id => (id ? relatedOf(id) : [])));

  const mixes = [];
  // One mix per favourite artist: their hits + three close artists.
  await Promise.all(tops.slice(0, 4).map(async (a, i) => {
    if (!ids[i]) return;
    const close = shuffle(rel[i]).slice(0, 3);
    const [own, ...others] = await Promise.all([topOf(ids[i], 8), ...close.map(r => topOf(r.id, 6))]);
    const tracks = uniqTracks(interleave([shuffle(own).slice(0, 7), ...others.map(o => shuffle(o).slice(0, 5))]));
    if (tracks.length < 6) return;
    mixes[i] = {
      id: `mix-${ids[i]}`,
      kind: 'artist',
      title: `Mix ${a.name}`,
      subtitle: [a.name, ...close.map(r => r.name)].slice(0, 3).join(', ') + ' et plus',
      covers: [tracks.find(t => t.artist === a.name)?.imgUrl || a.imgUrl, ...close.map(r => r.picture_big || r.picture_medium)].filter(Boolean).slice(0, 4),
      tracks,
    };
  }));

  // Discovery: artists close to your taste that you have never played.
  const fresh = [];
  const seenFresh = new Set();
  for (const r of shuffle(rel.flat())) {
    const k = String(r.name || '').toLowerCase();
    if (!k || known.has(k) || seenFresh.has(k)) continue;
    seenFresh.add(k);
    fresh.push(r);
    if (fresh.length >= 8) break;
  }
  if (fresh.length) {
    const lists = await Promise.all(fresh.map(r => topOf(r.id, 4)));
    const tracks = uniqTracks(interleave(lists.map(l => shuffle(l).slice(0, 3))));
    if (tracks.length >= 6) {
      mixes.unshift({
        id: 'mix-discover',
        kind: 'discover',
        title: 'Découvertes',
        subtitle: `${fresh.slice(0, 3).map(r => r.name).join(', ')} et d'autres artistes que tu n'as jamais écoutés`,
        covers: fresh.map(r => r.picture_big || r.picture_medium).filter(Boolean).slice(0, 4),
        tracks,
      });
    }
  }

  const out = mixes.filter(Boolean);
  try {
    localStorage.setItem(KEY, JSON.stringify({ sig: topArtists(history, 4).map(a => a.name).join('|'), at: Date.now(), mixes: out }));
  } catch {}
  return out;
}
