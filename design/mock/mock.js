const $ = selector => document.querySelector(selector);
const esc = value => String(value).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const icon = name => `<i class="i i-${name}" aria-hidden="true"></i>`;
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;

const RING = '<path d="M99.6 6.1C91.9 7.2 80.5 10.4 72.8 13.5C66.8 15.9 51.4 24.5 50.6 25.9C50.3 26.3 51.9 28.8 54.1 31.5C59.7 38.5 62.5 48.1 61.6 57.1L61 64L67.2 58.9C80.3 48.3 95.4 42.9 112.5 42.7C124.4 42.6 132.1 44.4 143.5 49.9C181.3 68.2 195.1 114.4 173.8 151.2C166.3 164.2 152.9 175.9 139.1 181.5C98 198.2 50.8 172.3 42.4 128.4C39.8 114.7 41.2 98.6 46 87.4C47.1 84.9 48 82.7 48 82.5C48 82.4 45.2 83.4 41.8 84.8C34 88.1 22.1 88.4 15 85.6C12.5 84.7 9.9 83.8 9.1 83.7C5.5 83.2 2.3 108.9 3.9 124.7C12.3 206.7 105.5 251.8 173.4 206.6C206.3 184.7 225.2 144.3 221 104.9C216.2 59.9 188.7 24 148.7 10.5C134.2 5.7 114.7 3.9 99.6 6.1Z"/>';
const ORBIT = '<path class="orbit" d="M16.5 30.4C7.6 34.5 3 41.9 3 51.7C3.1 69.8 22.7 80.7 38 71.2C49.9 63.8 52.4 46.8 43.2 35.8C39.7 31.7 31.6 28 26 28C23.4 28 19.4 29 16.5 30.4Z"/>';
const CORE = '<path d="M104 85.9C95.7 88.4 88.4 95.7 85 104.6C77.8 123.8 92.1 144.2 112.9 144.2C144.1 144.2 153.2 100.7 124.7 87.4C119.3 84.9 109.6 84.2 104 85.9Z"/>';
const mark = (size, kind = '') => `<svg class="mark ${kind}" width="${(size * 224 / 234).toFixed(1)}" height="${size}" viewBox="0 0 224 234" aria-hidden="true"><g>${RING}${ORBIT}${CORE}</g></svg>`;
const wave = (bars = 5) => `<span class="wave" aria-hidden="true">${'<b></b>'.repeat(bars)}</span>`;

// ---------- Data ----------

const QUESTION = {
  text: 'Keep the old webhook endpoint while clients migrate?',
  choices: ['Keep it for 30 days', 'Remove it in this PR'],
};
const freshSessions = () => ({
  billing: {
    title: 'Billing webhook migration', place: 'billing', model: 'claude-opus-5-5', state: 'waiting', since: '2m', ask: true,
    log: [
      { me: 'Move billing to the v2 webhook signature and update the handlers.' },
      { work: 'Read 14 files, ran 3 commands', more: ['rg "webhooks/v1"', 'pnpm test billing', 'git log -5 src/webhooks'] },
      { it: 'The v2 signature is in place and the handlers verify it. Two clients still call <code>/webhooks/v1</code>: the admin app and the mobile backend.' },
    ],
  },
  auth: {
    title: 'Fix token refresh race', place: 'auth', model: 'gpt-6.2-sol', state: 'running', since: '4m', agents: 2, now: 'Running the Firefox suite',
    log: [
      { me: 'Refresh gets called twice when two tabs wake up together. Find the race and fix it.' },
      { work: 'Read 9 files, ran 2 commands', more: ['rg "refreshToken" src', 'pnpm test refresh'] },
      { it: 'Both tabs read the same expired token, then each one calls <code>/oauth/refresh</code>. The first call rotates the refresh token, so the second is rejected and that tab signs out.' },
      { it: "I'm adding one shared refresh per user in <code>refresh.ts</code>. Later callers wait for the first." },
      { work: 'Edited 2 files', add: 64, del: 18, more: ['src/refresh.ts  +51 -12', 'src/session.ts  +13 -6'] },
    ],
  },
  pg: {
    title: 'Upgrade the Postgres driver', place: 'api', model: 'claude-sonnet-5-5', state: 'running', since: '11m', now: 'Waiting for CI on PR 482',
    log: [{ me: 'Upgrade the Postgres driver and get CI green.' }, { work: 'Edited 3 files', add: 31, del: 40, more: ['package.json  +1 -1', 'src/pool.ts  +22 -31', 'src/query.ts  +8 -8'] }, { it: "The driver is on the new major version. I'm waiting for CI before I touch the pool settings." }],
  },
  checkout: {
    title: 'Flaky checkout test', place: 'storefront', model: 'gpt-6.2-sol', state: 'done', since: '12m',
    log: [{ me: 'checkout.spec.ts fails about once in ten runs. Why?' }, { work: 'Ran 1 command', more: ['pnpm test checkout --repeat 40'] }, { it: 'The test clicks Pay before the shipping quote arrives. I made it wait for the quote, and it passed 40 runs in a row.' }],
  },
  notes: {
    title: 'December release notes', place: 'docs', model: 'claude-haiku-5-5', state: 'idle', since: '1h',
    log: [{ me: 'Draft release notes from the merged PRs.' }, { it: 'The draft is in <code>docs/releases/december.md</code>. It covers 23 PRs in four groups.' }],
  },
  rate: {
    title: 'Rate limit the export endpoint', place: 'api', model: 'gpt-6.2-sol', state: 'idle', since: '5h', old: true,
    log: [{ me: 'Limit exports to 10 per hour per account.' }, { it: 'Done in PR 479. Requests over the limit get a 429 with a retry time.' }],
  },
  a11y: {
    title: 'Keyboard focus in the date picker', place: 'storefront', model: 'claude-opus-5-5', state: 'idle', since: '1d', old: true,
    log: [{ me: 'Focus gets lost when the date picker closes.' }, { it: 'Focus now returns to the field that opened it.' }],
  },
  retries: {
    title: 'Retry failed webhooks with backoff', place: 'billing', model: 'gpt-6.2-sol', state: 'idle', since: '2d', old: true,
    log: [{ me: 'Retry failed webhook deliveries with exponential backoff.' }, { it: 'Deliveries retry 6 times over 2 hours, then land in the dead letter table.' }],
  },
  runners: {
    title: 'Move CI to the new runners', place: 'infra', model: 'claude-sonnet-5-5', state: 'idle', since: '3d', old: true,
    log: [{ me: 'Switch every workflow to the arm64 runners.' }, { it: 'All 9 workflows run on arm64. The cache key now includes the architecture.' }],
  },
});
const LIMITS = [
  { name: 'Claude', used: 62, all: [['5-hour', 34, 'resets in 2h 10m'], ['Weekly', 62, 'resets in 3d 4h']] },
  { name: 'Codex', used: 18, all: [['5-hour', 9, 'resets in 3h 41m'], ['Weekly', 18, 'resets in 5d 12h']] },
];

const S = {
  look: 'dark', scene: 'panel', daemon: 'ready', open: true, view: 'home', q: '', pick: 0, limit: '', all: false, menu: '', banner: false, fail: '', term: null, settings: false,
  opener: 'herdr', command: '', prefs: { login: true, notify: true },
  voice: { phase: 'off', mode: 'idle', muted: false, problem: '', focus: 'auth', captions: [], linger: false },
  sessions: freshSessions(), setup: { mic: false, key: false, login: true },
};

// ---------- Views ----------

const list = () => Object.entries(S.sessions);
const count = state => list().filter(([, s]) => s.state === state).length;
const inVoice = () => S.voice.phase !== 'off';
const voiceShown = () => inVoice() || S.voice.problem !== '';
const VOICE_LABEL = { connecting: 'Connecting', speaking: 'Speaking', thinking: 'Working on it' };
const voiceLabel = () => VOICE_LABEL[S.voice.phase] ?? (S.voice.muted ? 'Muted' : 'Listening');

function summary() {
  if (S.daemon === 'stopped') return 'Daemon stopped';
  if (S.daemon === 'starting') return 'Starting the daemon';
  if (S.daemon === 'stopping') return 'Stopping when the current runs finish';
  const parts = [];
  if (count('waiting')) parts.push(`${count('waiting')} needs you`);
  if (count('running')) parts.push(`${count('running')} running`);
  return parts.join(', ') || (list().length ? 'Nothing running' : 'Ready');
}

const meta = s => [s.place, s.model, s.agents ? `${s.agents} subagents` : ''].filter(Boolean).join(' · ');
const moreButton = (kind, label, name = 'ellipsis', key = '') => `<button class="ib" data-act="menu" data-value="${kind}" aria-label="${label}" title="${label}${key ? `  ${key}` : ''}" aria-haspopup="menu" aria-expanded="${S.menu === kind}">${icon(name)}</button>`;

const OPENERS = {
  herdr: ['herdr in WezTerm', 'If a herdr pane already has the session, Felan switches to it. Otherwise it opens a herdr tab in the session folder. WezTerm comes to the front because herdr runs in it.'],
  wezterm: ['WezTerm', 'Opens a WezTerm window in the session folder.'],
  terminal: ['Terminal', 'Opens a Terminal window in the session folder. macOS asks once to let Felan control Terminal.'],
  iterm: ['iTerm2', 'Opens an iTerm2 window in the session folder. macOS asks once to let Felan control iTerm2.'],
  custom: ['Custom command', 'Felan replaces {folder} with the session folder and {felan} with the command that opens the session, and quotes both.'],
};
const opener = () => OPENERS[S.opener][0];
const folders = () => [...new Set(list().map(([, s]) => s.place))];

// Sessions that need you come first, then running ones, then the rest by last activity.
const RANK = { waiting: 0, running: 1 };
const ordered = () => list().sort(([, a], [, b]) => (RANK[a.state] ?? 2) - (RANK[b.state] ?? 2));
function results() {
  const q = S.q.trim().toLowerCase();
  if (!q) return ordered().filter(([, s]) => S.all || !s.old);
  return ordered().filter(([id, s]) => `${s.title} ${s.place} ${s.ask ? QUESTION.text : ''} ${id}`.toLowerCase().includes(q));
}

function row([id, s], i) {
  const look = { running: ['run', mark(13), `Running ${s.since}`], waiting: ['wait', icon('questionmark-circle-fill'), 'Needs you'], done: ['', icon('checkmark'), `${s.since} ago`], idle: ['', icon('checkmark'), `${s.since} ago`] }[s.state];
  const below = s.state === 'waiting' && s.ask ? QUESTION.text : meta(s);
  return `<div class="row" role="option" id="opt-${id}" aria-selected="${i === S.pick}" data-act="session" data-value="${id}"><span class="gl ${look[0]}">${look[1]}</span><b class="cut">${esc(s.title)}</b><span class="st num ${look[0]}">${look[2]}</span><small class="cut">${esc(below)}</small></div>`;
}

// The tile shows the weekly limit until a shorter one is past 75% and closer to stopping you.
function tile(l) {
  const weekly = l.all.find(([name]) => name === 'Weekly');
  const short = l.all.find(([name, used]) => name !== 'Weekly' && used >= 75 && used > weekly[1]);
  const [name, used] = short ?? weekly;
  return `<button class="tile ${short ? 'high' : ''}" data-act="limit" data-value="${l.name}" aria-expanded="${S.limit === l.name}"><span><b>${l.name}</b><span class="num use">${short ? icon('exclamationmark-triangle-fill') : ''}${name} ${used}%</span></span><span class="meter"><i style="width:${used}%"></i></span></button>`;
}

function failure() {
  if (!S.fail) return '';
  return `<div class="notice" role="alert">${icon('exclamationmark-triangle-fill')}<div><b>Couldn't open ${esc(S.sessions[S.fail].title)}</b><p>The herdr command failed with exit code 1.</p>
    <span><button class="btn" data-act="session" data-value="${S.fail}">Try again</button><button class="btn" data-act="settings">Settings…</button></span></div>
    <button class="ib plain" data-act="dismiss-fail" aria-label="Dismiss" title="Dismiss">${icon('xmark')}</button></div>`;
}

const homeHead = () => `${mark(22)}<div class="who"><h2>Felan</h2><p>${summary()}</p></div>
  ${list().length ? moreButton('new', 'New session', 'square-and-pencil', '⌘N') : ''}${moreButton('app', 'More')}`;

function homeBody() {
  const limits = S.scene === 'limit' ? LIMITS.map(l => l.name === 'Claude' ? { ...l, all: [['5-hour', 81, 'resets in 41m'], l.all[1]] } : l) : LIMITS;
  const open = limits.find(l => l.name === S.limit);
  const found = results();
  const older = list().filter(([, s]) => s.old).length;
  const query = S.q.trim();
  const sessions = !list().length
    ? `<div class="empty"><b>No sessions yet</b><p>Start one here, or run <code>felan</code> in a terminal and it shows up in this list.</p><button class="btn big pri" data-act="menu" data-value="new" aria-haspopup="menu">New session</button></div>`
    : `<div class="sec"><span>${query ? (found.length ? `${found.length} of ${list().length} sessions` : '') : 'Recent'}</span>${!query && older ? `<button class="link" data-act="all">${S.all ? 'Recent only' : `Show ${older} older`}</button>` : ''}</div>
      ${found.length ? `<div role="listbox" id="results" aria-label="Sessions">${found.map(row).join('')}</div>`
        : `<div class="empty"><p>No session matches "${esc(query)}".</p><button class="link" data-act="clear">Clear search</button></div>`}`;
  return `<div class="body">${failure()}${sessions}
      <div class="sec"><span>Limits</span></div>
      <div class="limits">${limits.map(tile).join('')}</div>
      ${open ? `<div class="detail num">${open.all.map(([name, used, reset]) => `<div><span>${name}</span><span><b>${used}% used</b> · ${reset}</span></div>`).join('')}</div>` : ''}
    </div>`;
}

function setupView() {
  const item = (ok, title, text, control = '') => `<li class="${ok ? 'ok' : ''}">${ok ? icon('checkmark-circle-fill') : '<span></span>'}<div><b>${title}</b><small>${text}</small></div>${control}</li>`;
  const ready = S.setup.mic && S.setup.key;
  return [`${mark(22)}<div class="who"><h2>Set up Felan</h2><p>${ready ? 'Ready. Hold right ⌥ in any app to talk.' : 'Sessions already work. Voice needs two permissions.'}</p></div>`,
    `<div class="body"><ul class="steps">
      ${item(true, `Sessions open in ${S.opener === 'herdr' ? 'herdr' : opener()}`, S.opener === 'herdr' ? 'herdr is running in WezTerm.' : 'Change it any time in Settings.', '<button class="btn" data-act="settings">Change…</button>')}
      ${item(true, 'ChatGPT plan', 'Signed in to Codex. Voice uses this login.')}
      ${item(S.setup.mic, 'Microphone', 'Opens only while you talk or during a call.', S.setup.mic ? '' : '<button class="btn" data-act="grant" data-value="mic">Allow</button>')}
      ${item(S.setup.key, 'Right ⌥ in every app', 'macOS calls this Accessibility access.', S.setup.key ? '' : '<button class="btn" data-act="grant" data-value="key">Open Settings</button>')}
    </ul></div><div class="acts" style="padding-top:2px"><button class="btn big ${ready ? 'pri' : ''}" data-act="setup-done">${ready ? 'Show my sessions' : 'Skip voice for now'}</button></div>`];
}

function stoppedView() {
  const busy = S.daemon === 'starting';
  return [`<span style="opacity:.5">${mark(22)}</span><div class="who"><h2>Felan</h2><p>${summary()}</p></div>${moreButton('app', 'More')}`,
    `<p class="stopped" style="padding-left:16px;padding-right:16px">Start the daemon to see your sessions and use voice.</p>
    <div class="acts"><button class="btn big" style="flex:1" data-act="noop">Show logs</button><button class="btn big pri" style="flex:1" data-act="start" aria-disabled="${busy}">Start daemon</button></div>`];
}
const VIEWS = { home: () => [homeHead(), homeBody()], setup: setupView, stopped: stoppedView };

const PROBLEMS = {
  mic: ['Felan can\'t hear you', 'Microphone access is off in System Settings.', 'Open Settings', 'fix-mic'],
  dropped: ['Call dropped', 'The voice connection closed. Your sessions keep running.', 'Call again', 'call'],
};

// One row for every voice state. Controls keep their place and text streams below them.
function liveRow(inPanel) {
  const v = S.voice;
  if (v.problem) {
    const [title, text, fix, act] = PROBLEMS[v.problem];
    return `<div class="live"><span class="orb bad">${icon(v.problem === 'mic' ? 'mic-slash-fill' : 'phone-down-fill')}</span><div class="txt"><b>${title}</b><small>${text}</small></div>
      <button class="ib plain" data-act="dismiss" aria-label="Dismiss" title="Dismiss">${icon('xmark')}</button></div><button class="btn big fix" data-act="${act}">${fix}</button>`;
  }
  const open = inPanel ? '' : `<button class="ib plain" data-act="open" aria-label="Open in ${opener()}" title="Open in ${opener()}">${icon('arrow-up-forward')}</button>`;
  const title = esc(S.sessions[v.focus]?.title ?? 'All sessions');
  if (!inVoice()) return `<div class="live"><span class="orb">${mark(18)}</span><div class="txt"><b>Hold right ⌥ to reply</b><small class="cut">${title}</small></div>${open}</div>`;
  const held = v.mode === 'push-to-talk' && v.phase === 'listening';
  return `<div class="live"><span class="orb ${v.phase}">${wave(5)}</span><div class="txt"><b>${voiceLabel()}</b><small class="cut">${held ? 'Release right ⌥ to send' : title}</small></div>
    ${v.mode === 'call' ? `<button class="ib ${v.muted ? 'off' : ''}" data-act="mute" aria-pressed="${v.muted}" aria-label="Mute" title="${v.muted ? 'Unmute' : 'Mute'}">${icon(v.muted ? 'mic-slash-fill' : 'mic-fill')}</button>
      <button class="ib end" data-act="end" aria-label="End call" title="End call  double-tap right ⌥">${icon('phone-down-fill')}</button>` : open}</div>`;
}

const captions = () => S.voice.captions.map(c => c.who === 'action' ? `<p class="action">${icon('arrow-turn-down-right')}${esc(c.text)}</p>`
  : c.who === 'user' ? `<p class="user"><b>You</b>${esc(c.text)}</p>` : `<p>${esc(c.text)}</p>`).join('')
  || (S.voice.mode === 'call' ? '<p class="hint">Ask about any session, or tell one what to do.</p>' : '');

function menuView() {
  const button = (name, label, key = '', act = 'close-menu', kind = '', value = '') => `<button role="menuitem" tabindex="-1" class="${kind}" data-act="${act}"${value ? ` data-value="${value}"` : ''}><span class="ic">${name ? icon(name) : ''}</span>${label}${key ? `<kbd>${key}</kbd>` : ''}</button>`;
  if (S.menu === 'app') {
    return `${button('gearshape', 'Settings…', '⌘,', 'settings')}${button('doc-text', 'Show logs')}${S.daemon === 'ready' ? `<hr>${button('arrow-clockwise', 'Restart daemon', '', 'restart-daemon')}${button('stop-fill', 'Stop daemon', '', 'stop-daemon', 'danger')}` : ''}<hr>${button('power', 'Quit Felan', '⌘Q')}<p>Felan 0.44.0 · daemon 0.10.0</p>`;
  }
  if (S.menu === 'new') return `<p>New session in</p>${folders().map(f => button('folder', `~/work/${f}`, '', 'new-in', '', f)).join('')}<hr>${button('', 'Choose folder…')}`;
  return Object.entries(OPENERS).map(([key, [label]], i) => `${i === 1 || key === 'custom' ? '<hr>' : ''}<button role="menuitemradio" tabindex="-1" aria-checked="${S.opener === key}" data-act="opener" data-value="${key}"><span class="ic">${S.opener === key ? icon('checkmark') : ''}</span>${label}</button>`).join('');
}

// Stand-in for the session as the Felan TUI shows it in the terminal.
const plain = html => html.replace(/<[^>]+>/g, '');
function terminalText() {
  const s = S.term.id ? S.sessions[S.term.id] : null;
  const lines = [`<span class="dim">Felan</span>  <b>${esc(s?.title ?? 'New session')}</b>`, ''];
  for (const m of s?.log ?? []) {
    if (m.me) lines.push(`<span class="you">› ${esc(m.me)}</span>`, '');
    else if (m.work) lines.push(`<span class="dim">● ${esc(m.work)}</span>`, '');
    else if (m.it) lines.push(esc(plain(m.it)), '');
    else if (m.note) lines.push(`<span class="dim">${esc(m.note)}</span>`, '');
  }
  if (!s) lines.push('<span class="dim">What should Felan do?</span>');
  if (s?.state === 'running') lines.push(`<span class="go">◌ ${esc(s.now)}…</span>`);
  if (s?.state === 'waiting') lines.push(`<span class="ask">? ${esc(QUESTION.text)}</span>`, ...QUESTION.choices.map((c, i) => `${i ? ' ' : '<span class="go">›</span>'} ${i + 1}. ${esc(c)}`), '<span class="dim">  ↑↓ choose · ↩ answer</span>');
  return lines.join('\n');
}

function settingsView() {
  const line = (label, control, note = '') => `<div class="srow"><span>${label}${note ? `<small>${note}</small>` : ''}</span>${control}</div>`;
  const toggle = (key, label) => line(label, `<button class="switch" role="switch" aria-checked="${S.prefs[key]}" aria-label="${label}" data-act="pref" data-value="${key}"></button>`);
  return `<h3>Sessions</h3>
    <div class="group">${line('Open sessions in', `<button class="popup" data-act="menu" data-value="opener" aria-haspopup="menu" aria-expanded="${S.menu === 'opener'}">${esc(opener())}${icon('chevron-up-chevron-down')}</button>`)}
      ${S.opener === 'custom' ? '<div class="srow col"><label for="cmd">Command</label><input id="cmd" class="field" spellcheck="false" autocomplete="off"></div>' : ''}
      ${line('Felan', '<span class="val num">0.44.0 · ~/.local/bin/felan</span>', 'Found through your login shell.')}</div>
    <p class="cap">${esc(OPENERS[S.opener][1])}</p>
    <h3>Voice</h3>
    <div class="group">${line('Talk key', '<span class="val">Right ⌥</span>', 'Hold to talk. Double-tap to start or end a call.')}${line('Microphone', '<span class="val">MacBook Pro Microphone</span>')}${line('Voice login', '<span class="val">ChatGPT plan</span>')}</div>
    <h3>General</h3>
    <div class="group">${toggle('login', 'Open at login')}${toggle('notify', 'Notify me when a session needs me')}</div>`;
}

// ---------- Render ----------

const cache = new Map();
let lastScreen = '';
let frozen = 0;

// Redraws keep keyboard focus on the control with the same action.
function put(selector, html) {
  if (cache.get(selector) === html) return false;
  cache.set(selector, html);
  const el = $(selector);
  const active = el.contains(document.activeElement) ? document.activeElement : null;
  el.innerHTML = html;
  if (active?.dataset.act) {
    const { act, value } = active.dataset;
    const same = el.querySelector(`[data-act="${act}"]${value === undefined ? '' : `[data-value="${value}"]`}`);
    (same ?? $('#panel')).focus({ preventScroll: true });
  }
  return true;
}
function stream(selector) {
  if (put(selector, captions())) $(selector).scrollTop = $(selector).scrollHeight;
}

function statusItem() {
  if (inVoice()) return ['live', `${mark(15)}<span style="font-size:12px;display:flex">${wave(4)}</span>`];
  if (S.daemon === 'stopped' || S.daemon === 'starting') return ['off', mark(16)];
  const n = count('waiting');
  return ['', n ? `${mark(16, 'attn')}<span class="num">${n}</span>` : mark(16)];
}

function render() {
  document.documentElement.dataset.look = S.look;
  const item = $('#item');
  const [kind, inner] = statusItem();
  item.className = `status-item ${kind}`;
  item.setAttribute('aria-expanded', S.open);
  item.setAttribute('aria-label', `Felan, ${inVoice() ? voiceLabel() : summary()}`);
  put('#item', inner);
  // A call keeps the mic open while Felan speaks, so you can interrupt.
  $('#micdot').hidden = !inVoice() || S.voice.muted || S.voice.phase === 'connecting' || (S.voice.mode !== 'call' && S.voice.phase !== 'listening');

  const view = S.daemon === 'stopped' || S.daemon === 'starting' ? 'stopped' : S.view;
  const panel = $('#panel');
  panel.className = `panel glass pop ${S.open ? '' : 'gone'}`;

  // Voice and search hold the panel's height, so the list changing under them can't move the call controls.
  const searching = S.q.trim() !== '';
  const hold = S.open && view === 'home' && (voiceShown() || searching);
  if (!hold || view !== lastScreen) frozen = 0;
  if (hold && !frozen && searching && !voiceShown()) frozen = panel.offsetHeight;

  const top = $('#view .body')?.scrollTop ?? 0;
  const [head, rest] = VIEWS[view]();
  put('#head', head);
  put('#view', rest);
  const found = view === 'home' ? results() : [];
  $('#searchbox').hidden = view !== 'home' || !list().length;
  $('#clear').hidden = !S.q;
  if ($('#q').value !== S.q) $('#q').value = S.q;
  if (found[S.pick]) $('#q').setAttribute('aria-activedescendant', `opt-${found[S.pick][0]}`); else $('#q').removeAttribute('aria-activedescendant');

  $('#dock').hidden = view !== 'home';
  $('#startcall').hidden = voiceShown();
  $('#startcall').classList.toggle('quiet', list().length === 0);
  $('#livebox').hidden = !voiceShown();
  $('#dockcaps').hidden = S.voice.problem !== '';
  if (voiceShown()) { put('#docklive', liveRow(true)); stream('#dockcaps'); }

  const body = $('#view .body');
  if (body) body.scrollTop = view === lastScreen ? top : 0;
  if (hold && !frozen) { panel.style.height = ''; frozen = panel.offsetHeight; }
  panel.style.height = frozen ? `${frozen}px` : '';
  lastScreen = view;

  const hud = !S.open && (voiceShown() || S.voice.linger);
  $('#hud').classList.toggle('gone', !hud);
  if (hud) { put('#hudlive', liveRow(false)); $('#hudcaps').hidden = S.voice.problem !== ''; stream('#hudcaps'); }

  $('#term').classList.toggle('gone', !S.term);
  if (S.term) {
    const place = S.term.id ? S.sessions[S.term.id].place : S.term.folder;
    $('#termtitle').textContent = `${S.opener === 'herdr' ? 'herdr' : 'felan'} · ~/work/${place}`;
    $('#termstatus').textContent = `~/work/${place} · ${S.term.id ? S.sessions[S.term.id].model : 'claude-opus-5-5'}`;
    put('#termtext', terminalText());
  }
  $('#appname').textContent = S.settings ? 'Felan' : S.term ? { terminal: 'Terminal', iterm: 'iTerm2' }[S.opener] ?? 'WezTerm' : 'Zed';
  $('#settings').classList.toggle('gone', !S.settings);
  put('#settingsbody', settingsView());
  if ($('#cmd') && document.activeElement !== $('#cmd')) $('#cmd').value = S.command;

  $('#banner').classList.toggle('gone', !S.banner);
  $('#menu').classList.toggle('gone', !S.menu);
  if (S.menu) put('#menu', menuView());
  for (const b of document.querySelectorAll('[data-scene]')) b.setAttribute('aria-pressed', b.dataset.scene === S.scene);
  $('#look').textContent = S.look === 'dark' ? 'Light' : 'Dark';
  for (const el of document.querySelectorAll('.desk .cut')) { if (el.scrollWidth > el.clientWidth) el.title = el.textContent; else el.removeAttribute('title'); }
  place();
}

function place() {
  const desk = $('.desk').getBoundingClientRect();
  const item = $('#item').getBoundingClientRect();
  for (const id of ['#panel', '#hud']) {
    const el = $(id);
    const left = Math.max(8, Math.min(item.right - 32 - desk.left, desk.width - el.offsetWidth - 8));
    el.style.left = `${left}px`;
    el.style.setProperty('--ox', `${item.left + item.width / 2 - desk.left - left}px`);
  }
  if (S.menu) {
    const anchor = document.querySelector(`.desk [data-act=menu][data-value="${S.menu}"][aria-haspopup]`)?.getBoundingClientRect();
    if (anchor) {
      const menu = $('#menu');
      const left = S.menu === 'opener' ? anchor.right - menu.offsetWidth : anchor.left;
      menu.style.left = `${Math.max(12, Math.min(left - desk.left, desk.width - menu.offsetWidth - 12))}px`;
      menu.style.top = `${anchor.bottom - desk.top + 6}px`;
    }
  }
}

// ---------- Voice ----------

let script = 0;
const wait = ms => new Promise(done => setTimeout(done, ms));
async function play(steps) {
  const id = ++script;
  for (const step of steps) {
    if (id !== script) return;
    if (typeof step === 'number') await wait(step);
    else { const pending = step(() => id === script); if (pending) await pending; }
    if (id !== script) return;
    render();
  }
}

const phase = (value, patch = {}) => () => { Object.assign(S.voice, patch, { phase: value }); };
const say = (who, text, pace = 190) => async live => {
  const line = { who, text: '' };
  S.voice.captions.push(line);
  if (who === 'action') { line.text = text; $('#said').textContent = text; return; }
  for (const word of text.split(' ')) {
    if (!live()) return;
    line.text += (line.text ? ' ' : '') + word;
    render();
    await wait(pace);
  }
  if (who === 'felan') $('#said').textContent = text;
};
const steerAuth = () => {
  if (!S.sessions.auth) return;
  S.sessions.auth.log.push({ me: 'Have it check Safari too.', voice: true });
  S.sessions.auth.now = 'Running the Firefox suite, Safari is next';
};
const answerBilling = text => {
  const s = S.sessions.billing;
  if (s.state !== 'waiting') return;
  Object.assign(s, { state: 'running', since: '1s', now: 'Updating the migration plan' });
  s.log.push({ it: QUESTION.text }, { me: text });
};

function resetVoice() {
  script++;
  S.voice = { phase: 'off', mode: 'idle', muted: false, problem: '', focus: 'auth', captions: [], linger: false };
}

const reply = [
  phase('thinking'), 500, () => steerAuth(), say('action', 'Added to Fix token refresh race'), 500,
  phase('speaking'), say('felan', "On it. Safari runs right after Firefox, and I'll tell you when both finish.", 210), 900,
];
const finish = keep => [phase('off', { mode: 'idle', linger: true }), ...(keep ? [] : [4000, () => { S.voice.captions = []; S.voice.linger = false; }])];

function pushToTalk(keep) {
  resetVoice();
  S.voice.focus = 'auth';
  return play([phase('connecting', { mode: 'push-to-talk' }), 450, phase('listening'), 350, say('user', 'Have the auth session check Safari too.'), 350, ...reply, ...finish(keep)]);
}

function startCall() {
  resetVoice();
  const begin = [phase('connecting', { mode: 'call' }), 600, phase('listening'), 600];
  const waiting = S.sessions.billing?.state === 'waiting';
  if (waiting) S.voice.focus = 'billing';
  if (!list().length) return play([...begin, say('user', 'What can you do?', 230), 400, phase('speaking'), say('felan', 'I can start a session for you. Tell me the folder and the task.', 200), 500, phase('listening')]);
  return play(waiting ? [
    ...begin, say('user', 'What needs me?', 230), 400,
    phase('speaking'), say('felan', 'One thing. Billing asks whether to keep the old webhook endpoint while clients migrate.', 200), 500,
    phase('listening'), 900, say('user', 'Keep it for thirty days.', 220), 400,
    phase('speaking'), say('felan', 'Keep it for 30 days. Should I send that?', 200), 400,
    phase('listening'), 700, say('user', 'Yes.', 220), 500,
    () => answerBilling('Keep it for 30 days'), say('action', 'Answered Billing webhook migration'), 400,
    phase('speaking'), say('felan', 'Done. Billing is running again.', 220), 500, phase('listening'),
  ] : [
    ...begin, say('user', 'How is auth going?', 230), 400,
    phase('speaking'), say('felan', 'The fix is in. Firefox tests are running, and nothing has failed so far.', 200), 500, phase('listening'),
  ]);
}
function endCall() { resetVoice(); render(); }

// Same gesture as the voice engine: hold 250 ms to talk, two taps within 400 ms for a call.
let held = 0, lastTap = -Infinity, holdTimer;
addEventListener('keydown', event => {
  if (event.code !== 'AltRight' || event.repeat || S.daemon !== 'ready' || S.sessions.auth === undefined) return;
  event.preventDefault();
  held = performance.now();
  if (S.voice.mode === 'call') return;
  holdTimer = setTimeout(() => {
    resetVoice();
    S.voice.focus = 'auth';
    S.banner = false;
    play([phase('connecting', { mode: 'push-to-talk' }), 250, phase('listening'), 300, say('user', 'Have the auth session check Safari too.')]);
  }, 250);
});
addEventListener('keyup', event => {
  if (event.code !== 'AltRight' || !held) return;
  const now = performance.now();
  clearTimeout(holdTimer);
  if (now - held < 250) {
    if (now - lastTap < 400) { lastTap = -Infinity; S.banner = false; if (S.voice.mode === 'call') endCall(); else startCall(); }
    else lastTap = now;
  } else if (S.voice.mode === 'push-to-talk') {
    const heard = S.voice.captions.at(-1);
    if (!heard) endCall();
    else { heard.text = 'Have the auth session check Safari too.'; play([300, ...reply, ...finish(false)]); }
  }
  held = 0;
});

// Bars follow a speech-like level. A muted or connecting call stays flat.
let level = 0;
function frame(time) {
  const v = S.voice;
  const talking = v.phase === 'speaking' || (v.phase === 'listening' && !v.muted);
  const loud = v.phase === 'speaking' ? .95 : v.captions.at(-1)?.who === 'user' ? .85 : .25;
  const target = talking ? loud * (.45 + .55 * Math.abs(Math.sin(time / 310) * Math.sin(time / 127 + 1))) : 0;
  level += (target - level) * .2;
  for (const w of document.querySelectorAll('.desk .wave')) {
    const bars = w.children;
    for (let i = 0; i < bars.length; i++) {
      const shape = 1 - Math.abs(i - (bars.length - 1) / 2) / bars.length;
      bars[i].style.transform = `scaleY(${Math.max(.18, Math.min(1, level * shape * (1 + .45 * Math.sin(time / 90 + i * 1.9)))).toFixed(3)})`;
    }
  }
  if (calm) setTimeout(() => requestAnimationFrame(frame), 1000); else requestAnimationFrame(frame);
}

// ---------- Actions ----------

function openSession(id) {
  Object.assign(S, { open: false, menu: '', banner: false, fail: '', term: { id } });
}

const actions = {
  toggle() { S.open = !S.open; S.banner = false; },
  open() { openSession(S.voice.focus); if (!inVoice()) resetVoice(); },
  session(id) { openSession(id); },
  'new-in'(folder) { Object.assign(S, { open: false, term: { folder } }); },
  clear() { S.q = ''; S.pick = 0; },
  all() { S.all = !S.all; },
  limit(name) { S.limit = S.limit === name ? '' : name; },
  menu(kind) { S.menu = S.menu === kind ? '' : kind; },
  opener(key) { S.opener = key; },
  pref(key) { S.prefs[key] = !S.prefs[key]; },
  settings() { Object.assign(S, { settings: true, open: false }); },
  'close-settings'() { S.settings = false; },
  'close-term'() { S.term = null; },
  'dismiss-fail'() { S.fail = ''; },
  mute() { S.voice.muted = !S.voice.muted; },
  call() { startCall(); },
  end() { endCall(); },
  dismiss() { resetVoice(); },
  'fix-mic'() { resetVoice(); },
  grant(what) { S.setup[what] = true; },
  'setup-done'() { S.view = 'home'; },
  'restart-daemon'() { resetVoice(); S.daemon = 'starting'; setTimeout(() => { S.daemon = 'ready'; render(); }, 1100); },
  'stop-daemon'() { resetVoice(); S.daemon = 'stopping'; setTimeout(() => { if (S.daemon === 'stopping') { S.daemon = 'stopped'; render(); } }, 1800); },
  start() { if (S.daemon !== 'stopped') return; S.daemon = 'starting'; setTimeout(() => { S.daemon = 'ready'; S.view = 'home'; render(); }, 1100); },
  banner() { openSession('billing'); },
  look() { S.look = S.look === 'dark' ? 'light' : 'dark'; },
};

const focusables = root => [...root.querySelectorAll('button:not([tabindex="-1"]), input')].filter(el => el.offsetParent);
const menuButton = kind => document.querySelector(`.desk [data-act=menu][data-value="${kind}"][aria-haspopup]`);

document.addEventListener('click', event => {
  const target = event.target.closest('[data-act]');
  const scene = event.target.closest('[data-scene]');
  if (scene) { show(scene.dataset.scene); return; }
  const byKeyboard = event.detail === 0;
  const wasMenu = S.menu;
  const wasOpen = S.open;
  if (target?.getAttribute('aria-disabled') === 'true') return;
  if (target) actions[target.dataset.act]?.(target.dataset.value);
  if (wasMenu && S.menu === wasMenu) S.menu = '';
  if (!target && S.open && event.target.closest('.desk') && !event.target.closest('.panel, .menu, .hud')) S.open = false;
  render();
  if (S.menu && !wasMenu) (byKeyboard ? $('#menu button') : $('#menu')).focus();
  else if (wasMenu && !S.menu) menuButton(wasMenu)?.focus();
  // Opening the panel puts the cursor in search, so typing filters right away.
  else if (S.open && !wasOpen) (!$('#searchbox').hidden ? $('#q') : byKeyboard ? focusables($('#panel'))[0] : $('#panel'))?.focus();
  else if (target?.dataset.act === 'clear') $('#q').focus();
});

addEventListener('keydown', event => {
  const { key } = event;
  if (key === 'Escape') {
    if (S.menu) { const kind = S.menu; S.menu = ''; render(); menuButton(kind)?.focus(); }
    else if (S.open) { S.open = false; render(); $('#item').focus(); }
    return;
  }
  if (event.metaKey && S.open && S.view === 'home' && (key === 'n' || key === ',')) {
    event.preventDefault();
    if (key === 'n' && list().length) S.menu = 'new'; else if (key === ',') actions.settings();
    render();
    if (S.menu) $('#menu button').focus();
    return;
  }
  const at = document.activeElement;
  if (!S.menu || !$('#menu').contains(at)) return;
  if (key === 'Tab') { const kind = S.menu; S.menu = ''; render(); menuButton(kind)?.focus(); return; }
  const items = [...$('#menu').querySelectorAll('button')];
  const i = items.indexOf(at);
  const next = { ArrowDown: Math.min(items.length - 1, i + 1), ArrowUp: i < 0 ? items.length - 1 : Math.max(0, i - 1), Home: 0, End: items.length - 1 }[key]
    ?? (/^[a-z~]$/i.test(key) && !event.metaKey && !event.ctrlKey ? items.findIndex((b, n) => n > i && b.textContent.trim().toLowerCase().startsWith(key.toLowerCase())) : -1);
  if (next < 0) return;
  event.preventDefault();
  items[next].focus();
});

// The search field keeps focus. Arrows move the highlighted session and Return opens it, as in Spotlight.
$('#q').addEventListener('input', event => { S.q = event.target.value; S.pick = 0; render(); });
$('#q').addEventListener('keydown', event => {
  const found = results();
  if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
    event.preventDefault();
    S.pick = Math.max(0, Math.min(found.length - 1, S.pick + (event.key === 'ArrowDown' ? 1 : -1)));
    render();
    $(`#opt-${found[S.pick]?.[0]}`)?.scrollIntoView({ block: 'nearest' });
  } else if (event.key === 'Enter' && !event.isComposing && found[S.pick]) {
    event.preventDefault();
    openSession(found[S.pick][0]);
    render();
  } else if (event.key === 'Escape' && S.q) {
    event.stopPropagation();
    S.q = '';
    S.pick = 0;
    render();
  }
});
addEventListener('input', event => { if (event.target.id === 'cmd') S.command = event.target.value; });
addEventListener('resize', () => { frozen = 0; render(); });

const scenes = {
  panel() { S.open = true; },
  notify() { S.open = false; setTimeout(() => { if (S.scene === 'notify') { S.banner = true; render(); } }, 350); },
  hold() { S.open = false; pushToTalk(true); },
  call() { S.open = false; startCall(); },
  setup() { S.open = true; S.view = 'setup'; S.setup = { mic: false, key: false }; },
  settings() { S.open = false; S.settings = true; },
  empty() { S.open = true; S.sessions = {}; },
  limit() { S.open = true; S.limit = 'Claude'; },
  mic() { S.open = false; S.voice.problem = 'mic'; },
  dropped() { S.open = false; S.voice.problem = 'dropped'; },
  fail() { S.open = true; S.fail = 'billing'; },
  stopped() { S.open = true; S.daemon = 'stopped'; },
};
function show(name) {
  Object.assign(S, {
    scene: name, daemon: 'ready', view: 'home', q: '', pick: 0, limit: '', all: false, menu: '', banner: false, fail: '', term: null, settings: false,
    opener: 'herdr', command: 'wezterm start --cwd {folder} -- {felan}', prefs: { login: true, notify: true }, sessions: freshSessions(),
  });
  lastScreen = '';
  frozen = 0;
  resetVoice();
  scenes[name]();
  history.replaceState(null, '', `#scene-${name}`);
  scrollTo({ top: 0 });
  render();
}

// ---------- Editor backdrop ----------

const source = `import { oauth } from './client';
import { tokens, type Token } from './store';

const EARLY_MS = 30_000;

/** One refresh per user at a time. Later callers wait for the first. */
const inFlight = new Map<string, Promise<Token>>();

export async function freshToken(userId: string): Promise<Token> {
  const current = await tokens.get(userId);
  if (current.expiresAt - EARLY_MS > Date.now()) return current;

  const pending = inFlight.get(userId);
  if (pending) return pending;

  const refresh = oauth
    .refresh(current.refreshToken)
    .then(next => tokens.put(userId, next))
    .finally(() => inFlight.delete(userId));

  inFlight.set(userId, refresh);
  return refresh;
}

/** Signs the user out everywhere, including a refresh that is still running. */
export async function revoke(userId: string): Promise<void> {
  await inFlight.get(userId)?.catch(() => undefined);
  const current = await tokens.get(userId);
  await oauth.revoke(current.refreshToken);
  await tokens.delete(userId);
}

export function isExpired(token: Token, now = Date.now()): boolean {
  return token.expiresAt <= now;
}`;
const paint = line => esc(line).replace(/(\/\*\*.*\*\/)|('[^']*')|\b(import|from|type|const|export|async|function|await|return|if|new|void|undefined)\b|\b(\d[\d_]*)\b|\b([A-Z][a-z]\w*)\b|\b([a-z]\w*)(?=\()/g,
  (m, c, s, k, n, t, f) => `<span class="${c ? 'c' : s ? 's' : k ? 'k' : n ? 'n' : t ? 't' : 'f'}">${m}</span>`);
$('#code').innerHTML = source.split('\n').map((line, i) => `<span class="ln ${i === 18 ? 'cur' : ''}">${paint(line)}${i === 18 ? '<span class="caret"></span>' : ''}</span>`).join('');

// ---------- Icon sheet ----------

$('#icons').innerHTML = [
  ['Idle or running', 'Template image, so macOS picks black or white. No animation while runs work.', '', mark(16)],
  ['Needs you', 'The orbit dot turns orange and the number says how many sessions wait.', '', `${mark(16, 'attn')}<span class="num">2</span>`],
  ['Voice on', "A green pill while you hold the key or a call is open. The bars follow your voice and Felan's.", 'live', `${mark(15)}<span style="font-size:12px;display:flex"><span class="wave">${[.45, .9, .6, .35].map(h => `<b style="transform:scaleY(${h})"></b>`).join('')}</span></span>`],
  ['Daemon stopped', 'Dimmed. Clicking offers to start it.', 'off', mark(16)],
].map(([name, text, kind, inner]) => `<figure><div class="swatch">${['d', 'l'].map(look => `<div class="${look}"><span class="status-item ${kind}">${inner}</span></div>`).join('')}</div><figcaption><b>${name}</b>${text}</figcaption></figure>`).join('');

if (matchMedia('(prefers-color-scheme: light)').matches) S.look = 'light';
const first = location.hash.replace('#scene-', '');
show(first in scenes ? first : 'panel');
requestAnimationFrame(frame);
