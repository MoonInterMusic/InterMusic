import { useSyncExternalStore } from 'react';

// Local listening history (this computer only), used for "Récemment écoutés" and the personal mixes.
const KEY = 'intermusic-history';
const MAX = 400;
const subs = new Set();
let plays = [];
try {
  const raw = JSON.parse(localStorage.getItem(KEY));
  if (Array.isArray(raw)) plays = raw;
} catch {}

const slim = t => ({
  id: t.id, name: t.name, artist: t.artist, artistId: t.artistId || '',
  imgUrl: t.imgUrl || '', album: t.album || '', duration: t.duration || 0,
});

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
  if (last && last.t.id === track.id && Date.now() - last.at < 60_000) return;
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
    const k = (p.t.artistId || p.t.artist).toLowerCase();
    const w = 0.5 ** ((now - p.at) / HALF);
    const cur = map.get(k) || { id: p.t.artistId, name: p.t.artist, imgUrl: p.t.imgUrl, score: 0, tracks: [] };
    cur.score += w;
    if (!cur.id && p.t.artistId) cur.id = p.t.artistId;
    if (cur.tracks.length < 8 && !cur.tracks.some(x => x.id === p.t.id)) cur.tracks.push(p.t);
    map.set(k, cur);
  }
  return [...map.values()].sort((a, b) => b.score - a.score).slice(0, n);
}

export default function useHistory() {
  return useSyncExternalStore(subscribe, snapshot);
}
