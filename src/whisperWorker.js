// Transcribes sung lyrics locally (Whisper via Transformers.js). Runs in a worker so the UI never freezes;
// the model is downloaded once from Hugging Face and then served from the browser cache.
import { pipeline, env } from '@huggingface/transformers';

env.allowLocalModels = false;

let asr = null;
const load = progress => {
  asr ||= pipeline('automatic-speech-recognition', 'onnx-community/whisper-base', {
    dtype: 'q8',
    device: 'wasm',
    progress_callback: progress,
  });
  return asr;
};

self.onmessage = async e => {
  const { type, audio } = e.data || {};
  try {
    if (type === 'load') {
      await load(p => {
        if (p.status === 'progress' && p.total) self.postMessage({ type: 'progress', file: p.file, loaded: p.loaded, total: p.total });
      });
      self.postMessage({ type: 'ready' });
      return;
    }
    if (type === 'transcribe') {
      const run = await load();
      const out = await run(audio, { task: 'transcribe', chunk_length_s: 30 });
      self.postMessage({ type: 'text', text: String(out?.text || '').trim() });
    }
  } catch (err) {
    self.postMessage({ type: 'error', error: String(err?.message || err) });
  }
};
