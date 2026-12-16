// Admin-side data access. Unlike drivers (who hold no table privileges and go
// through SECURITY DEFINER functions), the office signs in with Supabase Auth
// and reads tables directly — RLS does the work via the admins table.
import { SUPABASE_URL, SUPABASE_KEY, PROFILE } from './config.js';

// One sign-in across the Hangr apps on this device (single login step 3): the session
// lives in the shared .hangr.au cookie kept by ops.hangr.au/shared/hangr.js, so signing in
// to Hangr Ops signs you in here too, and signing out here signs out of every Hangr app.
// If that script can't load, the session stays on this site only.
await new Promise(done => {
  const s = document.createElement('script');
  s.src = 'https://ops.hangr.au/shared/hangr.js?v=20261211a';
  s.onload = s.onerror = done; document.head.appendChild(s);
});
const H = window.HangrAuth;
const SESSION_KEY = 'mdc.hangr.admin';   // fallback only; never the old 'mdc.admin' (old project's tokens)
localStorage.removeItem('mdc.admin');

export const auth = {
  get session() {
    if (H) return H.read();
    try { return JSON.parse(localStorage.getItem(SESSION_KEY) || 'null'); }
    catch { return null; }
  },
  get token() { const s = auth.session; return s && s.access_token; },
  save(s) { if (H) H.write(s); else localStorage.setItem(SESSION_KEY, JSON.stringify(s)); },
  clear() { if (H) H.signOut(); localStorage.removeItem(SESSION_KEY); }
};

export async function signIn(email, password) {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: { apikey: SUPABASE_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password })
  });
  const body = await res.json();
  if (!res.ok) throw new Error(body.error_description || body.msg || 'Sign in failed');
  auth.save(body);
  return body;
}

async function refresh() {
  const s = auth.session;
  if (!s || !s.refresh_token) return false;
  const res = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=refresh_token`, {
    method: 'POST',
    headers: { apikey: SUPABASE_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ refresh_token: s.refresh_token })
  });
  if (!res.ok) { auth.clear(); return false; }
  auth.save(await res.json());
  return true;
}

// PostgREST call with the admin's JWT. Retries once through a token refresh so
// a stale hour-old tab doesn't dump the user back at the login screen.
export async function db(path, opts = {}, retried = false) {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...opts,
    headers: {
      apikey: SUPABASE_KEY,
      Authorization: `Bearer ${auth.token}`,
      'Content-Type': 'application/json',
      ...PROFILE,
      ...(opts.headers || {})
    }
  });
  if (res.status === 401 && !retried) {
    if (await refresh()) return db(path, opts, true);
    auth.clear();
    throw new Error('Signed out. Sign in again.');
  }
  const text = await res.text();
  let body = null;
  try { body = text ? JSON.parse(text) : null; } catch { body = text; }
  if (!res.ok) throw new Error((body && body.message) || `Request failed (${res.status})`);
  return body;
}

export async function rpcAdmin(fn, args = {}) {
  return db(`rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) });
}

/* ── who am I ────────────────────────────────────────────────────────────── */
// Staff run the day to day. Owner/admin also get drivers, vans, the bulk
// import and reports. The database enforces the real boundary — this only
// decides what to show, so nothing here is a security control on its own.

let _access = null;

export async function access(force = false) {
  if (_access && !force) return _access;
  _access = await rpcAdmin('my_access');
  // Hangr logins need the authenticator code (every 7 days per device, same as
  // Hangr Ops). Until it is in, the database gives this login nothing, so ask
  // for it here and reload once it is accepted. The page waits meanwhile.
  if (_access && _access.mfa_needed) {
    if (!_access.has_access) return _access;          // no SameDay access at all
    await mfaGate();
    return new Promise(() => {});
  }
  // The shared factory login only ever sees the Counts screen. The database
  // shuts it out of everything else anyway; this just stops it landing on an
  // empty page.
  if (_access && _access.role === 'factory' && !/\/counts\.html$/.test(location.pathname)) {
    location.replace('counts.html');
  }
  return _access;
}

export function isAdmin() { return !!(_access && _access.is_admin); }
export function isFactory() { return !!(_access && _access.role === 'factory'); }

// Pages only owner/admin should open. Staff are sent back to Today rather
// than shown a broken screen.
export async function requireAdmin(root) {
  const a = await access();
  if (a.is_admin) return true;
  root.innerHTML = `${nav('')}<div class="wrap"><div class="panel"><div class="empty">
    <strong style="display:block;font-family:Archivo,sans-serif;font-size:17px;color:var(--ink)">
      That page is for owners and admins</strong>
    You can work on runs, customers and the calendar.
    <br><br><a class="btn" href="index.html" style="text-decoration:none">Back to Today</a>
  </div></div></div>`;
  wireNav();
  return false;
}

/* ── shared chrome ───────────────────────────────────────────────────────── */

export const esc = s => String(s ?? '')
  .replace(/[<>&"]/g, c => ({ '<':'&lt;', '>':'&gt;', '&':'&amp;', '"':'&quot;' }[c]));

export const hhmm = t => t ? String(t).slice(0, 5) : '';

export const clock = iso => iso
  ? new Date(iso).toLocaleTimeString('en-AU', { hour:'numeric', minute:'2-digit' })
      .toLowerCase().replace(' ', '')
  : '';

export const longDate = d =>
  new Date(d + 'T00:00:00').toLocaleDateString('en-AU',
    { weekday:'long', day:'numeric', month:'long' });

export function todayISO() {
  // Melbourne, always — never the browser's UTC date
  const f = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Australia/Melbourne', year:'numeric', month:'2-digit', day:'2-digit'
  });
  return f.format(new Date());
}

/* ── sidebar ─────────────────────────────────────────────────────────────── */
// One menu for every office page. Grouped by what the office is doing, admin-only
// pages hidden from staff (the database still enforces the real boundary).
const ICON = {
  today:   '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z"/>',
  runs:    '<circle cx="6" cy="18" r="2.2"/><circle cx="18" cy="6" r="2.2"/><path d="M8.2 18H15a3 3 0 0 0 0-6H9a3 3 0 0 1 0-6h6.8"/>',
  cal:     '<rect x="3.5" y="5" width="17" height="15.5" rx="2"/><path d="M3.5 10h17M8 3v4M16 3v4"/>',
  daily:   '<rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 4V3h6v1M8.5 10h7M8.5 14h7M8.5 18h4"/>',
  cust:    '<circle cx="9" cy="8.5" r="3.5"/><path d="M2.5 20c.6-3.6 3.2-5.5 6.5-5.5s5.9 1.9 6.5 5.5M16 5.2a3.4 3.4 0 0 1 0 6.6M18 14.8c1.9.6 3.1 2.3 3.5 5.2"/>',
  counts:  '<path d="M9 6h11M9 12h11M9 18h11"/><path d="M4 6h.01M4 12h.01M4 18h.01" stroke-width="2.6"/>',
  clean:   '<path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M5.6 18.4l2.1-2.1M16.3 7.7l2.1-2.1"/><circle cx="12" cy="12" r="2.6"/>',
  chem:    '<path d="M9 3h6M10 3v5.5L4.6 18.2A1.9 1.9 0 0 0 6.3 21h11.4a1.9 1.9 0 0 0 1.7-2.8L14 8.5V3"/><path d="M7.2 14h9.6"/>',
  stock:   '<path d="M3.5 8 12 3.5 20.5 8v8L12 20.5 3.5 16z"/><path d="M3.5 8 12 12.5 20.5 8M12 12.5v8"/>',
  reports: '<path d="M4 20V10M10 20V4M16 20v-7M21 20H3"/>',
  drivers: '<rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="9" cy="11" r="2.3"/><path d="M5.5 16.5c.7-1.6 2-2.4 3.5-2.4s2.8.8 3.5 2.4M15 10h3M15 13.5h3"/>',
  vans:    '<path d="M2.5 16.5V7a1 1 0 0 1 1-1h10v10.5M13.5 9.5h4l3 3.5v3.5h-2"/><circle cx="7" cy="17" r="1.9"/><circle cx="17" cy="17" r="1.9"/><path d="M9 17h6"/>',
  import:  '<path d="M12 15V3M7.5 7.5 12 3l4.5 4.5M4 14v5a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-5"/>',
  phone:   '<rect x="6.5" y="2.5" width="11" height="19" rx="2.2"/><path d="M11 18.5h2"/>',
  check:   '<rect x="4" y="3.5" width="16" height="17" rx="2"/><path d="m8 12 2.6 2.6L16 9.2"/>',
  out:     '<path d="M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3M10 16l-4-4 4-4M6 12h10"/>',
  menu:    '<path d="M4 7h16M4 12h16M4 17h16"/>',
  close:   '<path d="M6 6l12 12M18 6 6 18"/>'
};
const ic = k => `<svg class="ic" viewBox="0 0 24 24" aria-hidden="true">${ICON[k]}</svg>`;

const MENU = [
  ['Day to day', [
    ['index.html', 'Today', 'today'],
    ['runs.html', 'Runs', 'runs'],
    ['calendar.html', 'Calendar', 'cal'],
    ['daily.html', 'Daily report', 'daily', true]]],
  ['Customers', [
    ['customers.html', 'Customers', 'cust'],
    ['counts.html', 'Linen counts', 'counts']]],
  ['Plant', [
    ['cleaning.html', 'Cleaning & maintenance', 'clean'],
    ['chemicals.html', 'Chemical register', 'chem'],
    ['stock.html', 'Stock and orders', 'stock']]],
  ['Business', [
    ['reports.html', 'Reports', 'reports', true]]],
  ['Setup', [
    ['drivers.html', 'Drivers', 'drivers', true],
    ['vans.html', 'Vans', 'vans', true],
    ['import.html', 'Import', 'import', true]]]
];
const BUSINESS = 'Master Dry Cleaners';
const MARK = '<svg class="hmark" viewBox="30 30 420 420" aria-hidden="true"><rect x="30" y="30" width="420" height="420" rx="56" fill="#0F1722"/><g fill="none" stroke="#B0894F" stroke-width="36"><path d="M82 322V267a35 35 0 0 1 70 0V400"/><path d="M202 262V197a35 35 0 0 1 70 0V400"/><path d="M323 192V133a37 37 0 0 1 74 0V400"/></g></svg>';
const WORD = '<b class="hword">Hangr<i>.</i><span>SameDay</span></b>';
const ROLE = { owner: 'Owner', admin: 'Admin', staff: 'Office staff', factory: 'Plant login' };

export function nav(current) {
  const admin = isAdmin();
  const groups = isFactory()
    ? [['Plant', [['counts.html', 'Linen counts', 'counts']]]]
    : MENU.map(([g, items]) => [g, items.filter(i => admin || !i[3])]).filter(([, items]) => items.length);
  const hereGroup = groups.find(([, i]) => i.some(x => x[0] === current));
  const here = hereGroup && hereGroup[1].find(x => x[0] === current);
  const today = new Date().toLocaleDateString('en-AU', { timeZone: 'Australia/Melbourne', weekday: 'long', day: 'numeric', month: 'long' });
  const email = (auth.session && auth.session.user && auth.session.user.email) || '';
  const local = email.split('@')[0].split(/[._-]+/).filter(Boolean);
  const who = local.length ? local.map(w => w[0].toUpperCase() + w.slice(1).replace(/\d+$/, '')).join(' ') : 'Signed in';
  const initials = (local.length > 1 ? local[0][0] + local[1][0] : (local[0] || '?')[0]).toUpperCase();
  const role = ROLE[_access && _access.role] || '';
  return `<header class="atop">
    <button class="atop-btn" id="amenu" aria-label="Open menu" aria-controls="aside" aria-expanded="false">${ic('menu')}</button>
    <a class="atop-brand" href="index.html" aria-label="Hangr SameDay">${MARK}${WORD}</a>
    <span class="atop-title">${hereGroup ? `<span class="atop-crumb">${hereGroup[0]}<i>›</i></span>` : ''}${here ? here[1] : ''}</span>
    <span class="atop-date">${today}</span>
  </header>
  <div class="ascrim" id="ascrim"></div>
  <aside class="aside" id="aside" aria-label="Main menu">
    <div class="aside-head">
      <a class="aside-brand" href="index.html" aria-label="Hangr SameDay, ${BUSINESS}">
        ${MARK}${WORD}<span class="aside-biz">${BUSINESS}</span></a>
      <button class="atop-btn aside-close" id="aclose" aria-label="Close menu">${ic('close')}</button>
    </div>
    <nav class="aside-nav">
      ${groups.map(([g, items]) => `<div class="agroup">
        <div class="agroup-h">${g}</div>
        ${items.map(([href, label, icon]) =>
          `<a href="${href}" ${href === current ? 'aria-current="page"' : ''}>${ic(icon)}<span>${label}</span></a>`).join('')}
      </div>`).join('')}
      ${isFactory() ? '' : `<div class="agroup">
        <div class="agroup-h">Staff apps</div>
        <a href="../index.html" target="_blank" rel="noopener">${ic('phone')}<span>Driver app</span></a>
        <a href="../clean.html" target="_blank" rel="noopener">${ic('check')}<span>Plant checklist</span></a>
      </div>`}
      <div class="agroup" id="hangrApps"></div>
    </nav>
    <div class="aside-foot">
      <span class="aside-av">${esc(initials)}</span>
      <span class="aside-who"><b title="${esc(email)}">${esc(who)}</b>${role ? `<small>${role}</small>` : ''}</span>
      <button class="aside-out" id="asignout" title="Sign out of all Hangr apps" aria-label="Sign out">${ic('out')}</button>
    </div>
  </aside>`;
}

export function wireNav() {
  const sw = document.getElementById('hangrApps');
  if (sw && H && !sw.dataset.done) { sw.dataset.done = '1'; H.switcher(sw, 'sameday', auth.token); }
  const b = document.getElementById('asignout');
  if (b) b.addEventListener('click', () => { auth.clear(); location.replace('index.html'); });
  const aside = document.getElementById('aside'), btn = document.getElementById('amenu');
  if (!aside || !btn) return;
  const set = open => {
    document.body.classList.toggle('menu-open', open);
    btn.setAttribute('aria-expanded', String(open));
    if (open) aside.querySelector('a[aria-current], a')?.focus();
  };
  btn.addEventListener('click', () => set(true));
  document.getElementById('aclose')?.addEventListener('click', () => set(false));
  document.getElementById('ascrim')?.addEventListener('click', () => set(false));
  if (!window.__mdcEsc) {
    window.__mdcEsc = true;
    document.addEventListener('keydown', e => { if (e.key === 'Escape') document.body.classList.remove('menu-open'); });
  }
}

/* ── authenticator code (two-factor) ─────────────────────────────────────── */

async function authCall(path, method = 'GET', body) {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/${path}`, {
    method,
    headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${auth.token}`, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined
  });
  const text = await res.text();
  let out = null; try { out = text ? JSON.parse(text) : null; } catch { out = text; }
  if (!res.ok) throw new Error((out && (out.msg || out.message || out.error_description)) || `Request failed (${res.status})`);
  return out;
}

// Full-screen card: the code from the person's authenticator app, or first-time
// set-up with a QR code. On success the session is upgraded and the page reloads.
async function mfaGate() {
  const box = document.createElement('div');
  box.style.cssText = 'position:fixed;inset:0;z-index:9999;background:var(--paper,#f4f0e7);display:flex;align-items:center;justify-content:center;padding:20px;overflow:auto';
  document.body.appendChild(box);
  let factor = null, enrol = null, error = '';
  try {
    const user = await authCall('user');
    factor = (user.factors || []).find(f => f.factor_type === 'totp' && f.status === 'verified') || null;
    if (!factor) {
      for (const f of (user.factors || []).filter(f => f.status !== 'verified'))
        await authCall(`factors/${f.id}`, 'DELETE').catch(() => {});
      enrol = await authCall('factors', 'POST', { factor_type: 'totp', friendly_name: 'Hangr' });
      factor = { id: enrol.id };
    }
  } catch (e) { error = e.message; }
  const draw = () => {
    box.innerHTML = `<div class="login-card">
      <span class="mark">Hangr</span>
      <h1>${enrol ? 'Set up your authenticator' : 'Enter your code'}</h1>
      <p class="sub">${enrol
        ? 'Open Google or Microsoft Authenticator on your phone, add an account and scan this code. It is the same Hangr login you use for Hangr Ops.'
        : 'Type the 6-digit code from the Hangr entry in your authenticator app. You will be asked again every 7 days on this device.'}</p>
      ${enrol ? `<div style="text-align:center;margin:10px 0"><img alt="QR code" src="${esc(enrol.totp.qr_code)}" style="width:190px;height:190px;background:#fff;padding:8px;border-radius:8px"></div>
        <p class="sub" style="font-size:12px;word-break:break-all">Can't scan? Type this key instead: <b>${esc(enrol.totp.secret)}</b></p>` : ''}
      ${error ? `<p class="err">${esc(error)}</p>` : ''}
      <label for="mfacode">Code</label>
      <input id="mfacode" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="123456">
      <button class="primary" id="mfago">Continue</button>
      <button class="linkish" id="mfaout" style="margin-top:14px">Sign out</button>
    </div>`;
    const go = async () => {
      const code = box.querySelector('#mfacode').value.replace(/\D/g, '');
      if (code.length !== 6) { error = 'Enter the 6 digits.'; return draw(); }
      try {
        const ch = await authCall(`factors/${factor.id}/challenge`, 'POST', {});
        const sess = await authCall(`factors/${factor.id}/verify`, 'POST', { challenge_id: ch.id, code });
        auth.save(sess);
        location.reload();
      } catch (e) { error = /invalid|expired/i.test(e.message) ? 'That code did not work. Wait for the next one and try again.' : e.message; draw(); }
    };
    box.querySelector('#mfago').addEventListener('click', go);
    box.querySelector('#mfacode').addEventListener('keydown', e => { if (e.key === 'Enter') go(); });
    box.querySelector('#mfaout').addEventListener('click', () => { auth.clear(); location.replace('index.html'); });
    box.querySelector('#mfacode').focus();
  };
  draw();
}

export async function signUp(email, password) {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/signup`, {
    method: 'POST',
    headers: { apikey: SUPABASE_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password })
  });
  const body = await res.json();
  if (!res.ok) throw new Error(body.error_description || body.msg || 'Could not create that login');
  return body;
}

// One login card shared by every admin page. Handles sign-in and first-time
// sign-up, and calls back when there's a live session.
export function mountLogin(root, onSuccess, opts = {}) {
  let mode = 'in', error = '', note = '';

  // The password can be right and the account still have no access: signing up
  // creates an auth user, but only an invite creates the admins row that every
  // RLS policy reads. Say so plainly rather than showing an empty office.
  async function admitted() {
    const a = await access(true);
    if (a && a.role) return true;
    auth.clear();
    error = 'That email and password are right, but this address has not been ' +
            'given access yet. Ask David to add you, then sign in again.';
    note = ''; draw();
    return false;
  }

  function draw() {
    root.innerHTML = `<div class="login-card">
      <span class="mark">Master Dry Cleaners</span>
      <h1>SameDay &mdash; office</h1>
      ${opts.plant ? `<a class="btn primary" href="../clean.html?next=counts" style="display:block;text-align:center;text-decoration:none;font-size:1.1rem;padding:14px;margin:12px 0 4px">Plant staff: count with your PIN</a>
      <p class="sub" style="text-align:center;margin-bottom:14px">Office staff sign in below.</p>` : ''}
      <p class="sub">Sign in with your Hangr login &mdash; the same email and password as Hangr Ops. New here? Ask David to send you an invite.</p>
      ${error ? `<p class="err">${esc(error)}</p>` : ''}
      ${note ? `<p class="err" style="background:var(--accent-soft);border-color:var(--accent-line);color:var(--accent)">${esc(note)}</p>` : ''}
      <label for="email">Email</label>
      <input id="email" type="email" autocomplete="username" placeholder="you@example.com">
      <label for="pw">Password</label>
      <input id="pw" type="password" autocomplete="${mode === 'in' ? 'current-password' : 'new-password'}">
      <button class="primary" id="go">${mode === 'in' ? 'Sign in' : 'Create login'}</button>
      <a class="linkish" href="https://ops.hangr.au/" style="display:block;margin-top:14px;text-align:center">Forgot your password? Reset it on Hangr Ops</a>
    </div>`;

    const go = async () => {
      const email = root.querySelector('#email').value.trim();
      const pw = root.querySelector('#pw').value;
      if (!email || !pw) { error = 'Enter your email and password.'; note = ''; return draw(); }
      try {
        if (mode === 'in') {
          await signIn(email, pw);
          if (await admitted()) onSuccess();
          return;
        }
        const r = await signUp(email, pw);
        if (r.access_token) {
          auth.save(r);
          if (await admitted()) onSuccess();
          return;
        }
        mode = 'in'; error = '';
        note = 'Check your email and click the confirmation link, then sign in. ' +
               'If it does not arrive, ask David to confirm you by hand.';
        draw();
      } catch (err) { error = err.message; note = ''; draw(); }
    };

    root.querySelector('#go').addEventListener('click', go);
    root.querySelector('#pw').addEventListener('keydown', e => { if (e.key === 'Enter') go(); });

  }

  draw();
}
