import { useSyncExternalStore } from 'react';

// Local listening history (this computer only), used for "Récemment écoutés" and the personal mixes.
const KEY = 'intermusic-history';
const MAX = 400;
const subs = new Set();
let plays = [];
const slim = t => ({
  // Imported playlists can carry numeric ids: always store text.
  id: String(t.id), name: String(t.name || ''), artist: String(t.artist || ''), artistId: t.artistId ? String(t.artistId) : '',
  imgUrl: t.imgUrl || '', album: t.album || '', duration: t.duration || 0,
});

try {
  const raw = JSON.parse(localStorage.getItem(KEY));
  // Normalise older entries (numeric ids from imported playlists made the home page crash).
  if (Array.isArray(raw)) plays = raw.filter(p => p?.t?.id && p.t.artist).map(p => ({ t: slim(p.t), at: Number(p.at) || 0 }));
} catch {}

let saveTimer = null;
const save = () => {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => { try { localStorage.setItem(KEY, JSON.stringify(plays)); } catch {} }, 400);
  subs.forEach(f => f());
};

// Called once a track has really been listened to (not on a skip).
export function recordPlay(track) {
  if (!track?.id || !track.artist) return;
  const last = plays[0];
  if (last && last.t.id === String(track.id) && Date.now() - last.at < 60_000) return;
  plays = [{ t: slim(track), at: Date.now() }, ...plays].slice(0, MAX);
  save();
}

export function clearHistory() {
  plays = [];
  save();
}

const subscribe = f => { subs.add(f); return () => subs.delete(f); };
const snapshot = () => plays;

// Distinct recent tracks, newest first.
export function recentTracks(list, n = 12) {
  const seen = new Set();
  const out = [];
  for (const p of list) {
    if (seen.has(p.t.id)) continue;
    seen.add(p.t.id);
    out.push(p.t);
    if (out.length >= n) break;
  }
  return out;
}

// Artists ranked by plays, recent plays weigh more (half-life of two weeks).
export function topArtists(list, n = 6) {
  const now = Date.now();
  const HALF = 14 * 86400_000;
  const map = new Map();
  for (const p of list) {
    const k = String(p.t.artistId || p.t.artist || '').toLowerCase();
    const w = 0.5 ** ((now - p.at) / HALF);
    const cur = map.get(k) || { id: p.t.artistId ? String(p.t.artistId) : '', name: String(p.t.artist || ''), imgUrl: p.t.imgUrl, score: 0, tracks: [] };
    cur.score += w;
    if (!cur.id && p.t.artistId) cur.id = String(p.t.artistId);
    if (cur.tracks.length < 8 && !cur.tracks.some(x => x.id === p.t.id)) cur.tracks.push(p.t);
    map.set(k, cur);
  }
  return [...map.values()].sort((a, b) => b.score - a.score).slice(0, n);
}

export default function useHistory() {
  return useSyncExternalStore(subscribe, snapshot);
}
