(() => {
'use strict';
const TOKEN = document.querySelector('meta[name=browseos-token]').content;
const VIEW = location.pathname.replace(/^\/+|\/+$/g, '') || 'home';
const root = document.getElementById('app');
const $ = (s, r = document) => r.querySelector(s);

// Element builder. Text goes through createTextNode, so SSIDs and device names can never inject markup.
function h(tag, props, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (v !== false && v != null) e.setAttribute(k, v === true ? '' : v);
  }
  for (const kid of kids.flat()) {
    if (kid == null || kid === false) continue;
    e.append(kid.nodeType ? kid : document.createTextNode(String(kid)));
  }
  return e;
}

async function api(path, body) {
  const opt = { headers: { 'X-BrowseOS-Token': TOKEN } };
  if (body !== undefined) {
    opt.method = 'POST';
    opt.headers['Content-Type'] = 'application/json';
    opt.body = JSON.stringify(body);
  }
  const r = await fetch('/api/' + path, opt);
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || r.statusText);
  return j;
}

let toastTimer;
function toast(msg) {
  const t = $('#toast');
  t.textContent = msg;
  t.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove('show'), 2800);
}
async function safe(fn) { try { return await fn(); } catch (e) { toast(e.message || 'Something went wrong'); } }

function applyTheme(t) { document.documentElement.dataset.theme = t === 'light' ? 'light' : 'dark'; }
async function loadStatus() { const s = await api('status'); applyTheme(s.theme); return s; }
const closePanel = () => api('panel/close', {}).catch(() => {});
const go = (path) => { location.href = path; };

function header(title) {
  return h('header', { class: 'bar' }, h('h1', {}, title),
    h('button', { class: 'icon', 'aria-label': 'Close', onclick: closePanel }, '\u2715'));
}
function tile(title, sub, on, onclick) {
  return h('button', { class: 'tile' + (on ? ' on' : ''), onclick }, h('span', { class: 't-title' }, title), h('span', { class: 't-sub' }, sub));
}
function slider(label, value, onchange) {
  const out = h('span', {}, value + '%');
  const input = h('input', { type: 'range', min: 0, max: 100, value, 'aria-label': label });
  const paint = () => { input.style.setProperty('--v', input.value + '%'); out.textContent = input.value + '%'; };
  paint();
  input.addEventListener('input', paint);
  input.addEventListener('change', () => onchange(+input.value));
  return h('label', { class: 'slider' }, h('span', { class: 'lbl' }, label, out), input);
}
function netLabel(n) {
  if (n.wifi) return n.wifi.ssid;
  if (n.ethernet) return 'Ethernet';
  return n.wifi_present ? 'Not connected' : 'No Wi-Fi adapter';
}

// ---------------------------------------------------------------- quick settings
async function quick() {
  const s = await loadStatus();
  const net = s.network;
  const vol = s.volume, br = s.brightness;
  const bt = s.bluetooth;
  root.replaceChildren(
    header('Quick settings'),
    h('div', { class: 'grid' },
      tile('Wi-Fi', netLabel(net), !!(net.wifi || net.ethernet), () => go('/settings')),
      tile('Bluetooth', bt.available ? (bt.on ? 'On' : 'Off') : 'Not available', bt.on, () => safe(async () => { await api('bluetooth', { on: !bt.on }); quick(); })),
      tile('Theme', s.theme === 'dark' ? 'Dark' : 'Light', s.theme === 'dark', () => safe(async () => { await api('theme', { theme: s.theme === 'dark' ? 'light' : 'dark' }); quick(); })),
      tile('Keyboard', 'Show or hide', false, () => safe(async () => { await api('keyboard', {}); closePanel(); }))),
    vol ? slider('Volume', vol.percent, (v) => safe(() => api('volume', { value: v }))) : null,
    br ? slider('Brightness', br.percent, (v) => safe(() => api('brightness', { value: Math.max(5, v) }))) : null,
    h('div', { class: 'grid' },
      tile('Settings', 'Network, sound, display', false, () => go('/settings')),
      tile('Apps', 'Launcher', false, () => go('/launcher'))));
}

// ---------------------------------------------------------------- launcher
const APPS = [
  ['Browser', 'browser', '#2f6fdb', 'B'], ['YouTube', 'youtube', '#d33a3a', 'Y'], ['Downloads', 'downloads', '#1f9d73', 'D'],
  ['History', 'history', '#8a5cd6', 'H'], ['Bookmarks', 'bookmarks', '#c9871b', 'K'], ['Browser settings', 'browser-settings', '#5b6b82', 'S'],
  ['Diagnostics', 'diagnostics', '#2a8c9c', 'T'], ['Settings', null, '#4a5f7e', '\u2699'],
];
async function launcher() {
  await loadStatus();
  root.replaceChildren(header('Apps'), h('div', { class: 'apps' }, APPS.map(([name, id, color, glyph]) =>
    h('button', { class: 'app', onclick: () => safe(async () => { if (!id) return go('/settings'); await api('launch', { app: id }); closePanel(); }) },
      h('span', { class: 'glyph', style: null }, glyph), h('span', { class: 'name' }, name)))));
  root.querySelectorAll('.glyph').forEach((g, i) => g.style.background = APPS[i][2]);
}

// ---------------------------------------------------------------- settings
let wifiOpen = null; // ssid whose row is expanded
async function settings() {
  const s = await loadStatus();
  const wifiBox = h('div', {}, h('div', { class: 'empty' }, s.network.wifi_present ? 'Scanning\u2026' : 'No Wi-Fi adapter found.'));
  const soundBox = h('div', {});
  const bt = s.bluetooth;
  const confirmBtn = (label, action) => {
    const b = h('button', { class: 'btn quiet' }, label);
    b.addEventListener('click', () => {
      if (b.dataset.armed) return safe(() => api('power', { action }));
      b.dataset.armed = '1'; b.textContent = 'Tap again to confirm'; b.classList.add('danger');
      setTimeout(() => { delete b.dataset.armed; b.textContent = label; b.classList.remove('danger'); }, 4000);
    });
    return b;
  };
  root.replaceChildren(
    header('Settings'),
    h('section', { class: 'card' }, h('h2', {}, 'Network'),
      h('div', { class: 'row' }, h('span', { class: 'main' }, 'Status'), h('span', { class: 'side' }, s.network.online ? 'Online' : 'No internet' + (s.network.ip ? ' (' + s.network.ip + ')' : ''))),
      wifiBox),
    h('section', { class: 'card' }, h('h2', {}, 'Sound'),
      s.volume ? slider('Volume', s.volume.percent, (v) => safe(() => api('volume', { value: v }))) : null, soundBox),
    h('section', { class: 'card' }, h('h2', {}, 'Display'),
      s.brightness ? slider('Brightness', s.brightness.percent, (v) => safe(() => api('brightness', { value: Math.max(5, v) }))) : h('div', { class: 'empty' }, 'Brightness is not adjustable on this display.'),
      h('div', { class: 'seg' }, ['dark', 'light'].map((t) =>
        h('button', { class: s.theme === t ? 'on' : '', onclick: () => safe(async () => { const r = await api('theme', { theme: t }); applyTheme(t); if (!r.browser_policy_applied) toast('Theme saved; browser theme needs a restart'); settings(); }) }, t === 'dark' ? 'Dark' : 'Light')))),
    h('section', { class: 'card' }, h('h2', {}, 'Bluetooth'),
      h('button', { class: 'row', onclick: () => safe(async () => { await api('bluetooth', { on: !bt.on }); settings(); }) },
        h('span', { class: 'main' }, bt.available ? 'Bluetooth' : 'No Bluetooth adapter'), h('span', { class: 'side' }, bt.available ? (bt.on ? 'On' : 'Off') : ''))),
    h('section', { class: 'card' }, h('h2', {}, 'About'),
      h('div', { class: 'row' }, h('span', { class: 'main' }, 'BrowseOS'), h('span', { class: 'side' }, 'v' + s.version)),
      h('div', { class: 'row' }, h('span', { class: 'main' }, 'Device name'), h('span', { class: 'side' }, s.hostname)),
      s.battery ? h('div', { class: 'row' }, h('span', { class: 'main' }, 'Battery'), h('span', { class: 'side' }, s.battery.percent + '% (' + s.battery.status + ')')) : null),
    h('section', { class: 'card' }, h('h2', {}, 'Power'),
      h('div', { class: 'sheet' }, confirmBtn('Restart', 'reboot'), confirmBtn('Shut down', 'poweroff'))));

  if (s.network.wifi_present) refreshWifi(wifiBox);
  safe(async () => {
    const { sinks } = await api('audio/sinks');
    soundBox.replaceChildren(...(sinks.length ? sinks.map((k) =>
      h('button', { class: 'row' + (k.default ? ' active' : ''), onclick: () => safe(async () => { await api('audio/default', { name: k.name }); settings(); }) },
        h('span', { class: 'main' }, k.description), h('span', { class: 'side' }, k.default ? 'Output' : ''))) : [h('div', { class: 'empty' }, 'No audio output found.')]));
  });
}

async function refreshWifi(box) {
  try {
    const { networks } = await api('wifi/scan');
    renderWifi(box, networks);
  } catch (e) {
    box.replaceChildren(h('div', { class: 'empty' }, e.message), h('div', { class: 'sheet' }, h('button', { class: 'btn quiet', onclick: () => refreshWifi(box) }, 'Scan again')));
  }
}

function renderWifi(box, networks) {
  const rows = networks.map((n) => {
    const main = h('button', { class: 'row' + (n.active ? ' active' : ''), onclick: () => { wifiOpen = wifiOpen === n.ssid ? null : n.ssid; renderWifi(box, networks); } },
      h('span', { class: 'main' }, n.ssid),
      h('span', { class: 'side' }, [n.active ? 'Connected' : n.known ? 'Saved' : '', n.secure ? 'Secured' : 'Open', n.signal + '%'].filter(Boolean).join(' \u00b7 ')));
    if (wifiOpen !== n.ssid) return main;
    const sheet = h('div', { class: 'sheet' });
    if (n.active) {
      sheet.append(h('button', { class: 'btn quiet', onclick: () => safe(async () => { await api('wifi/disconnect', {}); toast('Disconnected'); refreshWifi(box); }) }, 'Disconnect'),
        h('button', { class: 'btn quiet', onclick: () => safe(async () => { await api('wifi/forget', { ssid: n.ssid }); toast('Network forgotten'); refreshWifi(box); }) }, 'Forget'));
    } else {
      const pw = n.secure && !n.known ? h('input', { type: 'password', placeholder: 'Password', autocomplete: 'off', 'aria-label': 'Wi-Fi password' }) : null;
      const connect = () => safe(async () => {
        toast('Connecting to ' + n.ssid + '\u2026');
        await api('wifi/connect', { ssid: n.ssid, password: pw ? pw.value : '' });
        toast('Connected to ' + n.ssid); wifiOpen = null; refreshWifi(box);
      });
      if (pw) { pw.addEventListener('keydown', (e) => { if (e.key === 'Enter') connect(); }); sheet.append(pw); }
      sheet.append(h('button', { class: 'btn', onclick: connect }, 'Connect'));
      if (n.known) sheet.append(h('button', { class: 'btn quiet', onclick: () => safe(async () => { await api('wifi/forget', { ssid: n.ssid }); toast('Network forgotten'); refreshWifi(box); }) }, 'Forget'));
    }
    return h('div', {}, main, sheet);
  });
  box.replaceChildren(...(rows.length ? rows : [h('div', { class: 'empty' }, 'No networks found.')]),
    h('div', { class: 'sheet' }, h('button', { class: 'btn quiet', onclick: () => refreshWifi(box) }, 'Scan again')));
}

// ---------------------------------------------------------------- home (new tab page)
const SHORTCUTS = [['YouTube', 'https://www.youtube.com', '#d33a3a'], ['Wikipedia', 'https://www.wikipedia.org', '#5b6b82'],
  ['DuckDuckGo', 'https://duckduckgo.com', '#de5833'], ['GitHub', 'https://github.com', '#3d4a5c']];
async function home() {
  try { await loadStatus(); } catch (e) { /* page still works without the daemon */ }
  const clock = h('p', { class: 'clock' }), date = h('p', { class: 'date' });
  const tick = () => {
    const d = new Date();
    clock.textContent = d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    date.textContent = d.toLocaleDateString([], { weekday: 'long', day: 'numeric', month: 'long' });
  };
  tick(); setInterval(tick, 10000);
  const input = h('input', { type: 'text', placeholder: 'Search or type a web address', 'aria-label': 'Search or address', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' });
  const form = h('form', { class: 'search' }, input, h('button', { class: 'btn', type: 'submit' }, 'Go'));
  form.addEventListener('submit', (e) => {
    e.preventDefault();
    const q = input.value.trim();
    if (!q) return;
    if (/^https?:\/\//i.test(q)) location.href = q;
    else if (/^[^\s]+\.[a-z]{2,}(\/\S*)?$/i.test(q)) location.href = 'https://' + q;
    else location.href = 'https://duckduckgo.com/?q=' + encodeURIComponent(q);
  });
  root.replaceChildren(h('main', { class: 'home' }, clock, date, form,
    h('nav', { class: 'shortcuts' }, SHORTCUTS.map(([n, u, c]) => {
      const a = h('a', { href: u }, h('span', { class: 'glyph' }, n[0]), n);
      a.firstChild.style.background = c; return a;
    }), h('a', { href: '#', onclick: (e) => { e.preventDefault(); safe(() => api('panel/open', { view: 'launcher' })); } }, h('span', { class: 'glyph' }, '\u2630'), 'All apps'))));
  $('.shortcuts a:last-child .glyph').style.background = '#4a5f7e';
}

document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && VIEW !== 'home') closePanel(); });
const views = { quick, launcher, settings, home };
document.title = 'BrowseOS \u2013 ' + VIEW;
(views[VIEW] || home)().catch((e) => { root.replaceChildren(h('div', { class: 'empty' }, 'Could not load: ' + e.message)); });
})();
