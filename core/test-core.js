'use strict';
/* node core/test-core.js : the core on made-up conversations, loaded the way the app does it. (A folder as its argument: only reads it, and prints only counts.) */
const fs = require('fs'), path = require('path'), vm = require('vm'), os = require('os');
const here = __dirname, ctx = vm.createContext({ console });
for (const f of ['shim.js', 'lib/format.js', 'lib/richtext.js', 'lib/markup.js', 'lib/drafts.js', 'lib/draw.js', 'shim2.js', 'lib/online.js', 'core.js']) vm.runInContext(fs.readFileSync(path.join(here, f), 'utf8'), ctx, { filename: f });
vm.runInContext('this.Core = Core', ctx);
const call = (n, ...a) => JSON.parse(ctx.Core.call(n, JSON.stringify(a)));
let root = process.argv[2]; const real = !!root;
if (!root) { root = fs.mkdtempSync(path.join(os.tmpdir(), 'core-')); require('../mock/data.js').make(root); }
const data = real ? root : path.join(root, 'data'), pf = real ? null : path.join(root, 'prefs.json');
let bad = 0, n = 0; const ok = (what, x) => { n++; if (!x) { bad++; console.log('  FAILED  ' + what); } };
ctx.Core.setPrefs(pf ? fs.readFileSync(pf, 'utf8') : '{}');
const files = fs.readdirSync(path.join(data, 'Conversations')).filter((f) => f.endsWith('.md'));
let t = performance.now();
for (const f of files) ok('load', ctx.Core.load(f, fs.readFileSync(path.join(data, 'Conversations', f), 'utf8')));
for (const f of fs.readdirSync(path.join(data, 'Drafts')).filter((f) => f.endsWith('.md'))) ctx.Core.loadDraft(f.slice(0, -3), fs.readFileSync(path.join(data, 'Drafts', f), 'utf8'));
ctx.Core.ready(); const tLoad = performance.now() - t;
t = performance.now(); const list = call('list'); const tList = performance.now() - t;
let msgs = 0, slow = 0; const kinds = {};
for (const f of files) {
  const o = call('open', f, null); t = performance.now(); const rows = call('rows', f, 0, o.count, -1); const e = performance.now() - t; if (o.count) slow = Math.max(slow, e / o.count);
  const ids = new Set(); for (const r of rows) { kinds[r.k] = (kinds[r.k] || 0) + 1; if (r.k === 'm') msgs++; ok('unique id', !ids.has(r.id)); ids.add(r.id); if (r.k === 'm') ok('has something to show', (r.b && r.b.length) || r.at || r.none); }
  ok('names', rows.every((r) => r.id && !/undefined/.test(r.id)));
  for (const w of ['details', 'pics', 'links', 'files', 'activity', 'days', 'draft', 'replyMenu']) call(w, f);
  if (o.count) { call('info', f, o.count - 1); call('onDate', f, '2026-01-01'); }
}
t = performance.now(); const s = call('search', 'the'); const tFind = performance.now() - t;
console.log(JSON.stringify({ conversations: files.length, messages: msgs, kinds, loadMs: Math.round(tLoad), listMs: Math.round(tList), searchMs: Math.round(tFind), slowestPerMessageMs: +slow.toFixed(3), hits: s.hits.length }));
if (!real) {
  { const all = call('search', '', '', 'pictures'), me = call('search', '', 'me', ''), th = call('search', '', 'them', 'links'), w = call('search', 'the', 'them', ''), none = call('search', '', '', ''), n = (h) => call('info', h.f, h.i);
    ok(all.hits.length > 0 && !all.people.length && all.hits.every((h) => h.i >= 0), 'search: only pictures, without words'); ok(me.hits.every((h) => n(h).me === 1), 'search: only yours'); ok(th.hits.every((h) => { const x = n(h); return x.me === 0 && /https?:/.test(x.text); }), 'search: links from others'); ok(w.hits.length > 0 && w.hits.every((h) => n(h).me === 0 && /the/i.test(h.h)), 'search: words, from others'); ok(!none.hits.length, 'search: nothing asked'); }
  { const b = call('bring', 'Maya Lindqvist.md'); ok(b.asked.length > 0 && b.asked.every((x) => /\?|tell me/.test(x.t) && call('info', 'Maya Lindqvist.md', x.i).me === 0) && b.notes.length > 0 && b.calls.length > 0 && b.ideas.length === 1 && /call this weekend/.test(b.ideas[0].t), 'things to bring up', b); for (const r of call('list').rest) ok(!!call('bring', r.f), 'things to bring up with ' + r.n); }
  { const F1 = 'Maya Lindqvist.md', l = []; for (let i = 0; i < 2000; i++) { const x = call('info', F1, i); if (!x) break; for (const y of x.fix) l.push(y); } ok(['transcript', 'description', 'summary'].every((w) => l.some((y) => y.w === w && y.t)) && l.every((y) => y.w === 'summary' || y.a.f), 'what can be put right', l.map((y) => y.w)); }
  { const e = call('custom'); ok(e.length && e[0].e === ':hooray:' && /Emoji\/Discord/.test(e[0].img), 'Discord’s own emoji', e); ok(call('spell', 'yes :hooray: at 10:30:45 :nope: ' + e[0].id, 'discord') === 'yes ' + e[0].id + ' at 10:30:45 :nope: ' + e[0].id && call('spell', ':hooray:', 'imessage') === ':hooray:', 'written by name'); const d = call('spellDraft', '*a* :hooray: _b_', 'discord'), M = require('./lib/markup.js'); ok(d.includes(e[0].id) && M.toPlain(d).startsWith('*a* ') && M.toPlain(d).endsWith(' _b_'), 'in a draft too', d); }
  { const n = call('open', 'Maya Lindqvist.md').count, a = call('dayAt', 'Maya Lindqvist.md', 0), b = call('dayAt', 'Maya Lindqvist.md', 0.5), z = call('dayAt', 'Maya Lindqvist.md', 1); ok(a.i === 0 && b.i > n * 0.4 && b.i < n * 0.6 && z.i >= n - 3 && a.day && a.day !== z.day, 'how far through', [a, b, z]); }
  { const e = call('custom')[0], c = 'Tramping Crew.md', x = '<:hooray:111111111111111111>'; ok(e.id === x && call('settle', 'Maya Lindqvist.md', [{ id: 'q', app: 'discord', text: 'nothing like it ' + x, n0: 0, at: 0, state: 'sent', ended: Date.now() }]).length === 0, 'only what has arrived is taken away'); }
  { const o = call('open', 'Maya Lindqvist.md'), d = call('details', 'Maya Lindqvist.md'); ok(/ there$/.test(o.sub) && !/ left/.test(o.sub) && d.zone === 'Europe/Stockholm' && d.kv.some((x) => x.k === 'Their time') && (() => { const u = call('thereIs', 'Maya Lindqvist.md').up; return u > Date.now() && u <= Date.now() + 864e5 + 6e4 && new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Stockholm', hour: '2-digit', minute: '2-digit' }).format(u) === '09:00'; })(), 'what time it is for them', [o.sub, d.kv]); }
  { const d = call('draftList'), l = call('list'), have = [...l.online, ...l.rest, ...l.away].filter((r) => r.d === 1).length; ok(d.length > 0 && d.length <= have && d.every((x) => x.n && x.b), 'every draft', [d.length, have]); }
  { const p = call('past'), a = call('pics', ''), s = call('comments'), b = call('browse'), l = call('list');
    ok('on this day', p.length === 2 && p[0].y === 'A year ago' && p[1].y === '3 years ago' && p[0].l[0].f === 'Lena Fischer.md' && p[0].l[0].t === '3 messages' && p[0].p.length === 1 && p[0].p[0].c === 'Lena Fischer.md' && /museum/.test(p[0].l[0].b + p[0].l[0].z));
    ok('every picture', a.length === 12 && a.every((x) => x.c && x.f) && new Set(a.map((x) => x.c)).size > 3 && a.some((x) => /^You to /.test(x.who)) && a.some((x) => / in Tramping Crew$/.test(x.who)), a.length);
    ok('every comment', s.length > 0 && s.every((x) => x.who && x.b && x.z) && b.said === s.length && b.pics === a.length && b.past === 2);
    { const e = call('everyone', 0), y = call('everyone', 30), n = e.people.reduce((k, p) => k + p.me + p.them, 0); ok('everyone', n === e.me + e.them && e.people[0].f === 'Maya Lindqvist.md' && y.me + y.them < n && y.months.every((m) => m.m.length === 10) && e.months.every((m) => m.m.length === 7) && e.facts.length >= 3); }
    { const i = call('info', 'Maya Lindqvist.md', 700); ok('finds a message again', call('whereIs', 'Maya Lindqvist.md', i.key) === 700 && call('whereIs', 'Maya Lindqvist.md', 'nothing') === -1); }
    ok('a birthday tomorrow', [...l.online, ...l.rest].filter((r) => r.b === 2).map((r) => r.f).join() === 'Theo Okafor.md'); }
  { const c = call('draft', 'Maya Lindqvist.md', null).ch; ok('what changed in a draft', c.length === 2 && c[0].some((x) => x.o === '+') && c[0].some((x) => x.o === '-') && c[1].length === 1 && c[1][0].o === '+' && c.every((m) => m.every((x) => x.t && '=+-'.includes(x.o)))); }
  { const map = fs.readFileSync(path.join(__dirname, '../mock/media/emoji-map.json'), 'utf8'), all = (f) => JSON.stringify(call('rows', f, 0, 9999, -1)); const no = all('Maya Lindqvist.md').includes('emoji/twemoji'); call('setEmoji', map); const yes = all('Maya Lindqvist.md');
    ok('Discord’s emoji as Discord draws them, others as this phone does', !no && yes.includes('"e":"emoji/twemoji/1f389.svg"') && yes.includes('"img":"emoji/twemoji/2764.svg"') && !all('Priya Raman.md').includes('emoji/twemoji') && call('info', 'Jonas Weber.md', 0).quick.every((e) => /^emoji\/twemoji\//.test(e.img))); call('setEmoji', 'null'); }
  { const J = call('rows', 'Maya Lindqvist.md', 1300, 9999, 1409), T = J.map((r, i) => [r, J[i - 1]]).filter(([r, a]) => r.k === 'm' && a);
    ok('a line between messages, and not under a heading', T.every(([r, a]) => (a.k === 'm' ? r.ru === 1 : a.k === 't' ? r.ru === 2 || r.ru === 0 : /^[dpn]$/.test(a.k) ? r.ru === -1 : r.ru === 0)) && T.some(([r]) => r.ru === 1) && T.some(([r]) => r.ru === 2));
    const M = call('media'), w = (f) => M.findIndex((x) => x.f === f); ok('what matters first', M.length > 15 && M.every((x) => x.a >= 0 && 'pvsef'.includes(x.k)) && new Set(M.map((x) => x.f)).size === M.length && w('Attachments/Maya Lindqvist/harbour.png') >= 0 && w('Attachments/Maya Lindqvist/harbour.png') < w('Attachments/Aroha Ngata/walk-1.png') && M[w('Attachments/Priya Raman/clip.mp4')].k === 'v' && M[w('Emoji/Discord/stickers/222222222222222222.json')].k === 'e' && w('Emoji/Discord/111111111111111111.png') >= 0); }
  const L = call('rows', 'Lena Fischer.md', 0, 99, -1).filter((r) => r.ln);
  ok('link cards', L.length === 3 && L[0].lo === 1 && L[0].ln[0].h === 'example.com' && !L[1].lo && L[1].ln[0].p === 'wiki/Kea' && L[1].ln[0].c === 0 && L[2].ln[0].c === 1);
  const F = (q) => call('find', 'Lena Fischer.md', q, '', '').length, mk = (q) => JSON.stringify(call('rows', 'Lena Fischer.md', 0, 99, -1, q)).match(/"t":"[^"]*","hl":1|"hl":1[^}]*"t":"[^"]*"/g) || [];
  ok('found whatever the accents, quotes, order and capitals', F('taupo') === 1 && F('TAUPŌ') === 1 && F("can't open") === 1 && F('next taupo') === 1 && F('"next taupo"') === 0 && F('taupo zebra') === 0 && F('"taupo next"') === 1 && F('taupo, next') === 1);
  ok('what was found is marked', mk('taupo').length === 1 && /Taupō/.test(mk('taupo')[0]) && mk('next taupo').length === 2);
  ok('found words in what was said', JSON.stringify(call('rows', 'Maya Lindqvist.md', 0, 9999, -1, 'straight face').flatMap((r) => (r.at || []).flatMap((a) => a.mk || []))) === '["straight face"]' && !call('rows', 'Maya Lindqvist.md', 0, 9999, -1).some((r) => (r.at || []).some((a) => a.mk)));
  { const me = call('rows', 'Maya Lindqvist.md', 0, 9999, -1).find((r) => r.me && r.a && r.a.p); ok('your picture has its version', !me || /\?v=\d+$/.test(me.a.p)); }
  const N = call('search', 'calls run'); ok('your notes too', N.notes.length === 1 && N.notes[0].f === 'Maya Lindqvist.md' && N.notes[0].who === 'My thoughts' && /calls/i.test(N.notes[0].b + N.notes[0].h) && call('search', '555 0142').people.length === 1);
  ok('everywhere too', call('search', 'next taupo').hits.length === 1 && call('search', 'fischer lena').people.length === 1);
  const raw = fs.readFileSync(path.join(data, 'Conversations', 'Maya Lindqvist.md'), 'utf8'), ex = call('excerpt', raw, 14), all = (t) => (t.match(/^\*\*[^*\n]+\*\*/gm) || []).length;
  ok('a copy of the last days', ex.startsWith('---') && ex.includes('## Notes: My thoughts') && ex.includes('Only the messages from') && all(ex) >= 60 && all(ex) < 200 && raw.endsWith(ex.slice(-400).replace(/\r/g, '')) && call('excerpt', raw, 0).length > ex.length * 3 && call('excerpt', fs.readFileSync(path.join(data, 'Conversations', 'Dad.md'), 'utf8'), 14).startsWith('---'));
  const A = call('activity', 'Maya Lindqvist.md'); ok('activity', A.facts.length >= 6 && A.facts.every((x) => x.v && !/NaN|undefined/.test(x.v)) && A.back.length > 0 && A.back.every((b) => b.n > 0)); console.log('  ' + A.facts.map((x) => x.k + ': ' + x.v).join(' | '), A.back.map((b) => b.t + ': ' + b.n).join(', '));
  ok('pictures by month', call('pics', 'Maya Lindqvist.md').every((p) => /^[A-Z][a-z]+ 20\d\d$/.test(p.m)) && call('pics', 'Maya Lindqvist.md').length > 0);
  ok('files', call('files', 'Maya Lindqvist.md').length === 1 && call('details', 'Maya Lindqvist.md').files === 1);
  const text = (r) => r.b.map((b) => (b.b ? b.b : [b]).map((x) => x.r.map((y) => y.t).join('')).join('|')).join('|');
  ok('online people first', list.online.length === 3 && list.online[0].n === 'Jonas Weber'); ok('hidden after 90 days', list.away.length === 1); ok('unread', list.unread === 3); ok('nudge', list.nudge && list.nudge.f === 'Jonas Weber.md');
  const j = call('rows', 'Jonas Weber.md', 0, 99, -1).filter((r) => r.k === 'm');
  ok('heading, list, spoiler, quote', JSON.stringify(j[0].b.map((b) => b.k)) === '["h1","li","li","li","p","q","p"]' || JSON.stringify(j[0].b.map((b) => b.k)) === '["h1","li","li","li","q","p"]'); ok('spoiler', j[0].b[3].r[0].sp === 1); ok('code', j.some((r) => r.b && r.b[0].k === 'code' && r.b[0].lang === 'js')); ok('link', j.some((r) => r.b && r.b.some((b) => b.r && b.r.some((x) => x.a === 'https://example.com/boat-game'))));
  const m = call('rows', 'Maya Lindqvist.md', 1300, 9999, 1409); ok('custom emoji', JSON.stringify(m).includes('Emoji/Discord/111111111111111111.png')); ok('call', m.some((r) => r.k === 'c' && r.t.includes('23 min') && r.sum)); ok('reply', m.some((r) => r.re && r.re.i > 0)); ok('new line', m.some((r) => r.k === 'n') || call('newAt', 'Maya Lindqvist.md') > 0);
  ok('filters', call('filters', 'Maya Lindqvist.md').kinds.some((k) => k.id === 'voice') && call('find', 'Maya Lindqvist.md', '', '', 'voice').length > 0 && call('find', 'Maya Lindqvist.md', '', 'Me', 'voice').length === 0 && call('find', 'Maya Lindqvist.md', 'exam', '', '').length > 0); ok('group people', call('details', 'Tramping Crew.md').people[0].f === 'Aroha Ngata.md'); const d = call('draft', 'Maya Lindqvist.md', null); ok('draft', d.n === 2 && d.msgs.length === 2 && d.ideas.length === 1 && d.threads.length === 1 && d.older.length === 1);
  ok('review', call('review', 'Maya Lindqvist.md', ['fine'], 'discord', [], false).flags.length === 1); ok('seen', call('seen', 'Aroha Ngata.md') && call('list').unread === 2); ok('SMS avoided', call('open', 'Priya Raman.md', null).way === 'imessage'); ok('pending', text(Object.assign(call('pending', 'Maya Lindqvist.md', '**hi** you', true, 'discord'))) === 'hi you');
  ok('settle', call('settle', 'Dad.md', [{ id: 'a', app: 'sms', text: 'Will do. See you Sunday!', n0: 0, at: 0, state: 'sent' }])[0] === 'a'); ok('mark', call('mark', 'Jonas Weber.md', '3h').value.until > Date.now()); ok('hide', call('hide', 'Dad.md', 'manual').value.mode === 'manual' && call('list').away.length === 2);
}
console.log(bad ? bad + ' of ' + n + ' FAILED' : 'All ' + n + ' checks passed'); process.exit(bad ? 1 : 0);
