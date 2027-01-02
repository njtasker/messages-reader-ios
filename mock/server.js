'use strict';
/*
 * A pretend computer for the app to connect to: the same addresses as the real one, with made-up people, and nothing it's
 * asked to send goes anywhere. The code to connect is always 1234 5678.
 *   node mock/server.js [port] [folder]
 */
const http = require('http'), fs = require('fs'), path = require('path'), os = require('os'), crypto = require('crypto');
const F = require('../core/lib/format.js'), Reads = require('../core/lib/reads.js'), { make, iso, pad } = require('./data.js');
const PORT = +(process.argv[2] || 8799), ROOT = process.argv[3] || fs.mkdtempSync(path.join(os.tmpdir(), 'messages-mock-'));
make(ROOT, { stars: 1 });
const DRAFT = { p: path.join(ROOT, 'data/Drafts/Maya Lindqvist.md') }; DRAFT.t = fs.readFileSync(DRAFT.p, 'utf8');
const KEY = 'test-key', asks = new Map(), log = [];
let can = ['small', 'end', 'shots', 'claude', 'look', 'remind', 'effort', 'later', 'amend', 'me', 'reads', 'mute', 'unsend', 'still', 'laterpics', 'files', 'draftpics']; const got = [];
let send = { imessage: true, sms: true, discord: true, instagram: true, pictures: true, igpictures: true, obgroups: true }, waiters = [], pictures = new Map(), answer = 'sent', health = [], replies = true, off = false;
const TYPES = { '.md': 'text/markdown; charset=utf-8', '.png': 'image/png', '.jpg': 'image/jpeg', '.gif': 'image/gif', '.mp4': 'video/mp4', '.caf': 'audio/x-caf', '.ogg': 'audio/ogg', '.json': 'application/json' };

const prefs = () => JSON.parse(fs.readFileSync(path.join(ROOT, 'prefs.json'), 'utf8'));
const savePrefs = (p) => { fs.writeFileSync(path.join(ROOT, 'prefs.json'), JSON.stringify(p)); changed(); };
const changed = () => { const w = waiters; waiters = []; w.forEach((f) => f()); };
function list() {
  const out = [], walk = (d, p) => { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const f = path.join(d, e.name); if (e.isDirectory()) walk(f, p + e.name + '/'); else { const s = fs.statSync(f); out.push({ p: p + e.name, s: s.size, t: Math.floor(s.mtimeMs) }); } } };
  walk(path.join(ROOT, 'data'), 'data/');
  const pr = fs.readFileSync(path.join(ROOT, 'prefs.json')); out.push({ p: 'data/prefs.json', s: pr.length, t: parseInt(crypto.createHash('md5').update(pr).digest('hex').slice(0, 7), 16) });
  out.sort((a, b) => (a.p < b.p ? -1 : 1));
  return { rev: crypto.createHash('md5').update(out.map((e) => e.p + e.s + e.t).join('\n')).digest('base64').slice(0, 14) + '+/', files: out };      // (the real one's can have these in them)
}
let polls = 0;
const convPath = (f) => path.join(ROOT, 'data', 'Conversations', path.basename(f));
function change(file, fn) { const p = convPath(file), c = F.parse(fs.readFileSync(p, 'utf8'), { myName: 'Sam' }); fn(c); fs.writeFileSync(p, F.serialize(c, { myName: 'Sam' })); changed(); }
const nowMsg = (o) => { const d = new Date(); return F.newMessage(Object.assign({ date: iso(d), time: pad(d.getHours()) + ':' + pad(d.getMinutes()) }, o)); };
const PLAT = { imessage: 'iMessage', sms: 'SMS', discord: 'Discord', instagram: 'Instagram' };
const pick = (c, to) => { const l = c.messages.filter((m) => m.date === to.date && m.time === to.time && m.sender === to.sender && m.text.slice(0, 200) === to.text); return l[to.nth || 0] || l[0]; };
function incoming(file, text, n) {
  const p = prefs();
  change(file, (c) => { c.messages.push(nowMsg({ sender: F.convType(c.meta) === 'group' ? F.participants(c.meta)[0] : F.contactLabel(c.meta), text })); p.unread[file] = Reads.add(c.messages, F.defaultService(c.meta), p.unread[file], [c.messages.length - 1]); });
  savePrefs(p);
}
/** What a photo's hidden details would give away: the camera, the day, the place. */
function tells(b) {
  if (b.includes('-36.8485')) return ['place'];
  const at = b.indexOf('Exif\0\0'); if (at < 0) return []; const t = b.subarray(at + 6), le = t[0] === 0x49, u16 = (o) => (le ? t.readUInt16LE(o) : t.readUInt16BE(o)), u32 = (o) => (le ? t.readUInt32LE(o) : t.readUInt32BE(o)), out = [], SAY = { 0x010f: 'camera', 0x0110: 'camera', 0x0132: 'day', 0x9003: 'day', 0x8825: 'place' };
  const ifd = (o) => { for (let i = 0; i < u16(o); i++) { const e = o + 2 + i * 12, tag = u16(e); if (SAY[tag]) out.push(SAY[tag]); if (tag === 0x8769) ifd(u32(e + 8)); } }; try { ifd(u32(4)); } catch (_) { out.push('unreadable'); } return out;
}
/** What you've written about yourself: a file like a conversation's, without messages. */
function changeMe(b) {
  const p = path.join(ROOT, 'data', 'Me.md'), c = F.parse(fs.readFileSync(p, 'utf8'), {}), same = (e) => (e.date || '') === b.was.date && e.title === b.was.title && e.text === b.was.text;
  if (b.about) { for (const k of Object.keys(b.about)) if (k !== 'was') c.meta[k] = b.about[k]; }
  else { let g = c.notes.find((x) => x.name === (b.was ? b.was.group : b.group)); if (!g) c.notes.push(g = F.newNoteGroup(b.group)); const i = b.was ? g.entries.findIndex(same) : g.entries.length, n = b.remove ? [] : [F.newNote({ date: b.date || null, time: b.time || null, title: b.title || '', text: b.text })]; g.entries.splice(i, b.was ? 1 : 0, ...n); }
  const put = (k) => { const v = String(c.meta[k] || ''); return v.includes('\n') ? k + ': |\n' + v.split('\n').map((l) => '  ' + l).join('\n') : k + ': ' + v; };
  fs.writeFileSync(p, ['---', ...Object.keys(c.meta).filter((k) => typeof c.meta[k] === 'string').map(put), '---', '', '# Me (Sam)', '', ...F.notesBlocks(c.notes)].join('\n') + '\n'); changed();
}
function act(b) {
  if (b.file === 'Me.md') return changeMe(b);
  if (b.kind === 'amend') { change(b.file, (c) => { const m = pick(c, b.to), d = new Date(), t = pad(d.getHours()) + ':' + pad(d.getMinutes()); if (!m) return; if (b.gone) { if (b.app === 'imessage') m.unsent = true; else m.deleted = true; } else { m.history = (m.history || []).concat({ when: m.editedAt || m.time, text: m.text }); m.text = b.text; m.edited = true; m.editedAt = t; } }); return; }
  if (b.kind === 'send') {
    // (a draft's pictures are lines at the start of its message: the computer sends them)
    const own = b.md ? require('../core/lib/drafts.js').filesOf(b.text) : { files: [], text: b.text };
    change(b.file, (c) => { const m = nowMsg({ sender: 'Me', text: own.text, service: PLAT[b.app] }); for (const x of own.files) m.attachments.push({ kind: 'photo', desc: '', file: x.path }); for (const [k, x] of (b.pics ? pictures.get(b.id) || [] : []).entries()) { const rel = 'Attachments/' + b.file.replace(/\.md$/, '') + '/sent ' + b.id.slice(0, 6) + ' ' + (k + 1) + (x.ext || (x[0] === 0xFF ? '.jpg' : x[0] === 0x47 ? '.gif' : '.png')), to = path.join(ROOT, 'data', rel); fs.mkdirSync(path.dirname(to), { recursive: true }); fs.writeFileSync(to, x); m.attachments.push(x.ext ? { kind: /mp4|mov/.test(x.ext) ? 'video' : 'document', desc: (b.names || [])[k] || '', file: rel } : { kind: 'photo', desc: '', file: rel }); } if (b.reply) { const o = pick(c, b.reply); if (o) m.replyTo = o.uid; } c.messages.push(m); });
    // like Messages: a draft whose last message has gone is put away
    const dp = path.join(ROOT, 'data', 'Drafts', path.basename(b.file));
    if (fs.existsSync(dp)) { const v = require('../core/lib/drafts.js').parse(fs.readFileSync(dp, 'utf8')).versions.pop(), l = v && v.messages[v.messages.length - 1]; if (l && l.trim() === b.text.trim()) setTimeout(() => { try { fs.unlinkSync(dp); changed(); } catch (_) { /* gone */ } }, 3000); }
    if (replies) setTimeout(() => incoming(b.file, 'Got it! (This is a pretend reply.)'), 2500);
  } else if (b.kind === 'react') change(b.file, (c) => { const m = pick(c, b.to); if (!m) return; m.reactions = m.reactions.filter((r) => !(r.by === 'Me' && (b.app !== 'discord' || r.emoji === b.emoji))); if (b.on) m.reactions.push({ emoji: b.emoji, by: 'Me' }); });
  else if (b.kind === 'comment' && b.words) change(b.file, (c) => { const m = pick(c, b.to), w = b.words; if (!m) return; if (w.what === 'summary') { m.summary = { source: 'Sam', edited: false, text: b.text }; return; } const a = m.attachments.find((x) => x.file === w.file); if (a) a[w.what] = Object.assign({ source: 'Sam' }, a[w.what], { edited: true, text: b.text }); });
  else if (b.kind === 'comment' && typeof b.star === 'boolean') change(b.file, (c) => { const m = pick(c, b.to); if (m) m.tags = (m.tags || []).filter((t) => t !== 'starred').concat(b.star ? 'starred' : []); });
  else if (b.kind === 'comment' && b.was) change(b.file, (c) => { const m = pick(c, b.to), i = m ? m.comments.findIndex((x) => x.by === b.was.by && x.at === b.was.at && x.text === b.was.text) : -1; if (i < 0) return; if (b.remove) m.comments.splice(i, 1); else m.comments[i].text = b.text; });
  else if (b.kind === 'comment') change(b.file, (c) => { const m = pick(c, b.to), d = new Date(); if (m) m.comments.push({ by: 'Sam', at: iso(d) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes()), text: b.text, ...(b.also ? { on: b.also.map((p) => ({ date: p.date, time: p.time, by: p.sender, q: p.text.slice(0, 40) })).concat({ here: true }) } : {}) }); });
  else if (b.kind === 'note' && b.about) change(b.file, (c) => { for (const k of ['notes', 'birthday', 'time_zone']) if (k in b.about) c.meta[k] = b.about[k]; if (b.about.online) { c.meta.online_only = b.about.online.on; if (b.about.online.on || b.about.online.timer) c.meta.reply_within = b.about.online.within; if ('close' in b.about.online) c.meta.close = b.about.online.close; if ('timer' in b.about.online) c.meta.response_time = b.about.online.timer; } });
  else if (b.kind === 'note' && b.was) change(b.file, (c) => {
    const g = c.notes.find((x) => x.name === b.was.group), i = g ? g.entries.findIndex((e) => (e.date || '') === b.was.date && e.title === b.was.title && e.text === b.was.text) : -1; if (i < 0) return;
    if (b.remove) g.entries.splice(i, 1); else g.entries[i] = F.newNote({ date: b.date || null, time: b.time || null, title: b.title || '', text: b.text });
  });
  else if (b.kind === 'note') change(b.file, (c) => { let g = c.notes.find((x) => x.name === b.group); if (!g) c.notes.push(g = F.newNoteGroup(b.group)); g.entries.push(F.newNote({ date: b.date || null, title: b.title || '', text: b.text })); });
  else if (b.kind === 'draft' && b.messages && b.messages.length) {
    const p = path.join(ROOT, 'data', 'Drafts', path.basename(b.file)), Drafts = require('../core/lib/drafts.js'), Markup = require('../core/lib/markup.js'), d = fs.existsSync(p) ? Drafts.parse(fs.readFileSync(p, 'utf8')) : { meta: { markup: 'messages', platform: 'Discord' }, versions: [], ideas: [], comments: [] }, t = new Date();
    Drafts.remake(d, { n: d.versions.length + 1, date: iso(t), time: pad(t.getHours()) + ':' + pad(t.getMinutes()), author: b.by || 'You', note: '', messages: b.messages.filter((x) => x.trim()).map((x) => (b.md ? x : Markup.escape(x))), replies: b.replies }, b.from || 0, b.used, b.aside);
    fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, Drafts.serialize(d, path.basename(b.file, '.md'))); changed();
  } else if (b.kind === 'draft' && b.react) {
    const p = path.join(ROOT, 'data', 'Drafts', path.basename(b.file)), Drafts = require('../core/lib/drafts.js'), d = Drafts.parse(fs.readFileSync(p, 'utf8')), t = new Date(), v = JSON.parse(JSON.stringify(d.versions[d.versions.length - 1]));
    const c = F.parse(fs.readFileSync(convPath(b.file), 'utf8'), { myName: 'Sam' }), m = pick(c, b.react.to), ref = Drafts.refOf(c.messages, m, (x) => x.text);
    v.n++; v.date = iso(t); v.time = pad(t.getHours()) + ':' + pad(t.getMinutes()); v.author = 'You'; v.note = ''; v.reacts = (v.reacts || []).filter((r) => r.emoji !== b.react.emoji || r.ref !== ref); if (b.react.on) v.reacts.push({ emoji: b.react.emoji, ref }); d.versions.push(v);
    fs.writeFileSync(p, Drafts.serialize(d, path.basename(b.file, '.md'))); changed();
  } else if (b.kind === 'draft' && (b.resolve || b.discard)) {
    const p = path.join(ROOT, 'data', 'Drafts', path.basename(b.file)), Drafts = require('../core/lib/drafts.js'), d = Drafts.parse(fs.readFileSync(p, 'utf8'));
    if (b.discard) fs.rmSync(p); else { Drafts.commentResolve(d, b.resolve.id, b.resolve.on, Drafts.lastN(d)); fs.writeFileSync(p, Drafts.serialize(d, path.basename(b.file, '.md'))); } changed();
  } else if (b.kind === 'draft' && b.idea) {
    const p = path.join(ROOT, 'data', 'Drafts', path.basename(b.file)), Drafts = require('../core/lib/drafts.js'), d = fs.existsSync(p) ? Drafts.parse(fs.readFileSync(p, 'utf8')) : { meta: { markup: 'messages', platform: 'Discord' }, versions: [], ideas: [], comments: [] }, t = new Date();
    if (b.idea.done != null) d.ideas = d.ideas.filter((x) => x.id !== b.idea.done); else if (!d.ideas.some((x) => x.text === b.idea.text)) d.ideas.push({ id: Drafts.nextId(d.ideas), date: iso(t), time: pad(t.getHours()) + ':' + pad(t.getMinutes()), author: 'You', text: b.idea.text, reply: null, instead: null });
    fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, Drafts.serialize(d, path.basename(b.file, '.md'))); changed();
  } else if (b.kind === 'draft' && b.text) {
    const p = path.join(ROOT, 'data', 'Drafts', path.basename(b.file)), Drafts = require('../core/lib/drafts.js'), d = Drafts.parse(fs.readFileSync(p, 'utf8')), t = new Date();
    d.comments.push({ id: Drafts.nextId(d.comments), date: iso(t), time: pad(t.getHours()) + ':' + pad(t.getMinutes()), author: 'You', on: b.on || null, replyTo: b.replyTo || null, resolved: false, text: b.text }); fs.writeFileSync(p, Drafts.serialize(d, path.basename(b.file, '.md'))); changed();
  }
}

let faces = 0; const notes = [];
/* Claude, as Messages Phone has it answer (phone/source/Claude.cs): bit by bit, then kept in data/Claude */
let claude = 'ok'; const talks = new Map(), nap = (ms) => new Promise((f) => setTimeout(f, ms));
const ANSWERS = [
  [/about me/i, 'Good to know, and good luck with the packing.\n\n```me\nSam is moving to Nelson in February.\n```'],
  [/check this before/i, 'It reads warm to me, and it sounds like you. One small thing: “finally” could land as if you’d been waiting on her.\n\n```draft\n> aw i’m so glad 💛 can’t wait to hear all of it\n```'],
  [/waiting/i, '**Jonas** has waited longest: he asked whether you’d finished the level (yesterday).\n\n**Lena** wanted to know which weekend suits, but she’s in no hurry.'],
  [/draft|reply|say next|yes to/i, 'Keeping it light, and saying yes to Saturday:\n\n```draft\n> yes!! saturday works 🎉\n\n> want me to bring the good speakers?\n```\nShe asked about the speakers twice, on the 12th and again yesterday.\n\n```note\nHas a new flat and wants to have people over in January.\n```'],
  [/short/i, 'Shorter:\n\n```draft\n> yes!! saturday works *for sure* 🎉\n```'],
];
function claudeAsk(b) {
  if (b.stop) { const x = talks.get(b.stop); if (x && x.state === 'going') { x.state = 'stopped'; x.ver++; } return { ok: true }; }
  if (b.clear) { const f = path.join(ROOT, 'data', 'Claude', path.basename(b.clear)); if (fs.existsSync(f)) { fs.mkdirSync(path.join(ROOT, 'data/Claude/Old'), { recursive: true }); fs.renameSync(f, path.join(ROOT, 'data/Claude/Old', Date.now() + '.md')); } changed(); return { ok: true }; }
  let x = talks.get(b.id); if (x) return x.now();
  if (claude !== 'ok') return { state: 'failed', why: 'Claude isn’t signed in on your computer. Right-click Messages by its clock, choose “iPhone and computers…”, and there’s a button for it.' };
  x = { state: 'going', why: '', doing: '', a: '', ver: 0, turn: 0, now(turn, have) { const from = turn === x.turn && have <= x.a.length ? have : 0; return { state: x.state, why: x.why, doing: x.doing, ver: x.ver, turn: x.turn, from, add: x.a.slice(from), can: claude }; } }; talks.set(b.id, x);
  (async () => {
    const tell = (o) => { if (x.state !== 'going') return false; Object.assign(x, o); x.ver++; return true; }; await nap(900);
    if (/limit/.test(b.text) && !/slowly/.test(b.text)) return tell({ state: 'failed', why: 'You’ve reached your Claude plan’s limit for now.' });
    if (/exam|slowly/i.test(b.text)) { tell({ doing: 'Searching for “exam”' }); await nap(/slowly/i.test(b.text) ? 60000 : 7000); }
    const a = (ANSWERS.find((y) => y[0].test(b.text)) || [0, 'Mostly the move: she got the keys on the **12th** and has been painting since.\n\n- The housewarming is *Saturday*\n- Her brother visits in January'])[1];
    for (const w of a.match(/[\s\S]{1,9}/g)) { if (!tell({ a: x.a + w, doing: '' })) return; await nap(45); }
    const d = new Date(), at = iso(d) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes()), f = path.join(ROOT, 'data', 'Claude', path.basename(b.file)); fs.mkdirSync(path.dirname(f), { recursive: true });
    fs.appendFileSync(f, '\n\n## Sam · ' + at + '\n' + (b.about ? b.about.split('\n').map((l) => '> ' + l).join('\n') + '\n\n' : '') + b.text + '\n\n## Claude · ' + at + '\n' + a + '\n'); tell({ state: 'done' }); changed();
  })();
  return x.now();
}
async function claudeHow(s, r) {
  const x = talks.get(s.get('id')); if (!x) return { state: 'gone', why: 'The computer was restarted before Claude had answered.' };
  const t0 = Date.now(); while (x.state === 'going' && x.ver === +s.get('ver') && Date.now() - t0 < +s.get('wait') * 1000 && !r.destroyed) await nap(100);
  return x.now(+s.get('turn'), +s.get('have'));
}
const talk = (first) => (q, r) => {
  const isDown = () => off === true || off === (first ? 'one' : 'two'), down = isDown();
  const u = new URL(q.url, 'http://x'), p = decodeURIComponent(u.pathname);
  const json = (o, s, h) => { r.writeHead(s || 200, Object.assign({ 'Content-Type': 'application/json' }, h)); r.end(JSON.stringify(o)); };
  const chunks = []; q.on('data', (d) => { chunks.push(d); }); q.on('end', async () => {
    const raw = Buffer.concat(chunks), body = /^image\//.test(q.headers['content-type'] || '') ? '' : raw.toString();
    let b = {}; try { b = JSON.parse(body || '{}'); } catch (_) { /* not JSON */ }
    if (p === '/test/set') { if (b.answer) answer = b.answer; if ('replies' in b) replies = b.replies; if (b.can) can = b.can; if ('claude' in b) { claude = b.claude; changed(); } if (b.send) { send = b.send; changed(); } if ('health' in b) { health = b.health; changed(); } if ('down' in b) { off = b.down; changed(); } return json({ ok: true }); }
    if (p === '/test/prefs') { if (q.method === 'POST') savePrefs(Object.assign(prefs(), b)); return json(prefs()); }
    if (p === '/test/draft') { fs.writeFileSync(DRAFT.p, DRAFT.t); changed(); return json({ ok: true }); }      // as it was at the start
    if (p === '/test/act') { act(b); return json({ ok: true }); }      // as if asked from another device
    if (p === '/test/incoming') { incoming(b.file, b.text); return json({ ok: true }); }
    if (p === '/test/big') { require('./big.js')(ROOT); changed(); return json({ ok: true }); }
    if (p === '/test/page') { r.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); return r.end('<title>A page to share</title><h1>A page to share</h1>'); }
    if (p === '/test/note') { console.log('NOTE', new Date().toISOString().slice(11, 21), 'load ' + require('os').loadavg()[0].toFixed(0), b.t); notes.push(b.t); return json({}); }
    if (p === '/test/notes') return json(notes);
    if (p === '/test/face') {      // a simulated face: enrolled, recognised (again and again for a while, as a slow Mac asks late), or not
      const { spawnSync, spawn } = require('child_process'); clearInterval(faces); if (b.do === 'stop') return json({});
      if (b.for) { const till = Date.now() + b.for * 1000; faces = setInterval(() => { if (Date.now() > till) return clearInterval(faces); spawn('xcrun', ['simctl', 'spawn', process.env.DEVICE || 'booted', 'notifyutil', '-p', 'com.apple.BiometricKit_Sim.pearl.' + b.do], { stdio: 'ignore' }).on('error', () => {}); }, 2000); return json({}); }
      const go = (...a) => { const x = spawnSync('xcrun', ['simctl', 'spawn', process.env.DEVICE || 'booted', 'notifyutil', ...a]); return String(x.stderr || x.error || ''); };
      const say = (...a) => String(spawnSync('xcrun', a, { encoding: 'utf8' }).stdout || '');
      if (b.do === 'enroll') setTimeout(() => console.log('FACE', say('simctl', 'spawn', process.env.DEVICE || 'booted', 'notifyutil', '-g', 'com.apple.BiometricKit.enrollmentChanged').trim(), '|', say('simctl', 'help').split('\n').filter((x) => /bio|face|auth|enrol/i.test(x)).join(';')), 1500);
      return json({ said: b.do === 'enroll' ? go('-s', 'com.apple.BiometricKit.enrollmentChanged', '1') + go('-p', 'com.apple.BiometricKit.enrollmentChanged') : go('-p', 'com.apple.BiometricKit_Sim.pearl.' + b.do) });
    }
    if (p === '/test/got') return json(b.clear ? got.splice(0) : got);
    if (p === '/test/polls') return json({ n: polls });
    if (p === '/test/log') return json(log);
    if (down) { q.socket.destroy(); return; }
    if (q.method === 'POST' && (!(p === '/api/picture' && q.headers['x-file']) && !/^(application\/json|image\/(jpeg|png|gif))/.test(q.headers['content-type'] || '') || (!q.headers.origin && q.headers['x-messages'] !== '1'))) return json({ error: 'Not allowed' }, 403);
    if (p === '/api/pair') return String(b.code).replace(/\D/g, '') === '12345678' ? json({ ok: true }, 200, { 'Set-Cookie': 'mp_key=' + KEY + '; Path=/; Max-Age=34560000; HttpOnly; SameSite=Strict' }) : json({ error: 'That’s not the code.' }, 403);
    if (p === '/api/picture' && q.headers.authorization === 'Bearer ' + KEY) { log.push({ p, b: { id: q.headers['x-id'], n: +q.headers['x-n'], type: q.headers['content-type'], size: raw.length, tells: tells(raw), name: decodeURIComponent(q.headers['x-file'] || '') } }); if (q.headers['x-file']) raw.ext = '.' + decodeURIComponent(q.headers['x-file']).split('.').pop().toLowerCase(); if (!pictures.has(q.headers['x-id'])) pictures.set(q.headers['x-id'], []); pictures.get(q.headers['x-id'])[+q.headers['x-n'] - 1] = raw; return json({ ok: true }); }
    if (p === '/api/shot' && q.headers.authorization === 'Bearer ' + KEY) { log.push({ p, b: { to: decodeURIComponent(q.headers['x-to'] || ''), id: q.headers['x-id'], n: +q.headers['x-n'], at: q.headers['x-at'], type: q.headers['content-type'], size: +q.headers['content-length'] } }); return json({ ok: true }); }
    if (q.headers.authorization !== 'Bearer ' + KEY && !(q.headers.cookie || '').includes('mp_key=' + KEY)) return json({ error: 'This device isn’t connected' }, 401);
    if (q.method === 'POST') log.push({ p, b, t: Date.now() });
    if (p === '/api/unpair') return json({ ok: true });
    if (p === '/api/me') return json({ push: null, key: '', endpoint: '', problem: '' });
    if (p === '/api/list') {
      polls++;
      const have = u.searchParams.get('have'), wait = Math.min(50, +(u.searchParams.get('wait') || 0)), t0 = Date.now(); let l = list(), w = JSON.stringify([send, claude]);
      while (have && l.rev === have && Date.now() - t0 < wait * 1000 && !r.destroyed && w === JSON.stringify([send, claude])) { await new Promise((f) => { waiters.push(f); setTimeout(f, 1000); }); l = list(); }
      const text = l.files.filter((e) => u.searchParams.get('all') === '1' || /^data\/(Conversations|Drafts|Claude)\/(?!Old\/)|^data\/(Me\.md|prefs\.json)$/.test(e.p));
      return isDown() ? q.socket.destroy() : json({ rev: l.rev, files: have === l.rev ? null : text, can, sync: { at: Date.now() - 60000, ui: '2.87.0', laptop: true, other: true, linked: true, running: true, send, health }, now: Date.now(), version: 'mock', claude });
    }
    if (p === '/api/claude') return json(q.method === 'POST' ? claudeAsk(b) : await claudeHow(u.searchParams, r), b.id && b.id.length < 16 ? 400 : 200);
    if (p === '/api/seen') { const x = prefs(); delete x.unread[b.file]; savePrefs(x); return json({ ok: true }); }
    if (p === '/api/set' && b.what === 'remind') { const x = prefs(); x.reminders = x.reminders || {}; if (b.value) x.reminders[b.file] = b.value; else delete x.reminders[b.file]; savePrefs(x); return json({ ok: true }); }
    if (p === '/api/set' && b.what === 'later') {      // (sent at its time by this pretend computer too)
      const x = prefs(), on = (id) => (prefs().later || {})[id]; x.later = x.later || {}; if (b.instead) delete x.later[b.instead]; if (!b.value) delete x.later[b.id]; else {
        const v = x.later[b.id] = Object.assign({ set: Date.now(), by: 'laptop' }, b.value), had = b.instead && (prefs().later || {})[b.instead];
        if (v.keep && had && had.pics) v.pics = had.pics; else if (v.pics > 0) v.pics = (pictures.get(b.id) || []).map((d, k) => { const rel = 'Later/' + b.id + '/0' + (k + 1) + (d.ext || (d[0] === 0xFF ? '.jpg' : '.png')), to = path.join(ROOT, 'data', rel); fs.mkdirSync(path.dirname(to), { recursive: true }); fs.writeFileSync(to, d); return rel; }); else delete v.pics;
        delete v.keep; if (v.pics) pictures.set(b.id, v.pics.map((p) => { const d = fs.readFileSync(path.join(ROOT, 'data', p)); if (!/\.(jpg|png)$/.test(p)) d.ext = path.extname(p); return d; }));
      } savePrefs(x); changed();
      if (b.value) { const at = b.value.at, wait = () => { const y = on(b.id); if (!y || y.at !== at || y.state) return; if (Date.now() < at) return setTimeout(wait, 300); const z = prefs(); delete z.later[b.id]; savePrefs(z); log.push({ p: '/test/went', b: y }); (async () => { for (const s of y.steps ? y.steps.slice(y.gone || 0) : [y]) { act(Object.assign({ kind: 'send', id: b.id, on: true }, s, { file: y.file })); changed(); await new Promise((f) => setTimeout(f, 700)); } })(); }; setTimeout(wait, 100); }
      return json({ ok: true });
    }
    if (p === '/api/set' && b.what === 'draftfiles') { const l = pictures.get(b.id) || []; if (!Array.isArray(b.names) || l.length !== b.names.length || !b.names.every((x) => /^[a-z0-9]{16}\.[a-z0-9]{1,8}$/.test(x))) return json({ error: 'Not understood' }, 400); fs.mkdirSync(path.join(ROOT, 'data/Drafts/Files'), { recursive: true }); l.forEach((d, i) => fs.writeFileSync(path.join(ROOT, 'data/Drafts/Files', b.names[i]), d)); changed(); return json({ ok: true }); }
    if (p === '/api/set' && b.what === 'look') { savePrefs(Object.assign(prefs(), b.value)); return json({ ok: true }); }
    if (p === '/api/set' && b.what === 'mute') { const x = prefs(); if (!b.value || typeof b.value.on !== 'boolean' || !(b.value.at >= 0)) return json({ error: 'Not understood' }, 400); (x.mutes = x.mutes || {})[b.file] = { on: b.value.on, at: b.value.at, by: 'phone' }; savePrefs(x); return json({ ok: true }); }
    if (p === '/api/set' && b.what === 'unread') { const x = prefs(); if (!b.value || !b.value.on || !(b.value.n > 0)) return json({ error: 'Not understood' }, 400); x.unread[b.file] = { n: b.value.n, on: b.value.on, hand: true }; savePrefs(x); return json({ ok: true }); }
    if (p === '/api/set') { const x = prefs(), k = b.what === 'reply' ? 'replyMarks' : 'hiddenConvs'; if (b.value) x[k][b.file] = b.value; else delete x[k][b.file]; savePrefs(x); return json({ ok: true }); }
    if (p === '/api/front') return json({ ok: true });
    if (p === '/api/ask') {
      if (!/^[A-Za-z0-9-]{16,40}$/.test(b.id || '')) return json({ error: 'That isn’t a request' }, 400);
      if (!asks.has(b.id)) { if (b.known) return json({ state: 'unsure', why: 'The computer no longer remembers this one.' }); const s = answer === 'refused' || (b.pics && (pictures.get(b.id) || []).filter(Boolean).length !== b.pics) ? 'failed' : b.kind === 'send' ? answer : 'sent'; asks.set(b.id, s); await new Promise((f) => setTimeout(f, 900)); if (s === 'sent') act(b); }
      return json({ state: asks.get(b.id), why: asks.get(b.id) === 'sent' ? '' : 'This is a pretend problem.' });
    }
    if (p === '/emoji/map.json') { r.writeHead(200, { 'Content-Type': 'application/json' }); return r.end(fs.readFileSync(path.join(__dirname, 'media/emoji-map.json'))); }
    if (/^\/emoji\/twemoji\/[0-9a-f-]+\.svg$/.test(p) && fs.existsSync(path.join(__dirname, 'media', p.slice(7)))) { r.writeHead(200, { 'Content-Type': 'image/svg+xml' }); return r.end(fs.readFileSync(path.join(__dirname, 'media', p.slice(7)))); }
    if (p === '/data/prefs.json') return json(prefs());
    if (p.startsWith('/data/')) got.push({ f: p.slice(6), small: u.searchParams.get('small') || '', have: q.headers['x-have'] ? 1 : 0 });
    const f = path.join(ROOT, p); if (!p.startsWith('/data/') || p.includes('..') || !fs.existsSync(f)) return json({ error: 'Not found' }, 404);
    const type = TYPES[path.extname(f).toLowerCase()] || 'application/octet-stream', all = fs.readFileSync(f), rg = /^bytes=(\d*)-(\d*)$/.exec(q.headers.range || '');
    if (rg) console.log('RANGE', p.split('/').pop(), rg[0]);
    if (rg) { const a = rg[1] ? +rg[1] : all.length - +rg[2], z = rg[1] && rg[2] ? Math.min(+rg[2], all.length - 1) : all.length - 1; r.writeHead(206, { 'Content-Type': type, 'Accept-Ranges': 'bytes', 'Content-Range': `bytes ${a}-${z}/${all.length}`, 'Content-Length': z - a + 1 }); return r.end(all.subarray(a, z + 1)); }
    // only what's after the part that hasn't changed, as Messages Phone does
    const sha = (x) => crypto.createHash('sha256').update(x).digest('hex'), have = can.includes('end') && String(q.headers['x-have'] || '').split(',').map((x) => x.split(':')).filter((x) => +x[0] > 0 && +x[0] <= all.length).sort((x, y) => y[0] - x[0]).find((x) => sha(all.subarray(0, +x[0])) === x[1]);
    if (have) { const z = all.subarray(+have[0]); r.writeHead(200, { 'Content-Type': type, 'X-From': have[0], 'X-Hash': sha(all), 'Content-Length': z.length }); return r.end(z); }
    if (u.searchParams.get('small') && can.includes('still') && /\.(mp4|mov)$/i.test(f)) { const z = require('./data.js').still(); r.writeHead(200, { 'Content-Type': 'image/png', 'Content-Length': z.length }); return r.end(z); }      // (a picture of the video)
    const n = +u.searchParams.get('small'); if (n && can.includes('small') && /\.(png|jpe?g)$/i.test(f)) { const to = path.join(os.tmpdir(), 'small-' + n + '-' + crypto.createHash('md5').update(f).digest('hex') + '.jpg'); if (!fs.existsSync(to)) require('child_process').spawnSync('sips', ['-Z', n, '-s', 'format', 'jpeg', f, '--out', to]); if (fs.existsSync(to)) { const z = fs.readFileSync(to); r.writeHead(200, { 'Content-Type': 'image/jpeg', 'Content-Length': z.length }); return r.end(z); } }
    r.writeHead(200, { 'Content-Type': type, 'Accept-Ranges': 'bytes', 'Content-Length': all.length, ETag: '"' + all.length + '"' }); r.end(all);
  });
};
http.createServer(talk(true)).listen(PORT, '127.0.0.1', () => console.log('A pretend computer on http://localhost:' + PORT + ' (' + ROOT + ')'));
http.createServer(talk(false)).listen(PORT + 1, '127.0.0.1');
