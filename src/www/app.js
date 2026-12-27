'use strict';

const API = '/cgi-bin/norypt.cgi';
const ERRORS = {
  wrong_password: 'Wrong password.',
  too_many_attempts: 'Too many wrong passwords. Wait a minute and try again.',
  busy: 'Another change is still running. Try again in a moment.',
  switched_off: 'NORYPT is switched off (enabled = 0).',
  identity_failed: 'The new identity could not be created. Nothing was restarted.',
  invalid_setting: 'The router rejected that setting.',
};

let token = '';
let polling = false;

const $ = id => document.getElementById(id);
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

function parseKV(text) {
  const out = {};
  for (const line of text.split('\n')) {
    const eq = line.indexOf('=');
    if (eq > 0) out[line.slice(0, eq)] = line.slice(eq + 1);
  }
  return out;
}

function showMessage(text, info = false) {
  const el = $('message');
  el.textContent = text;
  el.classList.toggle('info', info);
  el.hidden = !text;
}

function showLogin() {
  token = '';
  $('panel').hidden = true;
  $('login').hidden = false;
  $('logout').hidden = true;
  $('cellular-status').textContent = '';
  $('password').focus();
}

async function api(action, body = '') {
  const res = await fetch(`${API}?action=${encodeURIComponent(action)}`, {
    method: 'POST',
    // Before login there is no token yet, but the header must be present
    headers: { Authorization: `Norypt ${token || 'none'}`, 'Content-Type': 'text/plain' },
    credentials: 'same-origin',
    cache: 'no-store',
    body,
  });
  const text = await res.text();
  if (res.ok) return text;
  const code = parseKV(text).error || `http_${res.status}`;
  const err = new Error(ERRORS[code] || `Request failed (${code}).`);
  err.code = code;
  if (code === 'login_required' || code === 'bad_token') showLogin();
  throw err;
}

function renderStatus(d) {
  $('val-imei').textContent = d.busy === '1' ? 'Change in progress…' : d.imei || '—';
  $('val-bssid-2g').textContent = d.bssid_2g || '—';
  $('val-bssid-5g').textContent = d.bssid_5g || '—';
  $('val-wan-mac').textContent = d.wan_mac || '—';

  const up = d.cellular === 'connected';
  const dot = document.createElement('span');
  dot.className = up ? 'dot dot-g' : 'dot dot-r';
  $('cellular-status').replaceChildren(
    dot, up ? 'Cellular connected' : 'Cellular off');
}

async function loadStatus() {
  const d = parseKV(await api('status'));
  renderStatus(d);
  return d;
}

async function loadConfig() {
  const cfg = parseKV(await api('get_config'));
  document.querySelectorAll('[data-cfg]').forEach(el => {
    el.checked = cfg[el.dataset.cfg] === '1';
  });
  document.querySelectorAll('[data-cfg-select]').forEach(el => {
    el.value = cfg[el.dataset.cfgSelect];
  });
}

async function loadChecks() {
  const items = (await api('check')).split('\n').filter(Boolean).map(line => {
    const cut = line.indexOf(' ');
    return { state: line.slice(0, cut), text: line.slice(cut + 1) };
  });
  const words = { PASS: 'OK', FAIL: 'Not working', WARN: 'Attention', OFF: 'Switched off' };
  $('checks').replaceChildren(...items.map(({ state, text }) => {
    const li = document.createElement('li');
    li.className = state;
    li.textContent = state === 'WARN' ? text.split(': run')[0] : text;
    li.title = words[state] || state;
    return li;
  }));
  const count = state => items.filter(i => i.state === state).length;
  const [bad, off, warn] = [count('FAIL'), count('OFF'), count('WARN')];
  $('purge-row').hidden = !warn;
  $('hero').className = `card hero ${bad ? 'bad' : off || warn ? 'warn' : 'ok'}`;
  $('hero-title').textContent = bad ? `${bad} protection${bad > 1 ? 's' : ''} not working`
    : off || warn ? 'Protected, with gaps' : 'Fully protected';
  $('hero-text').textContent = [
    `${count('PASS')} of ${items.length} checks passed`,
    off && `${off} switched off`,
    warn && 'old history found on flash',
  ].filter(Boolean).join(', ') + '.';
}

function confirmAction(title, text, yes) {
  const dialog = $('confirm');
  $('confirm-title').textContent = title;
  $('confirm-text').textContent = text;
  $('confirm-yes').textContent = yes;
  dialog.returnValue = '';
  dialog.showModal();
  return new Promise(resolve => {
    dialog.addEventListener('close', () => resolve(dialog.returnValue === 'yes'), { once: true });
  });
}

async function newIdentity() {
  if (!await confirmAction('Create a new identity?',
    'The Wi-Fi name, security keys and all addresses are replaced, and the router restarts. '
    + 'You will need to join the new Wi-Fi name. The password stays the same.',
    'Replace and restart')) return;
  try {
    const { ssid } = parseKV(await api('new_identity'));
    polling = true;
    $('panel').hidden = true;
    showMessage(`Restarting. In about two minutes, join the Wi-Fi network “${ssid}” with your current password.`, true);
  } catch (e) {
    showMessage(e.message);
  }
}

async function purge() {
  const sms = $('purge-sms').checked;
  if (!await confirmAction(sms ? 'Delete old history and SMS?' : 'Delete old history?',
    'Files that were stored on the router before protection was switched on are deleted. This cannot be undone.',
    'Delete')) return;
  try {
    showMessage(`Done: ${parseKV(await api('purge', sms ? 'sms' : '')).ok}`, true);
    await loadChecks();
  } catch (e) {
    showMessage(e.message);
  }
}

async function loadHistory() {
  const lines = (await api('get_history')).split('\n').filter(l => l.trim()).reverse();
  if (!lines.length) {
    const p = document.createElement('p');
    p.className = 'muted';
    p.textContent = 'Nothing has run yet.';
    $('history-list').replaceChildren(p);
    return lines;
  }
  $('history-list').replaceChildren(...lines.map(line => {
    const parts = line.split(' ');
    const row = document.createElement('div');
    row.className = 'h-row';
    const time = document.createElement('span');
    time.className = 'h-time';
    time.textContent = parts.slice(0, 2).join(' ');
    row.append(time, parts.slice(2).join(' '));
    return row;
  }));
  return lines;
}

// The router works in the background, and Wi-Fi may drop while it does
async function waitUntilDone() {
  const deadline = Date.now() + 180000;
  while (Date.now() < deadline) {
    await sleep(2000);
    try {
      if ((await loadStatus()).busy !== '1') return true;
    } catch (e) {
      if (e.code === 'login_required') throw e;
      // Otherwise the connection is probably restarting: keep trying
    }
  }
  return false;
}

async function triggerAction(action) {
  const buttons = document.querySelectorAll('[data-action]');
  buttons.forEach(b => { b.disabled = true; });
  polling = true;
  try {
    await api(action);
    showMessage('Working… Wi-Fi may disconnect for a moment.', true);
    if (!await waitUntilDone()) throw new Error('No answer from the router. Reconnect and reload the page.');
    const [latest = ''] = await loadHistory();
    const failed = latest.split('FAILED:')[1];
    showMessage(failed ? `Did not work: ${failed.trim()}.` : '');
  } catch (e) {
    showMessage(e.message);
  } finally {
    polling = false;
    buttons.forEach(b => { b.disabled = false; });
  }
}

async function saveSetting(key, value) {
  try {
    await api('set_config', `${key}=${value}`);
    showMessage('');
    // Give the router a moment to put it into effect
    await sleep(2500);
    await loadChecks();
  } catch (e) {
    showMessage(e.message);
    // Show what the router really has, not what was clicked
    if (token) loadConfig().catch(() => {});
  }
}

async function openPanel() {
  $('login').hidden = true;
  try {
    await loadConfig();
    $('panel').hidden = false;
    $('logout').hidden = false;
    await Promise.all([loadStatus(), loadHistory(), loadChecks()]);
  } catch (e) {
    showMessage(e.message);
  }
}

async function login(event) {
  event.preventDefault();
  const button = event.target.querySelector('button');
  button.disabled = true;
  try {
    token = parseKV(await api('login', $('password').value)).token;
    $('password').value = '';
    showMessage('');
    await openPanel();
  } catch (e) {
    showMessage(e.message);
  } finally {
    button.disabled = false;
  }
}

async function init() {
  $('login-form').addEventListener('submit', login);
  $('logout').addEventListener('click', async () => {
    try { await api('logout'); } catch (e) { /* the session was already gone */ }
    showLogin();
  });
  $('confirm-no').addEventListener('click', () => $('confirm').close());
  $('confirm-yes').addEventListener('click', () => $('confirm').close('yes'));
  $('new-identity').addEventListener('click', newIdentity);
  $('purge').addEventListener('click', purge);
  $('recheck').addEventListener('click', () => loadChecks().catch(e => showMessage(e.message)));
  document.querySelectorAll('[data-action]').forEach(b =>
    b.addEventListener('click', () => triggerAction(b.dataset.action)));
  document.querySelectorAll('[data-cfg]').forEach(el =>
    el.addEventListener('change', () => saveSetting(el.dataset.cfg, el.checked ? '1' : '0')));
  document.querySelectorAll('[data-cfg-select]').forEach(el =>
    el.addEventListener('change', () => saveSetting(el.dataset.cfgSelect, el.value)));

  setInterval(() => {
    if (token && !polling && !document.hidden) loadStatus().catch(() => {});
  }, 30000);

  try {
    token = parseKV(await api('token')).token;
  } catch (e) {
    showLogin();
    if (e.code !== 'login_required') showMessage(e.message);
    return;
  }
  await openPanel();
}

document.addEventListener('DOMContentLoaded', init);
