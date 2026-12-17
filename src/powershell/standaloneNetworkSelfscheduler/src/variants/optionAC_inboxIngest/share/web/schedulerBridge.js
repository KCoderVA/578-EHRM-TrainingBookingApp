/*
   Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)

   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
   You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
   "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

   schedulerBridge.js  (v0.3.0, identical in every variant)
   Connects the generated Schedule Explorer page (index.html, unchanged except for one <script> tag) to this user's
   local watcher. Loaded BEFORE the page script so it can keep the one-time token the page removes from the URL.
   When the page is opened any other way (GitHub Pages, a file), there is no token and the bridge does nothing.

   What it changes, only when the watcher answers:
     - Session cards and details show live seats and the user's own Confirmed / Waitlisted status.
     - My Class List checkout submits to the watcher instead of opening the Power App.
     - "My Active Classes" opens a My Registrations list with Cancel buttons.
     - Heartbeats keep the watcher alive; closing the page lets it exit.
*/
(function () {
  'use strict';
  const TOKEN_KEY = 'ehrmScheduler.t';
  let token = null;
  try {
    const q = new URLSearchParams(location.search).get('t');
    if (q) sessionStorage.setItem(TOKEN_KEY, q);
    token = q || sessionStorage.getItem(TOKEN_KEY);
  } catch (e) { token = null; }
  if (!token || !/^[0-9a-f]{32}$/.test(token)) return;

  const live = { ok: false, seats: new Map(), mine: [], user: null, settings: {}, variant: '', asOf: null, busy: false };
  const SK = s => s.d + ' ' + s.st + ' | ' + s.loc + ' | ' + s.sc;          // must match scripts/data/New-ScheduleFromPage.ps1
  const unitOf = s => SK(s.first || s);

  async function api(path, body) {
    const opt = { method: body ? 'POST' : 'GET', headers: { 'X-Scheduler-Token': token }, cache: 'no-store' };
    if (body) { opt.headers['Content-Type'] = 'application/json'; opt.body = JSON.stringify(body); }
    const r = await fetch(path, opt);
    let data = null;
    try { data = await r.json(); } catch (e) { data = null; }
    return { status: r.status, data };
  }
  const h = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const myFor = s => live.mine.find(m => m.unitKey === unitOf(s));
  const seatFor = s => live.seats.get(unitOf(s)) || live.seats.get(SK(s));

  async function loadSessions() {
    const r = await api('/api/sessions');
    if (r.status !== 200 || !r.data || !Array.isArray(r.data.sessions)) return false;
    live.seats.clear();
    r.data.sessions.forEach(x => { live.seats.set(x.sessionKey, x); });
    live.asOf = r.data.generatedUtc ? new Date(r.data.generatedUtc) : new Date();
    // Teams links added on the share (schedule overrides) reach the page without rebuilding it.
    if (typeof S !== 'undefined') S.forEach(s => { const x = live.seats.get(SK(s)); if (x && x.teamsLink) s.tl = x.teamsLink; });
    return true;
  }
  async function loadContext() {
    const r = await api('/api/context');
    if (r.status !== 200 || !r.data) return false;
    live.user = r.data.user || {};
    live.mine = Array.isArray(r.data.registrations) ? r.data.registrations : [];
    live.settings = r.data.settings || {};
    live.variant = r.data.variant || '';
    return true;
  }
  async function reloadLive() {
    const [a, b] = await Promise.all([loadSessions(), loadContext()]);
    live.ok = a && b;
    if (live.ok) livePage();
    renderStrip();
    if (typeof refresh === 'function') refresh();
  }

  /* ---------- small UI pieces ---------- */
  function addStyles() {
    const css = '.pill-seats{background:#e7f1ff;color:#0b4a8b}.pill-full{background:#fde8e8;color:#8a1c1c}'
      + '.pill-mine{background:#e6f4ea;color:#1e6b34;font-weight:700}.pill-wait{background:#fff4e0;color:#7a4b00;font-weight:700}'
      + '#ehrmStrip{font-size:.85rem;padding:6px 12px;background:#f2f5f9;border-bottom:1px solid #d9e0e8;display:flex;gap:12px;flex-wrap:wrap;align-items:center}'
      + 'body.dark #ehrmStrip{background:#1c2430;border-color:#2c3644}#ehrmStrip .warn{color:#8a1c1c;font-weight:700}'
      + '.ehrm-id{display:grid;gap:6px;margin-top:12px}.ehrm-id input{padding:6px 8px;font:inherit;width:100%;max-width:360px}'
      + '.ehrm-res li{margin:6px 0}.ehrm-res .ok{color:#1e6b34;font-weight:700}.ehrm-res .wait{color:#7a4b00;font-weight:700}.ehrm-res .bad{color:#8a1c1c;font-weight:700}'
      + '.ehrm-mine{list-style:none;padding:0;margin:0}.ehrm-mine li{display:flex;justify-content:space-between;gap:12px;align-items:center;padding:8px 0;border-bottom:1px solid #e3e7ee}';
    const st = document.createElement('style'); st.textContent = css; document.head.appendChild(st);
  }
  function makeDialog(id, title) {
    const d = document.createElement('dialog');
    d.id = id; d.setAttribute('aria-labelledby', id + 'Title');
    d.innerHTML = '<div class="dlg"><div class="dlg-head"><div><h2 id="' + id + 'Title">' + h(title) + '</h2><p id="' + id + 'Sub"></p></div>'
      + '<button type="button" class="x" data-close aria-label="Close">&times;</button></div>'
      + '<div class="dlg-body" id="' + id + 'Body"></div><div class="dlg-foot" id="' + id + 'Foot"></div></div>';
    document.body.appendChild(d);
    d.addEventListener('click', e => { if (e.target === d) d.close(); });
    d.addEventListener('close', () => { if (typeof dlgStack !== 'undefined') { const i = dlgStack.indexOf(d); if (i >= 0) dlgStack.splice(i, 1); } });
    return d;
  }
  function open(d) { if (typeof showDlg === 'function') showDlg(d); else d.showModal(); }
  function renderStrip() {
    let el = document.getElementById('ehrmStrip');
    if (!el) {
      el = document.createElement('div'); el.id = 'ehrmStrip';
      const bar = document.getElementById('appbar'); bar.appendChild(el);
    }
    if (!live.ok) { el.innerHTML = '<span class="warn">Live seat information is unavailable right now. Close this page and open the scheduler again.</span>'; return; }
    const u = live.user || {};
    const who = u.displayName || u.userName || '';
    el.innerHTML = '<span>Live seats as of <strong>' + h(live.asOf ? live.asOf.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '') + '</strong></span>'
      + (who ? '<span>Signed in as <strong>' + h(who) + '</strong>' + (u.email ? ' (' + h(u.email) + ')' : '') + '</span>' : '')
      + '<span>' + live.mine.length + ' active registration' + (live.mine.length === 1 ? '' : 's') + '</span>';
    if (typeof setAppbarHeight === 'function') setAppbarHeight();
  }
  function seatPill(s) {
    const m = myFor(s);
    if (m) return m.status === 'Confirmed' ? '<span class="pill pill-mine">&#10003; You are registered</span>'
      : '<span class="pill pill-wait">Waitlisted #' + h(m.position) + '</span>';
    const x = seatFor(s);
    if (!x) return '';
    if (x.status === 'Closed') return '<span class="pill pill-full">Closed</span>';
    if (x.seatsAvailable <= 0) return '<span class="pill pill-full">Full &middot; waitlist' + (x.seatsWaitlisted ? ' (' + x.seatsWaitlisted + ')' : '') + '</span>';
    return '<span class="pill pill-seats">' + x.seatsAvailable + ' of ' + (x.seatsMax - (x.seatsHeld || 0)) + ' seats open</span>';
  }

  /* ---------- page hooks (the page's functions are globals, so they can be wrapped) ---------- */
  function installHooks() {
    const baseCard = window.card;
    window.card = function (s, withDate) {
      const html = baseCard(s, withDate);
      if (!live.ok) return html;
      const pill = seatPill(s);
      if (!pill) return html;
      return html.indexOf('<span class="sess-tags">') >= 0
        ? html.replace('<span class="sess-tags">', '<span class="sess-tags">' + pill)
        : html.replace(/<\/button>$/, '<span class="sess-tags">' + pill + '</span></button>');
    };

    const baseDetail = window.renderDetail;
    window.renderDetail = function (s) {
      baseDetail(s);
      if (!s || !live.ok) return;
      const f = s.first, x = seatFor(f), m = myFor(f);
      let n = '';
      if (m) n = m.status === 'Confirmed'
        ? '<div class="notice notice-ok"><strong>&#10003; You are registered for this class.</strong></div>'
        : '<div class="notice notice-warn"><strong>You are on the waitlist (#' + h(m.position) + ').</strong> You move up automatically if someone cancels.</div>';
      else if (x) n = x.seatsAvailable > 0
        ? '<div class="notice notice-info"><strong>' + x.seatsAvailable + ' seat' + (x.seatsAvailable === 1 ? '' : 's') + ' open</strong> right now.</div>'
        : '<div class="notice notice-warn"><strong>This class is full.</strong> If you submit it, you join the waitlist' + (x.seatsWaitlisted ? ' behind ' + x.seatsWaitlisted + ' other' + (x.seatsWaitlisted === 1 ? '' : 's') : '') + '.</div>';
      const body = document.getElementById('detailBody');
      if (n) body.insertAdjacentHTML('afterbegin', n);
      if (m) {
        const foot = document.getElementById('detailFoot');
        foot.insertAdjacentHTML('afterbegin', '<button type="button" class="btn btn-remove" data-ehrm-cancel="' + h(m.unitKey) + '">Cancel my registration</button>');
      }
    };

    const basePending = window.renderPending;
    window.renderPending = function () {
      basePending();
      if (!live.ok) return;
      const a = document.getElementById('submitBtn');
      if (a) {
        const b = document.createElement('button');
        b.type = 'button'; b.className = 'btn btn-primary'; b.id = 'submitBtn'; b.setAttribute('data-ehrm-submit', '1');
        b.textContent = 'Submit registration'; b.disabled = live.busy;
        a.replaceWith(b);
      }
      const next = document.querySelector('#pendingBody details.next');
      if (next) next.innerHTML = '<summary>What happens when I submit?</summary><ol>'
        + '<li>Your request is saved on the scheduler share' + (live.variant === 'optionAC_inboxIngest' ? ' and processed within a minute' : '') + '.</li>'
        + '<li>Each class is confirmed in the order requests arrive. If a class is full you join its waitlist and move up automatically when someone cancels.</li>'
        + '<li>You see the result right here, and under <strong>My Registrations</strong> afterward.</li></ol>';
      const body = document.getElementById('pendingBody');
      if (body && document.querySelector('#pendingBody .pend')) {
        const u = live.user || {};
        const fixed = u.email && !live.settings.allowRegisterOthers;
        body.insertAdjacentHTML('beforeend', '<div class="ehrm-id"><label>Your e-mail <input id="ehrmEmail" type="email" autocomplete="email" value="'
          + h(u.email || '') + '"' + (fixed ? ' readonly' : ' required') + '></label><label>Your name <input id="ehrmName" type="text" value="'
          + h(u.displayName || '') + '"' + (fixed ? ' readonly' : '') + '></label></div>');
      }
    };

    // The watcher serves help.html next to the page; the page's own guide link points at the GitHub Pages guide folder.
    document.querySelectorAll('a[href="userGuides/"]').forEach(a => { a.href = 'help.html'; });

    document.addEventListener('click', e => {
      const t = e.target.closest('button,a'); if (!t) return;
      if (t.id === 'activeBtn' && live.ok) { e.preventDefault(); e.stopImmediatePropagation(); openMine(); return; }
      if (t.hasAttribute('data-ehrm-submit')) { e.preventDefault(); e.stopImmediatePropagation(); submitPending(); return; }
      if (t.hasAttribute('data-ehrm-cancel')) { e.preventDefault(); e.stopImmediatePropagation(); cancelUnit(t.getAttribute('data-ehrm-cancel')); }
    }, true);
  }

  // Page changes that only make sense while the watcher answers (otherwise the page keeps its Power App checkout).
  let pageIsLive = false;
  function livePage() {
    if (pageIsLive) return;
    pageIsLive = true;
    // "My Active Classes" opens the local My Registrations list instead of the Power App.
    const act = document.getElementById('activeBtn');
    if (act) {
      act.removeAttribute('target'); act.title = 'See and cancel your registrations'; act.innerHTML = 'My Registrations';
      act.setAttribute('role', 'button'); act.setAttribute('aria-haspopup', 'dialog'); act.setAttribute('href', '#');
    }

    // Instructions on the page talk about the Power App checkout; reword them for this version.
    document.querySelectorAll('li, p').forEach(el => {
      if (el.closest('dialog')) return;
      const t = el.textContent;
      if (el.tagName === 'LI' && /Proceed to\s+Checkout|Check out:/i.test(t)) el.innerHTML = 'Open <strong>My Class List</strong>, check your classes, and press <strong>Submit registration</strong>.';
      else if (el.tagName === 'LI' && /newly launched checkout window/i.test(t)) el.innerHTML = 'See your result right away: <strong>Confirmed</strong>, or <strong>Waitlisted</strong> with your place in line.';
      else if (el.tagName === 'LI' && /^\s*Finish:/.test(t)) el.innerHTML = '<strong>Finish:</strong> your result shows right away. See or cancel your classes any time under <strong>My Registrations</strong>.';
      else if (el.tagName === 'P' && /^\s*Already registered\?/.test(t)) el.innerHTML = 'Already registered? Select <strong>My Registrations</strong> at the top of this page to see or cancel your classes.';
    });
    document.querySelectorAll('p.fine, p.result-note').forEach(el => {
      if (/checked in the Training App/i.test(el.textContent)) el.textContent = el.textContent.replace(/\s+/g, ' ').replace(/Open seats are checked in the Training App when you check out\.?/i, 'Seat counts come from the shared schedule and are checked again the moment you press Submit registration.');
    });
    const fa = document.getElementById('footApp'); if (fa && fa.closest('li')) fa.closest('li').style.display = 'none';
  }

  /* ---------- submit / cancel ---------- */
  let resultDlg, mineDlg;
  function outcomeLine(item) {
    const s = typeof S !== 'undefined' ? S.find(x => SK(x) === item.sessionKey) : null;
    const name = s ? s.cls + ' \u00b7 ' + fmtDate(s.d, true) + ', ' + s.stx : item.sessionKey;
    let cls = 'ok', txt;
    switch (item.outcome) {
      case 'Registered': case 'AlreadyRegistered':
        if (item.status === 'Waitlisted') { cls = 'wait'; txt = 'Waitlisted (#' + item.position + ')'; } else txt = 'Confirmed';
        if (item.outcome === 'AlreadyRegistered') txt += ' (you were already registered)';
        break;
      case 'Cancelled': txt = 'Cancelled'; break;
      case 'NotRegistered': cls = 'wait'; txt = 'You were not registered for this class'; break;
      default: cls = 'bad'; txt = 'Not registered: ' + (item.reason || item.outcome);
    }
    return '<li><span class="' + cls + '">' + h(txt) + '</span> &mdash; ' + h(name) + '</li>';
  }
  function showResult(title, res) {
    resultDlg = resultDlg || makeDialog('ehrmResultDlg', 'Result');
    document.getElementById('ehrmResultDlgTitle').textContent = title;
    const items = res && Array.isArray(res.results) ? res.results : [];
    // A multi-day class reports every day; show one line per class.
    const seen = new Set(), lines = [];
    items.forEach(i => { const s = typeof S !== 'undefined' ? S.find(x => SK(x) === i.sessionKey) : null; const k = s ? unitOf(s) : i.sessionKey; if (!seen.has(k)) { seen.add(k); lines.push(outcomeLine(i)); } });
    document.getElementById('ehrmResultDlgBody').innerHTML = lines.length ? '<ul class="ehrm-res">' + lines.join('') + '</ul>' : '<p>' + h((res && res.message) || 'No result.') + '</p>';
    document.getElementById('ehrmResultDlgFoot').innerHTML = '<button type="button" class="btn btn-primary" data-close>OK</button>';
    open(resultDlg);
  }
  async function waitForResult(r) {
    // Option A/C answers 202 Pending; poll until the request has been processed.
    if (r.status !== 202 || !r.data || !r.data.submissionId) return r;
    const every = Math.max(1, +(live.settings.pollStatusSeconds || 3)) * 1000, until = Date.now() + 180000;
    toast('Request saved. Confirming your seats\u2026');
    while (Date.now() < until) {
      await new Promise(ok => setTimeout(ok, every));
      const s = await api('/api/status/' + r.data.submissionId);
      if (s.status === 200 && s.data && s.data.state === 'Done') return { status: 200, data: s.data };
      if (s.status === 200 && s.data && s.data.state === 'Rejected') return { status: 400, data: s.data };
    }
    return { status: 202, data: { message: 'Your request is saved but has not been processed yet. Check My Registrations in a few minutes.' } };
  }
  async function send(body) {
    live.busy = true;
    try {
      let r = await api('/api/submit', body);
      r = await waitForResult(r);
      return r;
    } catch (e) {
      return { status: 0, data: { message: 'The local scheduler stopped answering. Close this page and open the scheduler again.' } };
    } finally { live.busy = false; }
  }
  async function submitPending() {
    if (live.busy) return;
    const items = pendingSessions();
    if (!items.length || !hasRole()) return;
    const emailEl = document.getElementById('ehrmEmail'), nameEl = document.getElementById('ehrmName');
    const email = (emailEl ? emailEl.value : (live.user && live.user.email) || '').trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { toast('Please enter your VA e-mail address.'); if (emailEl) emailEl.focus(); return; }
    const btn = document.getElementById('submitBtn'); if (btn) { btn.disabled = true; btn.textContent = 'Submitting\u2026'; }
    const r = await send({ action: 'Register', email, name: nameEl ? nameEl.value.trim() : '', role: state.role, sessionKeys: items.map(SK) });
    if (r.status === 200 && r.data && Array.isArray(r.data.results)) {
      const ok = r.data.results.filter(i => i.outcome === 'Registered' || i.outcome === 'AlreadyRegistered').map(i => i.sessionKey);
      state.pending = state.pending.filter(k => !ok.includes(SK(byKey[k])));
      saveState();
      const d = document.getElementById('pendingDlg'); if (d.open) d.close();
      showResult('Registration result', r.data);
    } else {
      showResult('Not submitted', { message: (r.data && (r.data.message || r.data.error)) || ('The scheduler answered ' + r.status + '. Please try again.') });
      if (btn) { btn.disabled = false; btn.textContent = 'Submit registration'; }
    }
    await reloadLive();
  }
  async function cancelUnit(unitKey) {
    if (live.busy) return;
    const m = live.mine.find(x => x.unitKey === unitKey); if (!m) return;
    const s = typeof S !== 'undefined' ? S.find(x => SK(x) === unitKey) : null;
    if (!confirm('Cancel your registration for ' + (s ? s.cls + ' on ' + fmtDate(s.d, true) : 'this class') + '?')) return;
    const email = (live.user && live.user.email) || (document.getElementById('ehrmEmail') || {}).value || '';
    const r = await send({ action: 'Cancel', email, sessionKeys: m.sessionKeys });
    ['detailDlg', 'ehrmMineDlg'].forEach(id => { const d = document.getElementById(id); if (d && d.open) d.close(); });
    if (r.status === 200 && r.data && Array.isArray(r.data.results)) showResult('Cancellation result', r.data);
    else showResult('Not cancelled', { message: (r.data && (r.data.message || r.data.error)) || 'Please try again.' });
    await reloadLive();
  }
  function openMine() {
    mineDlg = mineDlg || makeDialog('ehrmMineDlg', 'My Registrations');
    const u = live.user || {};
    document.getElementById('ehrmMineDlgSub').textContent = u.email ? 'For ' + u.email : 'Your e-mail address could not be looked up; registrations made with another address are not shown.';
    const rows = live.mine.map(m => {
      const s = typeof S !== 'undefined' ? S.find(x => SK(x) === m.unitKey) : null;
      const label = s ? s.cls + ' \u00b7 ' + s.parts.map(p => fmtDate(p.d, true)).join(' + ') + ', ' + s.stx + ' \u00b7 ' + s.loc : m.unitKey;
      const st = m.status === 'Confirmed' ? '<span class="pill pill-mine">Confirmed</span>' : '<span class="pill pill-wait">Waitlisted #' + h(m.position) + '</span>';
      return '<li><span>' + h(label) + ' ' + st + '</span><button type="button" class="btn btn-remove" data-ehrm-cancel="' + h(m.unitKey) + '">Cancel</button></li>';
    });
    document.getElementById('ehrmMineDlgBody').innerHTML = rows.length ? '<ul class="ehrm-mine">' + rows.join('') + '</ul>' : '<div class="empty">You have no active registrations.</div>';
    document.getElementById('ehrmMineDlgFoot').innerHTML = '<button type="button" class="btn btn-primary" data-close>Close</button>';
    open(mineDlg);
  }

  /* ---------- keep-alive ---------- */
  function startKeepAlive() {
    const beat = Math.max(15, +(live.settings.heartbeatSeconds || 60)) * 1000;
    setInterval(() => { api('/api/heartbeat', {}).catch(() => { }); }, beat);
    setInterval(() => { if (!document.hidden && !live.busy) loadSessions().then(ok => { live.ok = ok && live.ok; renderStrip(); if (ok && typeof refresh === 'function') refresh(); }).catch(() => { }); }, 60000);
    window.addEventListener('pagehide', () => { try { navigator.sendBeacon('/api/bye?t=' + token, ''); } catch (e) { } });
  }

  document.addEventListener('DOMContentLoaded', () => {
    addStyles();
    installHooks();
    reloadLive().then(startKeepAlive);
  });
})();
