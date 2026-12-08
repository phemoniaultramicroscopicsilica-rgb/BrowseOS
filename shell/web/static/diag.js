(() => {
'use strict';
const box = document.getElementById('results');
function row(name, status, detail) {
  const r = document.createElement('div'); r.className = 'row';
  const m = document.createElement('span'); m.className = 'main'; m.textContent = name;
  const s = document.createElement('span'); s.className = 'side'; s.textContent = status + (detail ? ' \u2013 ' + detail : '');
  if (status === 'FAIL') s.style.color = 'var(--danger)';
  r.append(m, s); box.append(r);
}
const v = document.createElement('video'), a = document.createElement('audio');
const can = (el, t) => el.canPlayType(t) || 'no';
const mse = (t) => (window.MediaSource && MediaSource.isTypeSupported(t)) ? 'yes' : 'no';
const media = [
  ['H.264 (MP4)', 'video/mp4; codecs="avc1.640028"'], ['VP9 (WebM)', 'video/webm; codecs="vp9"'],
  ['AV1 (MP4)', 'video/mp4; codecs="av01.0.05M.08"'], ['AAC (MP4)', 'audio/mp4; codecs="mp4a.40.2"'],
  ['Opus (WebM)', 'audio/webm; codecs="opus"'], ['MP3', 'audio/mpeg'], ['FLAC', 'audio/flac'], ['WAV', 'audio/wav'],
];
for (const [n, t] of media) {
  const c = can(t.startsWith('video') ? v : a, t), m = mse(t);
  row(n, c !== 'no' || m === 'yes' ? 'PASS' : 'FAIL', 'canPlayType=' + c + ', MSE=' + m);
}
function gl(kind) {
  try {
    const c = document.createElement('canvas').getContext(kind);
    if (!c) return ['FAIL', 'unavailable'];
    const e = c.getExtension('WEBGL_debug_renderer_info');
    const r = e ? c.getParameter(e.UNMASKED_RENDERER_WEBGL) : 'unknown renderer';
    return ['PASS', r + (/swiftshader|llvmpipe|software/i.test(r) ? ' (SOFTWARE rendering)' : '')];
  } catch (e) { return ['FAIL', String(e)]; }
}
for (const k of ['webgl', 'webgl2']) row(k.toUpperCase(), ...gl(k));
let wasm = false;
try { wasm = WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0])); } catch (e) {}
row('WebAssembly', wasm ? 'PASS' : 'FAIL');
row('Web Audio', (window.AudioContext || window.webkitAudioContext) ? 'PASS' : 'FAIL');
row('Fullscreen API', document.fullscreenEnabled ? 'PASS' : 'FAIL');
row('Touch points', navigator.maxTouchPoints > 0 ? 'PASS' : 'INFO', 'maxTouchPoints=' + navigator.maxTouchPoints);
row('Local storage', (() => { try { localStorage.setItem('t', '1'); localStorage.removeItem('t'); return 'PASS'; } catch (e) { return 'FAIL'; } })());
row('Web Crypto / HTTPS stack', window.crypto && crypto.subtle ? 'PASS' : 'FAIL', 'secure context: ' + window.isSecureContext);
row('Service workers', 'serviceWorker' in navigator ? 'PASS' : 'INFO', window.isSecureContext ? '' : 'needs a secure context; this page is plain http on 127.0.0.1');

(async () => {
  try {
    const db = await new Promise((ok, no) => { const q = indexedDB.open('browseos-diag', 1); q.onsuccess = () => ok(q.result); q.onerror = () => no(q.error); });
    db.close(); indexedDB.deleteDatabase('browseos-diag'); row('IndexedDB', 'PASS');
  } catch (e) { row('IndexedDB', 'FAIL', String(e)); }
  try {
    const pc = new RTCPeerConnection(); pc.createDataChannel('x'); const o = await pc.createOffer(); await pc.setLocalDescription(o); pc.close();
    row('WebRTC', 'PASS', 'offer created');
  } catch (e) { row('WebRTC', 'FAIL', String(e)); }
  if (navigator.mediaCapabilities) {
    const cfgs = [['H.264 decode', 'video/mp4; codecs="avc1.640028"'], ['VP9 decode', 'video/webm; codecs="vp09.00.40.08"'], ['AV1 decode', 'video/mp4; codecs="av01.0.08M.08"']];
    for (const [n, ct] of cfgs) {
      try {
        const r = await navigator.mediaCapabilities.decodingInfo({ type: 'file', video: { contentType: ct, width: 1920, height: 1080, bitrate: 6e6, framerate: 30 } });
        row(n + ' 1080p30', r.supported ? 'PASS' : 'FAIL', r.supported ? (r.powerEfficient ? 'power efficient (likely hardware)' : 'software decode') : '');
      } catch (e) { row(n, 'FAIL', String(e)); }
    }
  }
})();
})();
