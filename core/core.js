'use strict';
/*
 * What the app asks about conversations. The shared modules (lib/) read the files and hold the rules; this turns the answers
 * into plain JSON for Swift to draw. Every function takes and gives JSON text, and nothing here can reach the network:
 * Swift does that.
 */
const Core = (function () {
  const D = Draw, F = MsgFormat;
  const convs = new Map(), drafts = new Map();
  let prefs = {}, read = {}, send = null, layout = '';
  const stem = D.stem, isOnl = (c) => isOnlineOnly(c);
  const WAYS = { imessage: { label: 'iMessage', plat: 'iMessage' }, sms: { label: 'SMS', plat: 'SMS', cost: true }, discord: { label: 'Discord', plat: 'Discord', max: 2000 }, instagram: { label: 'Instagram', plat: 'Instagram', max: 1000 } };
  const QUICK = { imessage: ['❤️', '👍', '👎', '😂', '‼️', '❓'], instagram: ['❤️', '😂', '😮', '😢', '😡', '👍'], discord: ['❤️', '👍', '😂', '😮', '😢', '🔥'] };

  /* ------------------------------------------------------------ HTML from the shared modules → runs and blocks */
  const ENT = { amp: '&', lt: '<', gt: '>', quot: '"', '#39': "'" };
  const unent = (s) => s.replace(/&(amp|lt|gt|quot|#39);/g, (_, e) => ENT[e]);
  const attr = (t, n) => { const m = new RegExp('\\b' + n + '="([^"]*)"').exec(t); return m ? unent(m[1]) : ''; };
  /** → [{ k, r: [runs] }]: k is p, q (quote: b, its own blocks), code, h1-h3, sub, li (n: its mark, d: how deep) */
  function blocksOf(html) {
    const root = [], stack = [], st = { b: 0, i: 0, u: 0, s: 0, sp: 0, c: 0, m: 0, hl: 0, a: [] };
    let out = root, cur = null, lists = [];
    const holders = [];
    const block = (k, x) => { cur = Object.assign({ k, r: [] }, x); out.push(cur); return cur; };
    const run = (t, x) => {
      if (!cur) block('p');
      const r = Object.assign({ t }, x);
      for (const k of ['b', 'i', 'u', 's', 'sp', 'c', 'm', 'hl']) if (st[k]) r[k] = 1;
      if (st.a.length) r.a = st.a[st.a.length - 1];
      cur.r.push(r);
    };
    const re = /<(\/?)([a-z0-9]+)([^>]*)>|([^<]+)/g;
    let m;
    while ((m = re.exec(html))) {
      if (m[4] !== undefined) { run(unent(m[4])); continue; }
      const end = !!m[1], tag = m[2], at = m[3];
      if (tag === 'br') { run('\n'); continue; }
      if (tag === 'img') { const alt = attr(at, 'alt'), src = attr(at, 'src'); if (/\bcemo\b/.test(at)) run(alt, { e: src.replace(/^data\//, '') }); else if (/\bemo\b/.test(at) && src) run(alt, { e: src.slice(1) }); else run(alt); continue; }
      if (!end) {
        const cls = attr(at, 'class');
        let undo = () => {};
        const on = (k) => { st[k]++; undo = () => { st[k]--; }; };
        if (tag === 'strong' || tag === 'b') on('b'); else if (tag === 'em' || tag === 'i') on('i'); else if (tag === 'u') on('u'); else if (tag === 's') on('s'); else if (tag === 'mark') on('hl');
        else if (tag === 'a') { st.a.push(attr(at, 'href')); undo = () => { st.a.pop(); }; }
        else if (tag === 'pre') { block('code', { lang: attr(at, 'data-lang') }); undo = () => { cur = null; }; }
        else if (tag === 'code') { if (!(cur && cur.k === 'code')) on('c'); }
        else if (tag === 'span') { if (cls === 'md-spoiler') on('sp'); else if (cls === 'mention') on('m'); else if (cls === 'md-p') { cur = null; undo = () => { cur = null; }; } }
        else if (tag === 'div') {
          if (cls === 'md-quote') { const q = block('q', { b: [] }); holders.push(out); out = q.b; cur = null; undo = () => { out = holders.pop(); cur = null; }; }
          else { block(cls === 'md-sub' ? 'sub' : cls.replace('md-', '')); undo = () => { cur = null; }; }
        } else if (tag === 'ul' || tag === 'ol') { lists.push({ o: tag === 'ol', n: (+attr(at, 'start') || 1) - 1 }); undo = () => { lists.pop(); cur = null; }; }
        else if (tag === 'li') { const l = lists[lists.length - 1]; l.n++; block('li', { n: l.o ? l.n + '.' : '•', d: lists.length - 1 }); undo = () => { cur = null; }; }
        stack.push([tag, undo]);
      } else { while (stack.length) { const [t, undo] = stack.pop(); undo(); if (t === tag) break; } }
    }
    const tidy = (l) => l.filter((b) => {
      if (b.b) { b.b = tidy(b.b); delete b.r; return b.b.length > 0; }
      while (b.k !== 'code' && b.r.length > 1 && b.r[b.r.length - 1].t === '\n') b.r.pop();
      while (b.k !== 'code' && b.r.length > 1 && b.r[0].t === '\n') b.r.shift();
      const j = []; for (const r of b.r) { const z = j[j.length - 1]; if (z && !r.e && !z.e && same(z, r)) z.t += r.t; else j.push(r); } b.r = j;
      return b.r.length > 0;
    });
    return tidy(root);
  }
  const same = (a, b) => ['b', 'i', 'u', 's', 'sp', 'c', 'm', 'hl', 'a'].every((k) => a[k] === b[k]);
  /** One line of words with only emoji pictures and highlights kept. */
  const line = (html) => blocksOf(html.replace(/<\/?a\b[^>]*>/g, '')).flatMap((b) => b.r || []);

  /* ------------------------------------------------------------ people */
  const hash = (s) => { let h = 0; for (const c of String(s)) h = (h * 31 + c.codePointAt(0)) >>> 0; return h; };
  function initials(n) { const w = String(n).replace(/[^\p{L}\p{N}\s]/gu, ' ').trim().split(/\s+/).filter(Boolean); return w.length ? (Array.from(w[0])[0] + (w.length > 1 ? Array.from(w[w.length - 1])[0] : '')).toUpperCase() : '#'; }
  const av = (photo, name, group) => ({ p: photo || '', t: initials(name), h: hash(name) % 360, g: group ? 1 : 0 });
  const avatarOf = (c) => av(c.meta.photo, D.nameOf(c), D.isGroup(c));
  const myName = () => (prefs.myName || '').trim();
  const avatarIn = (c, who) => { if (who === 'Me') return av(prefs.myPhoto && prefs.myPhoto + (prefs.myPhotoV ? '?v=' + prefs.myPhotoV : ''), myName() || 'Me'); const m = D.isGroup(c) ? D.member(c, who) : c; return m ? avatarOf(m) : av('', who); };
  const platOf = (name) => { const p = D.plat(name); return { n: p.name, c: p.color, c2: p.color2 || p.color, t: p.text }; };

  /* ------------------------------------------------------------ loading */
  function setPrefs(json) {
    try { prefs = JSON.parse(json) || {}; } catch (_) { return; }
    D.setPrefs(prefs); S.settings = prefs; Markup.options.keepFaces = prefs.igKeepFaces !== false; setLayout(layout);
  }
  function setLayout(own) { layout = own || ''; const l = look().layout; D.setLayout(l === 'transcript'); }
  function look() {
    const num = (v, d, lo, hi) => Math.max(lo, Math.min(hi, isFinite(+v) && v != null && v !== '' ? +v : d)), hex = (v) => (/^#[0-9a-f]{6}$/i.test(v || '') ? v : '');
    const theirs = ['transcript', 'aligned', 'classic'].includes(prefs.layout) ? prefs.layout : 'transcript';
    const round = (k, r, d) => (k === 'square' ? 0 : k === 'rounded' ? num(r, d, 2, 48) : 50);      // 1.12: how round the corners of a profile picture are, in % of its side (50: a circle)
    return { ring: ['with', 'after', 'bounce', 'glow', 'draw', 'meet', 'comet', 'pieces', 'burst', 'split', 'cross', 'weave', 'snake', 'dots', 'colours', 'sheen'].includes(prefs.ringAnim) ? prefs.ringAnim : 'after', idle: ['light', 'flow', 'breathe', 'pieces'].includes(prefs.ringIdle) ? prefs.ringIdle : 'still', pieces: Math.round(num(prefs.ringPieces, 3, 2, 8)), turns: num(prefs.ringTurns, 1, 0, 3), speed: num(prefs.ringSpeed, 100, 40, 200) / 100, small: round(prefs.pfpSmall, prefs.pfpSmallR, 22), large: round(prefs.pfpLarge, prefs.pfpLargeR, 12), layout: layout || theirs, theirs, gap: num(prefs.messageGap, 45, 0, 400), lines: prefs.msgLines === true, lineOpacity: num(prefs.msgLineOpacity, 5, 0, 100), dateLine: num(prefs.dateLineExtra, 7, 0, 100), names: ['two', 'each'].includes(prefs.nameColors) ? prefs.nameColors : 'plain', meName: hex(prefs.meNameColor), themName: hex(prefs.themNameColor), theme: prefs.theme || 'system', reads: ['look', 'open', 'hand'].includes(prefs.markRead) ? prefs.markRead : 'look', rate: num(prefs.voiceRate, 1, 0.5, 3), times: !!prefs.showTimes, links: prefs.linkPreviews !== false, even: prefs.voiceLevel !== false, tones: prefs.trDetail !== false, model: ['sonnet', 'haiku'].includes(prefs.claudeModel) ? prefs.claudeModel : 'opus', effort: ['low', 'medium', 'high', 'xhigh', 'max'].includes(prefs.claudeEffort) ? prefs.claudeEffort : '', myName: myName() };
  }
  function load(file, text) {
    let r; try { r = F.parse(text, { myName: prefs.myName || '' }); } catch (_) { return false; }
    const c = { file, meta: r.meta, messages: r.messages, notes: r.notes || [] };
    D.prepare(c);
    c.byUid = new Map(c.messages.map((m) => [m.uid, m]));
    const z = c.messages[c.messages.length - 1] || null;
    c.last = z; c.key = z ? (z.date || '0000-00-00') + ' ' + (z.time || '') : '';
    convs.set(file, c);
    return true;
  }
  function drop(file) { convs.delete(file); }
  function loadDraft(st, text) { try { drafts.set(st, Drafts.parse(text)); } catch (_) { drafts.delete(st); } }
  function dropDraft(st) { drafts.delete(st); }
  /** After loading: who's who in groups. */
  function ready() { S.convs = [...convs.values()]; D.setPeople(new Map(S.convs.filter((c) => !D.isGroup(c)).map((c) => [stem(c.file).toLowerCase(), c]))); for (const c of S.convs) c._members = null; }
  /** Which file draws which emoji, for Discord's and Android's. */
  function setEmoji(json) { try { D.setEmoji(JSON.parse(json)); } catch (_) { D.setEmoji(null); } }
  function setSend(json) { send = JSON.parse(json || 'null'); }
  function setRead(json) { read = JSON.parse(json || '{}'); }

  /* ------------------------------------------------------------ the list */
  const newest = (a, b) => (a.key === b.key ? D.nameOf(a).localeCompare(D.nameOf(b)) : a.key < b.key ? 1 : -1);
  function hidden(c) {
    const h = (prefs.hiddenConvs || {})[c.file];
    if (h) {
      if (h.mode === 'manual') return true;
      const moved = c.key > (h.key || '') || (c.key === (h.key || '') && c.messages.length > (h.n || 0));
      if (!moved) { if (h.mode === 'active') return true; if (h.mode === 'show') return false; }
    }
    if (birthday(c) === 1) return false;      // (a reason to write to someone it's been quiet with)
    const days = +prefs.autoHideDays || 0;
    return !!days && !isClose(c) && !hasTimer(c) && !!c.last && !!c.last.date && c.last.date < D.addDays(D.today(), -days);
  }
  /** 1: their birthday is today, 2: tomorrow. */
  const birthday = (c) => (D.isGroup(c) ? 0 : Bring.birthday(c.meta, D.today()));
  /* What's unread (reads.js): as the computers have it, and what has been done here that they may not know of yet: read[file] is the entry that has been read here,
   * '+' and one that was marked unread here, or '=' and one they've been told of (forgotten as soon as they say how it is). */
  const defOf = (c) => F.defaultService(c.meta);
  function entry(c) { const r = read[c.file]; return r && (r[0] === '+' || r[0] === '=') ? JSON.parse(r.slice(1)) : (prefs.unread || {})[c.file] || null; }
  function unread(c) { const u = entry(c); return !u || (!u.on && u.n && !u.react && lastTalker(c) === 'Me') || read[c.file] === JSON.stringify(u) ? null : u; }
  /* Muted (mute.js): no notifications, faded in the list, and what's new in it doesn't count, unless it's a group chat and something in it is for you. */
  const muted = (c) => Mutes.isOn(prefs.mutes, c.file);
  function forYou(c, u) {
    if (!D.isGroup(c) || !u || !u.n) return false;
    const at = Reads.count(c.messages, defOf(c), u).first, def = defOf(c); if (at < 0) return false;
    const by = new Map(c.messages.slice(-3000).map((m) => [m.uid, m])); return c.messages.slice(at).some((m) => Mutes.forMe(m, def, { name: prefs.myName }, (uid) => by.get(uid)));
  }
  const hushed = (c, u) => muted(c) && !forYou(c, u);
  function mute(f, on) { const c = get(f); if (!c) return null; const v = { on: !!on, at: Date.now() }; (prefs.mutes = prefs.mutes || {})[f] = Object.assign({ by: 'phone' }, v); return { what: 'mute', file: f, value: v }; }
  function ring(c) {
    if (!hasTimer(c)) return null;
    const s = replyState(c), left = s.limit * 3600000 * (1 - s.ratio), snooze = replySnoozed(c);
    const chip = s.ratio < 0.5 || s.kind === 'mine' || s.kind === 'none' ? '' : left > 0 ? onlDur(left) + ' left' : s.kind === 'theirs' ? 'Reply now' : 'Say hi';
    return { k: s.kind, r: Math.min(9, s.ratio), since: s.since, limit: s.limit, chip, tip: onlTip(c, s), z: snooze ? 1 : 0 };
  }
  function previewOf(c, u) { return line(u && u.react ? D.emoji(D.esc(u.react)) : D.preview(c)); }
  function row(c) {
    const u = unread(c), dr = drafts.get(stem(c.file));
    return { f: c.file, n: D.nameOf(c), a: avatarOf(c), t: D.short(c.last), p: previewOf(c, u), u: u ? 1 : 0, un: (u && u.n) || 0, mu: muted(c) ? 1 : 0, hu: u && hushed(c, u) ? 1 : 0, d: dr && dr.versions.length ? 1 : 0, o: ring(c), g: D.isGroup(c) ? 1 : 0, h: hidden(c) ? 1 : 0, b: birthday(c), m: replyMenu(c.file) };
  }
  function nudge() {
    if (prefs.nudges === false) return null;
    const due = S.convs.filter(hasTimer).map((c) => ({ c, s: replyState(c) })).filter((x) => x.s.ratio >= 1 && x.s.kind !== 'mine' && !replySnoozed(x.c) && !muted(x.c)).sort((a, b) => b.s.ratio - a.s.ratio);
    if (!due.length) return null;
    const html = nudgeHTML(), t = /<div>([\s\S]*?)<\/div>/.exec(html), b = /<b>([\s\S]*?)<\/b>\s*([\s\S]*?)(?: <span|<\/div>)/.exec(html);
    return { f: due[0].c.file, title: b ? unent(b[1]) : '', text: b ? unent(b[2]) : t ? unent(t[1]) : '', more: due.length - 1, late: due[0].s.ratio >= 2 ? 1 : 0, go: due[0].s.kind === 'theirs' ? 'Reply' : 'Say hi' };
  }
  function list() {
    const all = S.convs.filter((c) => c.messages.length || !c.meta.added_from).sort(newest), online = [], rest = [], away = [];
    for (const c of all) (hidden(c) && !unread(c) ? away : isClose(c) ? online : rest).push(c);
    online.sort(onlineCompare); { const late = rest.filter(isOverdue).sort(onlineCompare); if (late.length) { const others = rest.filter((c) => !late.includes(c)); rest.length = 0; rest.push(...late, ...others); } }      // 1.12: overdue first, among everyone else too
    return { nudge: nudge(), online: online.map(row), rest: rest.map(row), away: away.map(row), unread: all.filter((c) => { const u = unread(c); return u && !hushed(c, u); }).length, total: convs.size };
  }
  /** What a message is called from one reading of the file to the next (uids are new each time). Worked out when it's first asked for: it takes a while. */
  function keyed(c) {
    const n = new Map(), short = (t) => (t.length > 160 ? t.length + t.slice(0, 120) + t.slice(-40) : t);
    for (const m of c.messages) { const k = (m.date || '') + ' ' + (m.time || '') + ' ' + m.sender + ' ' + hash(short(m.text) + '|' + m.attachments.map((a) => a.file || a.desc).join('|')).toString(36), x = n.get(k) || 0; n.set(k, x + 1); m.key = k + (x ? ' ' + x : ''); }
    c._keyed = true; return c;
  }
  const get = (f) => convs.get(f), named = (f) => { const c = get(f); return c && !c._keyed ? keyed(c) : c; };
  function seen(f) { const c = get(f), u = c && unread(c); if (!u) return null; read[f] = JSON.stringify(u); return { read }; }
  /** Unread again, from message i on (null: their last). → { read, u: for the computers }, or null: there's nothing of theirs. */
  function unseen(f, i) { const c = get(f); if (!c) return null; const ms = c.messages, def = defOf(c), u = Reads.from(ms, def, i == null ? Reads.last(ms, def) : i); if (!u) return null; read[f] = '+' + JSON.stringify(u); return { read, u }; }
  /** The computers know of what was marked unread here. */
  function told(f) { if (read[f] && read[f][0] === '+') read[f] = '=' + read[f].slice(1); return { read }; }
  /** What the computers haven't heard yet: [{ f, u }]: unread from there on, or read (u: null; as long as nothing newer has come, which hasn't been read). */
  const untold = () => Object.keys(read).filter((f) => read[f][0] === '+' || (read[f][0] !== '=' && read[f] === JSON.stringify((prefs.unread || {})[f]))).map((f) => ({ f, u: read[f][0] === '+' ? JSON.parse(read[f].slice(1)) : null }));
  /** How long to look at what's unread before it counts as read (ms), or -1: nothing is, or only when you say so. */
  function lookFor(f, own) {
    const c = get(f), u = c && unread(c), how = own || look().reads; if (!u || how === 'hand') return -1; if (how === 'open') return 0;
    const at = Reads.count(c.messages, defOf(c), u).first; let w = 0; if (at >= 0) for (const m of c.messages.slice(at)) if (Reads.theirs(m)) w += Reads.words(m.text) + 6 * m.attachments.length;
    return Reads.lookFor(w);
  }
  /** Forgets what was read here once the computers know too. → read, if it changed */
  function tidyRead() { let n = 0; for (const f of Object.keys(read)) if (read[f][0] === '=' || (read[f][0] !== '+' && !(prefs.unread || {})[f])) { delete read[f]; n++; } return n ? { read } : null; }

  /* ------------------------------------------------------------ reply marks and hiding: what to tell the computer */
  function replyMenu(f) {
    const c = get(f); if (!c || !hasTimer(c)) return [];
    const s = replyState(c), out = [];
    if ((s.kind === 'theirs' || s.kind === 'open') && s.ratio >= 0.5) { if (replySnoozed(c)) out.push({ id: 'now', t: 'Remind me again now' }); else out.push({ id: '3h', t: 'Remind me in 3 hours' }, { id: 'am', t: 'Remind me tomorrow morning' }); }
    if (s.kind === 'theirs') out.push({ id: 'done', t: 'It doesn’t need a reply' }); else if (s.kind === 'open' && lastTalker(c) !== 'Me') out.push({ id: 'needs', t: 'It does need a reply' });
    return out;
  }
  function mark(f, what) {
    const c = get(f), m = replyMark(c); if (!c) return null;
    const am = new Date(); am.setDate(am.getDate() + 1); am.setHours(9, 0, 0, 0);
    if (what === 'now') setReplyMark(c, (m && m.mode) || null); else if (what === '3h') setReplyMark(c, '', Date.now() + 3 * 3600000); else if (what === 'am') setReplyMark(c, '', am.getTime());
    else if (what === 'clear') setReplyMark(c, null); else setReplyMark(c, what);
    return { what: 'reply', file: f, value: (prefs.replyMarks || {})[f] || null };
  }
  function hide(f, mode) {
    const c = get(f), map = prefs.hiddenConvs = prefs.hiddenConvs || {}; if (!c) return null;
    let v = mode ? { mode, key: c.key, n: c.messages.length } : null;
    if (v) map[f] = v; else { delete map[f]; if (hidden(c)) map[f] = v = { mode: 'show', key: c.key, n: c.messages.length }; }
    return { what: 'hide', file: f, value: v };
  }

  /* ------------------------------------------------------------ a conversation */
  function wayOf(c, m) { const p = D.platOf(c, m); return /^(iMessage)$/i.test(p) ? 'imessage' : /^(SMS|MMS|RCS)$/i.test(p) ? 'sms' : /^discord$/i.test(p) ? 'discord' : /^instagram$/i.test(p) ? 'instagram' : null; }
  function ways(c) {
    const ok = (w) => !send || !!send[w], has = (v) => String(v || '').split(',').some((x) => x.trim()), on = (p) => F.accounts(c.meta).some((a) => a.platform === p);
    const used = new Set(c.messages.slice(-400).map((m) => (m.sender === 'System' ? null : wayOf(c, m)))), l = [];
    if (!D.isGroup(c) && (has(c.meta.phone) || has(c.meta.email))) { l.push('imessage'); if (has(c.meta.phone)) l.push('sms'); }
    if (D.isGroup(c) && used.has('imessage') && send && send.obgroups) l.push('imessage');      // (through the add-on in OpenBubbles; otherwise Apple's own window)
    if (on('Discord') || used.has('discord')) l.push('discord');
    if (on('Instagram') || used.has('instagram')) l.push('instagram');
    return l.map((w) => ({ id: w, ok: ok(w) }));
  }
  function usesIMessage(c) {
    const ago = D.addDays(D.today(), -365); let texts = 0;
    for (let i = c.messages.length - 1, k = 0; i >= 0 && k < 3000; i--, k++) { const m = c.messages[i]; if (m.sender === 'System') continue; if (m.date && m.date < ago) break; const w = wayOf(c, m); if (w === 'imessage') return 'yes'; if (w === 'sms') texts++; }
    return texts ? 'no' : '';
  }
  function way(c, picked) {
    const ok = ways(c).filter((w) => w.ok).map((w) => w.id); if (!ok.length) return null;
    if (picked && ok.includes(picked)) return picked;
    let last = null;
    for (let i = c.messages.length - 1, k = 0; i >= 0 && k < 2000 && !last; i--, k++) { const w = c.messages[i].sender === 'System' ? null : wayOf(c, c.messages[i]); if (w && ok.includes(w)) last = w; }
    let w = last || ok[0];
    if (w === 'sms' && prefs.avoidSms !== false) w = ok.includes('imessage') && usesIMessage(c) !== 'no' ? 'imessage' : ok.find((x) => x !== 'sms' && x !== 'imessage') || (ok.includes('imessage') ? 'imessage' : 'sms');
    return w;
  }
  /** Who Apple's own message window would write to: their number or address, or everyone's in a group that's on iMessage or SMS. */
  function apple(c) {
    const one = (m) => String(m.phone || '').split(',')[0].replace(/[^\d+]/g, '') || String(m.email || '').split(',')[0].trim();
    if (!D.isGroup(c)) return [one(c.meta)].filter(Boolean);
    if (!/^(iMessage|SMS|MMS|RCS)$/i.test(F.defaultService(c.meta))) return [];
    const l = F.participants(c.meta).map((n) => { const p = D.member(c, n); return p ? one(p.meta) : ''; });
    return l.length && l.every(Boolean) ? l : [];
  }
  function open(f, picked) {
    const c = get(f); if (!c) return null;
    let sub = '';
    if (hasTimer(c)) { const s = replyState(c), left = s.limit * 3600000 * (1 - s.ratio); if (s.kind === 'theirs') sub = 'Waiting ' + onlDur(Date.now() - s.since) + (left > 0 ? ' · ' + onlDur(left) + ' left' : ' · overdue'); else if (s.kind !== 'none') sub = (s.kind === 'mine' ? 'You wrote ' : 'Last talked ') + onlDur(Date.now() - s.since) + ' ago'; }
    else if (D.isGroup(c)) sub = F.participants(c.meta).map((n) => D.who(c, n).split(' ')[0]).join(', ');
    const th = there(c); if (th) sub = (/^Waiting/.test(sub) ? sub.replace(/ · .*$/, '') + ' · ' : '') + th.t + ' there';      // (there isn't room for all of it; the ring says the rest)
    const l = ways(c), w = way(c, picked), d = draftOf(c);
    const no = w ? '' : !l.length ? (D.isGroup(c) ? 'This group can’t be written to from here.' : 'There’s no way to write to them from here yet.') : 'Messages isn’t signed in to ' + l.map((x) => WAYS[x.id].label).join(' or ') + ' on a computer that’s on.';
    return { f, n: D.nameOf(c), short: convShort(c), sub, a: avatarOf(c), o: ring(c), count: c.messages.length, g: D.isGroup(c) ? 1 : 0, first: (c.messages.find((m) => m.date) || {}).date || '', ways: l.map((x) => Object.assign({ id: x.id, ok: x.ok ? 1 : 0, l: WAYS[x.id].label, cost: WAYS[x.id].cost ? 1 : 0 }, { p: platOf(WAYS[x.id].plat) })), way: w || '', no, apple: apple(c), draft: d ? { n: d.v.n, t: line((d.v.reacts || []).map((r) => D.emoji(D.esc(r.emoji))).join('') + ' ' + D.esc(Markup.toPlain(d.v.messages.map(inWords).join(' ')).replace(/\s+/g, ' ').slice(0, 90))), w: d.v.messages.join('\n\n') } : null };
  }
  /** What time it is for them, if it isn't the same as here: { t: '3:40 am', off: '11 h behind', night } */
  function there(c) { const x = D.isGroup(c) ? null : F.theirTime(c.meta); if (!x) return null; const h = +x.hm.slice(0, 2), left = (540 - h * 60 - +x.hm.slice(3) + 1440) % 1440 || 1440; return { up: Math.round((Date.now() + left * 60000) / 60000) * 60000 /* nine in their morning */, t: D.time(x.hm), off: F.offWords(x.off) + (x.day ? (x.day > 0 ? ', tomorrow already' : ', still yesterday') : ''), night: h >= 23 || h < 7 ? 1 : 0 }; }
  /** Where "New" goes: the first of theirs you haven't read. */
  function newAt(f) {
    const c = get(f), u = c && unread(c); if (!u || !u.n) return -1;
    if (u.on) return Reads.count(c.messages, defOf(c), u).first || -1;      // (not above the very first message)
    let n = u.n, i = c.messages.length;
    while (n > 0 && i > 0) { const m = c.messages[--i]; if (m.sender === 'Me') { i++; break; } if (m.sender !== 'System') n--; }
    return i < c.messages.length && c.messages.length - i > 1 ? i : -1;
  }
  const mins = (hm) => { const [h, m] = hm.split(':').map(Number); return h * 60 + m; };
  const gap = (a, b) => (a && b && a.date === b.date && a.time && b.time ? mins(b.time) - mins(a.time) : 0);
  const joins = (c, a, b) => !!a && !!b && a.sender === b.sender && a.date === b.date && a.sender !== 'System' && gap(a, b) <= 15 && F.samePlatform(D.platOf(c, a), D.platOf(c, b));
  const said = (t) => (t && t.text ? t.text : '');
  function att(a) {
    const k = D.kindOf(a), o = { k, f: a.file ? a.file : '', d: a.desc || a.kind }, len = /\b\d+:\d\d\b/.exec(a.desc || '');
    if (len) o.len = len[0];
    if (said(a.transcript)) { o.tr = a.transcript.text; if (marking) { const w = [...new Set(o.tr.match(marking) || [])]; if (w.length) o.mk = w; } }
    if (a.description && a.description.text) o.ds = a.description.text;
    if (k === 'none' && a.kind === 'link') { const m = /(https?:\/\/[^\s)]+)/.exec(a.desc || ''); o.k = 'link'; o.url = m ? m[1] : ''; }
    return o;
  }
  /* A card for each link (up to 3): its site and address, until the phone has the page's own title and picture. c: careful, never opened
   * by itself, as it could sign someone in, confirm, cancel or use something up just by being visited. */
  const CAREFUL = /(^|[\/?&=._-])(log-?in|sign-?(in|on|out|up)|sso|logout|verif(y|ication)|validate|reset|password|passwd|pwd|token|oauth2?|auth|authori[sz]e|magic|confirm(ation)?|unsubscribe|activat(e|ion)|otp|2fa|mfa|one-?time|recover(y)?|invite|approve|redeem|claim|pay|checkout|cancel)([\/?&=._-]|$)/i;
  const CARESITE = /(^|\.)(setup\.icloud\.com|appleid\.apple\.com|idmsa\.apple\.com|accounts\.google\.com|(login|account)\.live\.com|auth0\.com|okta\.com|(login|auth|sso|account|accounts)\.[a-z0-9.-]+)$/i, HERE = /^(localhost|[\d.]+|\[.*\]|[^.]+|.*\.(local|internal|ts\.net))$/i;
  const undo = (t) => { try { return decodeURIComponent(t); } catch (_) { return t; } };
  function card(u) {
    const x = /^https?:\/\/([^\/?#]*@)?(\[[^\]]*\]|[^\/?#:]+)(?::\d+)?([^?#]*)(\?[^#]*)?/i.exec(u); if (!x) return null;
    const p = undo(x[3] || ''), h = x[2].toLowerCase();
    return { u, h: h.replace(/^www\./, ''), p: p.replace(/^\/|\/$/g, '').slice(0, 160), c: x[1] || CARESITE.test(h) || HERE.test(h) || CAREFUL.test(p + undo(x[4] || '')) ? 1 : 0 };
  }
  function cards(blocks) {
    const l = []; const go = (bs) => { for (const b of bs) { for (const r of b.r || []) if (r.a && !r.sp && /^https?:/i.test(r.a) && !l.includes(r.a)) l.push(r.a); if (b.b) go(b.b); } }; go(blocks);
    return l.slice(0, 3).map(card).filter(Boolean);
  }
  const by = (s) => (/claude/i.test(s || '') ? 'Claude' : 'You');
  /** Starred to find it again: the tag in the conversation's file, as the computer writes it (stars.js there). */
  const starred = (m) => (m.tags || []).includes('starred');
  /** What a comment is about, when it's some words or several messages (format.js, parseAbout). */
  const aboutOf = (on) => { const w = (on || []).filter((x) => x.q).map((x) => '“' + x.q + '”'); return !on || !on.length ? '' : (on.length > 1 ? 'On ' + on.length + ' messages' + (w.length ? ': ' : '') : '') + w.slice(0, 3).join(', ') + (w.length > 3 ? '…' : ''); };
  const notesOf = (m) => (m.note ? [{ by: 'Note', t: m.note, at: '' }] : []).concat((m.comments || []).map((x) => ({ by: by(x.by), t: x.text, at: x.at || '', raw: /^claude/i.test(x.by || '') ? '' : x.by || '', ab: aboutOf(x.on) })));
  const quote = (c, m) => (D.plain(c, m) || (m.attachments[0] ? m.attachments[0].kind : '')).replace(/\s+/g, ' ').slice(0, 120);
  const jumboRe = /^(?:\p{RI}\p{RI}|\p{Extended_Pictographic}|\p{EMod}|\ufe0f|\u200d)+$/u;
  function jumbo(t) {
    t = String(t).replace(/<a?:\w+:\d+>/g, '😀').replace(/\s/g, '');
    if (!t || t.length > 40 || !/\p{Extended_Pictographic}/u.test(t) || !jumboRe.test(t)) return false;
    try { return Array.from(new Intl.Segmenter().segment(t)).length <= 3; } catch (_) { return t.length <= 8; }
  }
  /** An emoji as they see it where it was sent: Discord's own drawing, say. '' = as this phone draws it. */
  const drawn = (c, p, e) => { const x = /src="\/(emoji\/[^"]+)"/.exec(D.withStyle(D.styleOf(c, p), () => D.emoji(e))); return x ? x[1] : ''; };
  function reactions(c, m) {
    const g = new Map(), p = D.platOf(c, m);
    for (const r of m.reactions) g.set(r.emoji, (g.get(r.emoji) || []).concat(r.by));
    return [...g].map(([e, w]) => { const x = /^<a?:(\w+):(\d+)>$/.exec(e); return { e: x ? ':' + x[1] + ':' : e, id: e, img: x ? 'Emoji/Discord/' + x[2] + (e[1] === 'a' ? '.gif' : '.png') : drawn(c, p, e), n: w.length, me: w.includes('Me') ? 1 : 0, w: w.map((s) => D.who(c, s)) }; });
  }
  const message = (c, m, first, last) => D.withStyle(D.styleOf(c, D.platOf(c, m)), () => message1(c, m, first, last));
  function message1(c, m, first, last) {
    const me = m.sender === 'Me', p = D.platOf(c, m), away = !F.samePlatform(p, F.defaultService(c.meta)), sub = [];
    const o = { k: 'm', id: m.key, i: m.i, me: me ? 1 : 0, s: D.label(c, m.sender), fst: first ? 1 : 0, lst: last ? 1 : 0, p: platOf(p), aw: away ? 1 : 0, tm: D.time(m.time, m.approx) };
    if (first || last) o.a = avatarIn(c, m.sender);
    const at = D.isGroup(c) ? F.participants(c.meta).indexOf(m.sender) : -1; o.hue = (at >= 0 ? at : hash(m.sender)) % 8;
    const orig = m.replyTo != null ? c.byUid.get(m.replyTo) : null;
    if (orig) o.re = { i: orig.i, s: D.label(c, orig.sender), t: line(D.emoji(D.esc(quote(c, orig)))), f: orig.attachments[0] && D.kindOf(orig.attachments[0]) === 'image' ? orig.attachments[0].file : '' };
    else if (m.replyRaw) o.re = { i: -1, s: '', t: line(D.emoji(D.esc(String(m.replyRaw).slice(0, 120)))), f: '' };
    if (m.attachments.length) o.at = m.attachments.map(att);
    if (m.text) { o.b = blocksOf(D.rich(c, m.text, p)); if (jumbo(m.text)) o.j = 1; const ln = m.deleted || m.unsent ? [] : cards(o.b); if (ln.length) { o.ln = ln; if (o.b.length === 1 && o.b[0].k === 'p' && o.b[0].r.length === 1) o.lo = 1; } } else if (!m.attachments.length) o.none = m.unsent ? 'Unsent message' : '(empty)';
    if (m.reactions.length) o.rx = reactions(c, m);
    if (m.scheduled && !m.deleted) sub.push('Not sent yet' + (m.scheduledFor ? ' · for ' + D.day(m.scheduledFor.slice(0, 10)) + ' ' + D.time(m.scheduledFor.slice(11, 16)) : ''));
    if (m.deleted) sub.push(m.scheduled ? 'Deleted before it was sent' : 'Deleted');
    if (m.unsent && m.text) sub.push('Unsent');
    if (m.edited || (m.history || []).length) sub.push('Edited');
    if (m.effect) sub.push('Sent with ' + m.effect);
    const tw = c._twin.get(m.uid);
    if (tw) sub.push('Sent by ' + tw.join(' and ')); else if (away && last && !D.tx) sub.push(p);
    if (m === c._status) sub.push(m.status.replace(/\b([01]?\d|2[0-3]):([0-5]\d)\b/g, (t) => D.time(t.padStart(5, '0'))));
    if (sub.length) o.sub = sub.join(' · ');
    if (m.failed) o.bad = 1; if (m.deleted || m.unsent) o.gone = 1; if (m.scheduled) o.sch = 1; if (starred(m)) o.str = 1;
    const n = notesOf(m); if (n.length) o.cm = n;
    return o;
  }
  const dur = (n) => (n < 60 ? n + ' min' : Math.floor(n / 60) + ' h' + (n % 60 ? ' ' + (n % 60) + ' min' : ''));
  function system(c, m) {
    const x = D.call(m), n = notesOf(m);
    if (!x) return { k: 's', id: m.key, i: m.i, t: m.text || '', tm: D.time(m.time, m.approx), cm: n };
    const len = x.mins || c._callLen.get(m.uid) || 0;
    return { k: 'c', id: m.key, i: m.i, t: (x.missed ? 'Missed ' + (x.video ? 'video ' : '') + 'call' : (x.video ? 'Video call' : 'Call') + (x.ended ? ' ended' : '')) + (len ? ' · ' + dur(len) : ''), miss: x.missed ? 1 : 0, vid: x.video ? 1 : 0, tm: D.time(m.time, m.approx), sum: m.summary ? m.summary.text : '', at: m.attachments.map(att), cm: n };
  }
  /** messages[from … to), with the headings between them */
  /** q: words to highlight */
  let marked = { k: '', re: null }, marking = null;
  function markOf(f, q) { const c = get(f), k = f + '\n' + q + '\n' + (c ? c.messages.length : 0); if (marked.k !== k) { const a = asked(q); marked = { k, re: a.mark(!c || together(c, a)) }; } return marked.re; }
  function rows(f, from, to, fresh, q) { if (q && bare(q).length > 1) D.setMark(marking = markOf(f, q)); try { return rows1(f, from, to, fresh); } finally { D.setMark(marking = null); } }
  function rows1(f, from, to, fresh) {
    const c = named(f); if (!c) return [];
    const ms = c.messages, out = [], skip = (m) => c._twinSkip.has(m.uid) || c._callSkip.has(m.uid);
    const near = (i, step) => { for (let j = i + step; j >= 0 && j < ms.length; j += step) if (!skip(ms[j])) return ms[j]; return null; };
    from = Math.max(0, from); to = Math.min(ms.length, to);
    if (from === 0) {
      const n = new Map(); for (const m of ms) if (m.sender !== 'System') { const p = D.platOf(c, m); n.set(p, (n.get(p) || 0) + 1); }
      const first = ms.find((m) => m.date);
      out.push({ k: 'i', id: 'intro', n: D.nameOf(c), a: avatarOf(c), t: ms.length.toLocaleString('en-NZ') + ' message' + (ms.length === 1 ? '' : 's') + (first ? ' since ' + dateLong(first.date) : ''), ps: n.size > 1 ? [...n].sort((a, b) => b[1] - a[1]).map(([p, k]) => ({ p: platOf(p), n: k.toLocaleString('en-NZ') })) : [] });
    }
    for (let i = from; i < to; i++) {
      const m = ms[i]; if (skip(m)) continue;
      const a = near(i, -1), z = near(i, 1);
      if (i === fresh) out.push({ k: 'n', id: 'new' });
      let rule = a && a.date === m.date && a.sender !== 'System' && i !== fresh ? 1 : 0;      // a line above it, if there are lines: 2 when a long gap is above it too
      if (!a || a.date !== m.date) out.push({ k: 'd', id: 'd' + m.date, t: D.day(m.date), tm: D.time(m.time, m.approx), i });
      else if (gap(a, m) >= 60) { out.push({ k: 't', id: 't' + m.key, t: D.time(m.time, m.approx), i }); if (rule) rule = 2; }
      if (m.sender === 'System') { out.push(system(c, m)); continue; }
      let first = !joins(c, a, m) || i === fresh;
      if (D.tx) {
        const p = D.platOf(c, m), def = F.defaultService(c.meta); let b = null;
        for (let j = i - 1; j >= 0 && j > i - 40; j--) if (!skip(ms[j]) && ms[j].sender !== 'System') { b = ms[j]; break; }
        if (b ? !F.samePlatform(p, D.platOf(c, b)) || (b.date !== m.date && !F.samePlatform(p, def)) : !F.samePlatform(p, def)) { out.push({ k: 'p', id: 'p' + m.key, p: platOf(p), i, ru: (out[out.length - 1] || {}).k === 'd' ? -1 : 0 }); first = true; rule = 0; }
      }
      const o = message(c, m, first, !joins(c, m, z)); o.day = D.day(m.date); o.ru = rule || (/^[dpn]$/.test((out[out.length - 1] || {}).k) ? -1 : 0); out.push(o);      // (-1: straight under a heading)
    }
    return out;
  }
  const dateLong = (s) => new Date(s + 'T12:00').toLocaleDateString('en-NZ', { day: 'numeric', month: 'long', year: 'numeric' });
  /** The message that's drawn for i (copies sent to other apps are drawn once). */
  function shown(f, i) { const c = get(f); while (c && i > 0 && c.messages[i] && (c._twinSkip.has(c.messages[i].uid) || c._callSkip.has(c.messages[i].uid))) i--; return i; }
  function onDate(f, d) { const c = get(f); if (!c || !c.messages.length) return null; let i = c.messages.findIndex((m) => m.date && m.date >= d); if (i < 0) i = c.messages.length - 1; return { i: shown(f, i), exact: c.messages[i].date === d ? 1 : 0, day: D.day(c.messages[i].date) }; }
  /** What's so far through a conversation (0: its start, 1: its end), for the handle that's dragged. */
  function dayAt(f, x) { const c = get(f), n = c ? c.messages.length : 0; if (!n) return null; let i = Math.max(0, Math.min(n - 1, Math.round(x * (n - 1)))); const j = i; while (i < n - 1 && !c.messages[i].date) i++; return { i: shown(f, j), exact: 1, day: c.messages[i].date ? dateLong(c.messages[i].date) : '' }; }
  /** Which days have messages, for the calendar: { 2026-12-01: 14 } */
  function days(f) { const o = {}, c = get(f); if (c) for (const m of c.messages) if (m.date && m.sender !== 'System') o[m.date] = (o[m.date] || 0) + 1; return o; }

  function point(c, m) { const t = m.text || '', eq = c.messages.filter((x) => x.date === m.date && x.time === m.time && x.sender === m.sender && x.text === m.text); return { date: m.date || '', time: m.time || '', sender: m.sender, text: t.slice(0, 200), len: t.length, nth: Math.max(0, eq.indexOf(m)) }; }
  const canReact = (c, m) => { const w = m.sender === 'System' || m.unsent || m.deleted || m.scheduled || m.failed || m.ai || !m.date || !m.time ? null : wayOf(c, m); return w && w !== 'sms' && ways(c).some((x) => x.id === w && x.ok) ? w : null; };
  const plainRef = (c) => (y) => D.plain(c, y);
  const draftOf = (c) => { const d = drafts.get(stem(c.file)); return d && d.versions.length ? { d, v: d.versions[d.versions.length - 1] } : null; };
  const held = (c) => { const x = draftOf(c); return x ? (x.v.reacts || []).map((r) => ({ emoji: F.canonEmoji(r.emoji), ref: r.ref, m: Drafts.findRef(c.messages, r.ref, plainRef(c), true) })) : []; };
  /** Where a message is now, by what it's called. */
  /** Reminders set on any device (remind.js on the PC), for conversations that are here. → [{ f, at, set, ref, phone, n }] */
  const reminders = () => Object.entries(prefs.reminders || {}).filter(([f, r]) => r && convs.has(f) && +r.at > 0).map(([f, r]) => ({ f, at: +r.at, set: +r.set || 0, ref: String(r.ref || ''), phone: r.phone ? 1 : 0, n: D.nameOf(get(f)) }));
  /** What a reminder calls the message it's about, and back again. */
  const refOf = (f, key) => { const i = key ? whereIs(f, key) : -1; return i < 0 ? '' : ref(f, i); };
  function atRef(f, t) { const c = get(f), m = c && t ? Drafts.findRef(c.messages, t, plainRef(c)) : null; return m ? c.messages.indexOf(m) : -1; }
  const whereIs = (f, key) => { const c = named(f); return c ? c.messages.findIndex((m) => m.key === key) : -1; };
  /** What's written about it that can be put right: what's said in a recording, what a picture shows, what a call was about. */
  function fixes(m) {
    const l = []; if (m.deleted) return l;
    for (const a of m.attachments) { const o = att(a); if (o.tr && a.file) l.push({ w: 'transcript', t: o.tr, a: o }); if (o.k === 'image' && a.file && !/\.svg$/i.test(a.file)) l.push({ w: 'description', t: o.ds || '', a: o }); }
    if (D.call(m)) l.push({ w: 'summary', t: m.summary ? m.summary.text : '', a: null });
    return l;
  }
  /**
   * What can still be done with a message of yours where it was sent (the PC app's amend.js has the same rules): { app, edit, gone } or null. Discord: both, any
   * time. iMessage: changed for 15 minutes, unsent for 2, and only when it's just words. Instagram: unsent. The computer looks again before it does anything.
   */
  function canAmend(m, w) {
    if (m.sender !== 'Me' || m.deleted || m.unsent || m.scheduled || m.failed || !w) return null;
    const words = !!String(m.text || '').trim(), min = m.date && /^\d\d:\d\d$/.test(m.time || '') ? (Date.now() - new Date(m.date + 'T' + m.time + ':00')) / 60000 : 1e9, within = (n) => min >= -1 && min < n + 0.9;
    const o = w === 'discord' ? { edit: words, gone: true } : w === 'instagram' ? { edit: false, gone: true } : w === 'imessage' && words && !m.attachments.length ? { edit: within(15), gone: within(2) } : null;
    return o && (o.edit || o.gone) ? { app: w, edit: o.edit ? 1 : 0, gone: o.gone ? 1 : 0 } : null;
  }
  /** Everything about one message: what can be done with it, and what's known about it. */
  function info(f, i) {
    const c = named(f), m = c && c.messages[i]; if (!m) return null;
    const w = canReact(c, m), mine = m.reactions.filter((r) => r.by === 'Me').map((r) => r.emoji), inDraft = held(c).filter((x) => x.m === m).map((x) => x.emoji), any = !!way(c);
    return { i, key: m.key, who: D.who(c, m.sender), me: m.sender === 'Me' ? 1 : 0, when: [m.date ? D.day(m.date) : '', D.time(m.time, m.approx)].filter(Boolean).join(', '), plat: D.platOf(c, m), status: String(m.status || '').replace(/\b(\d\d:\d\d)$/, (t) => D.time(t)), ai: m.ai ? 1 : 0, text: D.plain(c, m), words: quote(c, m), to: point(c, m), way: wayOf(c, m) || '',
      react: w || '', quick: w ? [...new Set(QUICK[w].concat(mine, inDraft))].map((e) => reactionOf(e, c, D.platOf(c, m))) : [], mine, held: inDraft, hasDraft: draftOf(c) ? 1 : 0, reply: m.sender !== 'System' && !m.unsent && !m.scheduled && any ? 1 : 0, comment: m.date ? 1 : 0, star: m.sender === 'System' || m.scheduled ? -1 : starred(m) ? 1 : 0,
      rx: reactions(c, m), links: [...new Set((String(m.text || '').match(/https?:\/\/[^\s<>"]+/g) || []).map((u) => u.replace(/[)\].,!?;:'*_|]+$/, '')))],
      ds: m.attachments.filter((a) => a.description && a.description.text).map((a) => ({ t: a.description.text, by: /claude/i.test(a.description.source) ? 'Described by Claude' : a.description.edited ? 'Your description' : 'Described by AI on your PC' })), was: (m.history || []).slice().reverse().map((v) => ({ t: v.text, by: v.when || '' })), cm: notesOf(m), fix: fixes(m), amend: w === 'discord' && m.sender === 'Me' ? 1 : 0, am: canAmend(m, w), typed: String(m.text || '').replace(EMO, ':$1:') };
  }
  /** The same for several messages chosen together: the last of them, and where the others are (also). */
  function infoOf(f, l) { const ix = [...new Set(l)].sort((a, b) => a - b), x = info(f, ix.pop()), c = named(f); return x && Object.assign(x, { also: ix.map((i) => point(c, c.messages[i])), words: ix.length ? ix.concat(x.i).map((i) => quote(c, c.messages[i])).filter(Boolean).join(' / ').slice(0, 300) : x.words }); }
  /** A message of yours with other words (typed): its own emoji are the ones they were, others the ones you use. '' when nothing's different. */
  const EMO = /<a?:(\w{1,40}):\d{5,25}>/g;
  function amended(f, i, t) { const c = get(f), m = c && c.messages[i]; if (!m) return ''; if (canReact(c, m) !== 'discord') { const x = String(t).replace(/\s+$/, ''); return x === m.text ? '' : x; } const own = new Map([...String(m.text || '').matchAll(EMO)].map((x) => [x[1], x[0]])), s = spell(String(t).replace(/\s+$/, '').replace(SPELT, (x, n) => (n && own.get(n)) || x), 'discord'); return s === m.text ? '' : s; }
  const reactionOf = (e, c, p) => { const x = /^<(a?):(\w+):(\d+)>$/.exec(e); return { id: e, e: x ? ':' + x[2] + ':' : e, img: x ? 'Emoji/Discord/' + x[3] + (x[1] ? '.gif' : '.png') : c ? drawn(c, p, e) : '' }; };
  /**
   * Discord's own emoji (servers' ones) you can write with: those you've used yourself, most used first, then everyone else's here.
   * In the message box they're ":name:", as in Discord; `spell` makes them what Discord wants when it's sent.
   */
  const CUSTOM = /<a?:\w{1,40}:\d{5,25}>/g; let customAt = { k: '', l: [] };
  function customs() {
    const k = S.convs.length + ' ' + S.convs.reduce((n, c) => n + c.messages.length, 0); if (customAt.k === k) return customAt.l;
    const n = new Map(), add = (e, m) => { const x = n.get(e) || [0, 0]; x[m ? 0 : 1]++; n.set(e, x); };
    for (const c of S.convs) for (const m of c.messages) { if (m.text && m.text.includes('<')) for (const e of m.text.match(CUSTOM) || []) add(e, m.sender === 'Me'); for (const r of m.reactions) if (r.emoji[0] === '<') add(r.emoji, r.by === 'Me'); }
    customAt = { k, l: [...n].sort((a, b) => b[1][0] - a[1][0] || b[1][1] - a[1][1]).map(([e, x]) => ({ e, mine: x[0], name: /:(\w+):/.exec(e)[1] })) }; return customAt.l;
  }
  function custom() { const seen = new Set(); return customs().filter((x) => !seen.has(x.name) && seen.add(x.name)).slice(0, 60).map((x) => reactionOf(x.e)); }
  const SPELT = /<a?:\w{1,40}:\d{5,25}>|:(\w{2,32}):/g, called = (n) => (customs().find((x) => x.name === n) || {}).e;
  function spell(t, way) { return way === 'discord' ? t.replace(SPELT, (x, n) => (n && called(n)) || x) : t; }
  /** The same for a draft, where everything else that looks like formatting has to stay as it was typed. */
  function spellDraft(t, way) { let o = '', at = 0; if (way === 'discord') for (const m of t.matchAll(SPELT)) { const e = m[1] && called(m[1]); if (!e) continue; o += Markup.escape(t.slice(at, m.index)) + e; at = m.index + m[0].length; } return o + Markup.escape(t.slice(at)); }
  function emojis(f, i) {
    const c = get(f), m = c && c.messages[i]; if (!m) return { mine: [], theirs: [] }; const w = canReact(c, m), own = (e) => /^<a?:\w+:\d+>$/.test(e), n = new Map(), theirs = [];
    const lk = (x, k) => { for (const y of x.messages.slice(-1500)) for (const r of y.reactions) if (r.by === 'Me') n.set(r.emoji, (n.get(r.emoji) || 0) + k); };
    for (const x of S.convs) lk(x, x === c ? 3 : 1);
    const mine = [...n].sort((a, b) => b[1] - a[1]).map((x) => x[0]).filter((e) => w === 'discord' || !own(e));
    if (w === 'discord') for (const x of c.messages.slice(-800)) for (const e of [...(String(x.text || '').match(/<a?:\w{1,40}:\d{5,25}>/g) || []), ...x.reactions.map((r) => r.emoji).filter(own)]) if (!theirs.includes(e) && !mine.includes(e)) theirs.push(e);
    const p = D.platOf(c, m), as = (e) => reactionOf(e, c, p); return { mine: mine.slice(0, 24).map(as), theirs: theirs.slice(-40).reverse().map(as) };
  }
  /** The first emoji in what was typed, as it's written in the files. */
  function oneEmoji(t) { let l; try { l = [...new Intl.Segmenter().segment(t)].map((x) => x.segment); } catch (_) { l = Array.from(t); } const g = l.find((x) => /\p{Extended_Pictographic}|\p{RI}\p{RI}|\u20e3/u.test(x)); return g ? F.canonEmoji(g) : ''; }

  /* ------------------------------------------------------------ before sending */
  /** When to send something later: when they usually write, the next time it's that (ms), or 0. */
  function around(f) { const c = named(f), h = c && !D.isGroup(c) ? LookBack.usual(c.messages, D.today(), (m) => copied(c, m)) : null; return h == null ? 0 : LookBack.nextHour(h, Date.now()); }
  function thereIs(f) { const c = named(f); return c ? there(c) : null; }
  function review(f, texts, w, reacts, md, pics) {
    const c = get(f); if (!c) return null;
    const b = WAYS[w] ? texts.map((t) => pending(f, md ? t : spell(t, w), md, w).b) : [];      // as they'll see it
    if (md) { texts = texts.map((t) => Markup.toPlain(filesOf(t).text)); if (texts.length) texts = texts.map((t, i) => t.trim() ? t : ''); }
    const rs = (reacts || []).map((r) => ({ emoji: r.emoji, m: c.messages[r.i] })).filter((r) => r.m), only = !texts.length && !pics, online = isOnl(c), cost = !only && !!(WAYS[w] || {}).cost && prefs.avoidSms !== false;
    const max = (WAYS[w] || {}).max, long = texts.some((t) => (max && t.length > max) || unescape(encodeURIComponent(t)).length > 12000);
    const flags = online ? (only ? [] : onlFlags(texts)).concat(onlRxFlags(rs.map((r) => ({ emoji: r.emoji, text: D.plain(c, r.m), theirs: r.m.sender !== 'Me' })), only, only && onlAsked(c))) : [], lead = only ? ONL_ASK_RX : ONL_ASK;
    return { online: online ? 1 : 0, cost: cost ? 1 : 0, long: long ? 'That’s longer than ' + WAYS[w].label + ' allows' : '', wait: Math.max(online ? onlWait(texts, c.meta) : 0, cost ? 10 : 0), lead: online ? lead[Math.floor(Math.random() * lead.length)] : '', flags, short: convShort(c), there: there(c), texts, b, reacts: rs.map((r) => Object.assign(reactionOf(r.emoji, c, D.platOf(c, r.m)), { who: D.who(c, r.m.sender), words: quote(c, r.m) })) };
  }
  /** Which of these (sent from here) have arrived in the conversation. mine: [{ id, app, text, md, reply, n0, at, state, ended, lost }] → those to take away, with the files that came: [{ id, f }] */
  function settle(f, mine) {
    const c = get(f); if (!c) return [];
    const norm = (t) => t.replace(/<a?:(\w+):\d+>/g, ':$1:').replace(/\s+/g, ' ').trim(), used = new Set(), gone = [];
    for (const x of mine) {
      if (x.state === 'failed' && !x.lost) continue;
      const own = x.md ? filesOf(x.text) : { files: [], text: x.text }; if (own.files.length) { x.pics = own.files.length; x.text = own.text; }
      const t = norm(x.app === 'discord' && !x.md ? RichText.discordPlain(x.text) : x.md ? Markup.toPlain(x.text) : x.text), from = Math.max(0, Math.min(x.n0, c.messages.length - 60));
      const i = c.messages.findIndex((m, k) => k >= from && !used.has(k) && m.sender === 'Me' && !m.deleted && !m.scheduled && wayOf(c, m) === x.app && (!x.pics || m.attachments.length >= x.pics) && (norm(x.pics && !m.text ? '' : D.plain(c, m)) === t || (x.reply && norm(D.plain(c, m)).endsWith(t))) && (k >= x.n0 || Date.parse(m.date + 'T' + (m.time || '00:00')) > x.at - 90000));
      if (i >= 0) { used.add(i); gone.push({ id: x.id, f: c.messages[i].attachments.map((a) => a.file || '').filter(Boolean) }); } else if (x.state === 'sent' && Date.now() - x.ended > 15 * 60000) gone.push({ id: x.id, f: [] });
    }
    return gone;
  }
  /** How something on its way is drawn. */
  function pending(f, text, md, app) { const c = get(f); if (!c) return null; if (md) text = inWords(text); const p = WAYS[app].plat; return { b: D.withStyle(D.styleOf(c, p), () => blocksOf(D.rich(c, md ? Markup.toDiscord(text) : text, md || app === 'discord' ? 'Discord' : ''))), j: jumbo(text) ? 1 : 0, p: platOf(p), l: WAYS[app].label, a: avatarIn(c, 'Me'), s: D.label(c, 'Me') }; }

  /* ------------------------------------------------------------ search */
  const hay = (c) => c._hay || (c._hay = c.messages.map((m) => [D.plain(c, m), ...m.attachments.map((a) => [/^[\d:.]+$/.test(a.desc || '') ? '' : a.desc, said(a.transcript).replace(/[\[\]{}]/g, ''), a.description && a.description.text].filter(Boolean).join(' ')), m.summary ? m.summary.text : ''].filter(Boolean).join(' · ').replace(/\s+/g, ' ').normalize('NFC')));
  /* Small differences don't matter: capitals, accents and macrons, curly or straight quotes, kinds of dash. Several words are
   * looked for together first; if they're nowhere like that, all of them in any order. In "double quotes" only together. */
  const LIKE = { a: 'àáâãäåāăą', c: 'çćč', d: 'ďđ', e: 'èéêëēėęě', g: 'ğģ', i: 'ìíîïīįı', l: 'ľł', n: 'ñńň', o: 'òóôõöøōő', r: 'ř', s: 'śšş', t: 'ťţ', u: 'ùúûüūůűų', y: 'ýÿ', z: 'źżž', "'": '‘’‛ʼ´`′', '"': '“”„‟″', '-': '‐‑‒–—−' };
  const bare = (q) => String(q || '').normalize('NFKD').replace(/[\u0300-\u036f\ufe0f]/g, '').replace(/[‘’‛ʼ´`′]/g, "'").replace(/[“”„‟″]/g, '"').replace(/[‐‑‒–—−]/g, '-').toLowerCase().replace(/\s+/g, ' ').trim();
  const pattern = (w) => Array.from(w).map((ch) => (ch === ' ' ? '\\s+' : LIKE[ch] ? '[' + ch + LIKE[ch] + ']' : ch.replace(/[.*+?^${}()|[\]\\\/]/g, '\\$&'))).join(''), reOf = (w) => new RegExp(pattern(w), 'gi');
  /** What was typed → { one: [together], all: [each word] or null, mark(together): what to highlight } */
  function asked(q) {
    const f = bare(q), quoted = /^"(.+)"$/.exec(f), p = quoted ? quoted[1].trim() : f, w = quoted ? [] : [...new Set(p.split(' ').map((x) => x.replace(/^[.,;:!?]+|[.,;:!?]+$/g, '')).filter(Boolean))];
    return { one: [reOf(p)], all: w.length > 1 ? w.map(reOf) : null, mark: (together) => (together || w.length < 2 ? reOf(p) : new RegExp(w.slice().sort((a, b) => b.length - a.length).map(pattern).join('|'), 'gi')) };
  }
  /** Where all of these are in a text, or null. */
  function spot(l, t) { let first = null; for (const re of l) { re.lastIndex = 0; const m = re.exec(t); if (!m) return null; if (!first) first = m; } return first; }
  const together = (c, a) => !a.all || hay(c).some((t, i) => !c._twinSkip.has(c.messages[i].uid) && spot(a.one, t));
  function find1(c, l, most, fits) {
    const out = [], t = hay(c);
    for (let i = t.length - 1; i >= 0 && out.length < most; i--) { const y = c.messages[i]; if (c._twinSkip.has(y.uid) || (fits && !fits(c, y))) continue; if (!l) { out.push({ c, i, at: 0, n: 0, t: t[i] || (y.unsent ? 'Unsent' : 'Attachment') }); continue; } const m = spot(l, t[i]); if (m) out.push({ c, i, at: m.index, n: m[0].length, t: t[i] }); }
    return out;
  }
  function hit(x, name) {
    const from = Math.max(0, x.at - 40), m = x.c.messages[x.i], s = x.t;
    return { f: x.c.file, i: x.i, n: name ? D.nameOf(x.c) : D.who(x.c, m.sender), a: avatarOf(name ? x.c : { file: x.c.file, meta: x.c.meta }), t: D.short(m), who: name && m.sender !== 'System' ? D.who(x.c, m.sender) : '', b: (from ? '…' : '') + s.slice(from, x.at), h: s.slice(x.at, x.at + x.n), z: s.slice(x.at + x.n, x.at + 140) };
  }
  /** Several messages as plain words, to paste somewhere else. */
  function copy(f, is) {
    const c = get(f), out = []; let d = '', s = '';
    for (const i of is.slice().sort((a, b) => a - b)) {
      const m = c && c.messages[i]; if (!m) continue; const t = D.plain(c, m) || m.attachments.map((a) => '[' + a.kind + (a.desc ? ': ' + a.desc : '') + ']').join('\n'); if (!t) continue;
      if (m.date !== d) { out.push((out.length ? '\n' : '') + D.day(m.date)); d = m.date; s = ''; }
      const who = m.sender === 'System' ? '' : D.who(c, m.sender); out.push((who && who !== s ? who + (m.time ? ' (' + D.time(m.time, m.approx) + ')' : '') + ': ' : '') + t); s = who;
    }
    return is.length === 1 ? D.plain(c, c.messages[is[0]]) : out.join('\n');
  }
  /* ------------------------------------------------------------ a conversation as a page of its own, to keep, print or give someone */
  /** It may be given to someone, so only these go in: names, times, words, pictures, reactions, replies, calls. Never comments, notes,
   *  summaries, transcripts, descriptions or what an edited message said before; deleted and unsent ones only when asked (gone). */
  function pageList(f, o) {
    const c = named(f); if (!c) return [];
    return c.messages.filter((m) => m.date && !m.scheduled && (!o.from || m.date >= o.from) && (!o.to || m.date <= o.to) && (o.gone || !(m.deleted || m.unsent)) && !c._twinSkip.has(m.uid) && !c._callSkip.has(m.uid));
  }
  const pageCount = (f, o) => pageList(f, o).length;
  /** → { html, n, range, pics: [files], emos: [files] }: a picture is src="pic:N", an emoji of Discord's own the class eN, whose picture goes where the CSS says EMOJI. */
  function page(f, o) {
    const c = named(f), list = pageList(f, o), pics = [], emos = [], E = D.esc, day = (d) => new Date(d + 'T12:00').toLocaleDateString('en-NZ', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
    const nameOf = (s) => (s === 'Me' ? myName() || 'Me' : D.label(c, s));
    const run = (r) => {
      let t = E(r.t);
      if (r.e && !/^emoji\//.test(r.e)) { let n = emos.indexOf(r.e); if (n < 0) n = emos.push(r.e) - 1; t = '<img class="e e' + n + '" alt="' + E(r.t) + '">'; }
      if (r.c) t = '<span class="md-code">' + t + '</span>'; if (r.b) t = '<b>' + t + '</b>'; if (r.i) t = '<i>' + t + '</i>'; if (r.u) t = '<u>' + t + '</u>'; if (r.s) t = '<s>' + t + '</s>'; if (r.sp) t = '<span class="md-spoiler">' + t + '</span>'; if (r.m) t = '<span class="mention">' + t + '</span>';
      return r.a && /^(https?:|mailto:)/i.test(r.a) ? '<a rel="noreferrer" href="' + E(r.a) + '">' + t + '</a>' : t;
    };
    const runs = (l) => (l || []).map(run).join(''), blocks = (l) => l.map((b) => (b.k === 'q' ? '<div class="md-quote">' + blocks(b.b) + '</div>' : b.k === 'li' ? '<div style="margin-left:' + (b.d || 0) * 1.3 + 'em">' + E(b.n) + ' ' + runs(b.r) + '</div>' : '<div' + (b.k === 'p' ? '' : ' class="md-' + (b.k === 'code' ? 'pre' : b.k) + '"') + '>' + runs(b.r) + '</div>')).join('');
    let body = '', d = '', who = null, last = null; const close = () => { if (who !== null) body += '</div>'; who = null; };
    for (const m of list) {
      if (m.date !== d) { close(); d = m.date; body += '<h2>' + E(day(d)) + '</h2>'; }
      const at = m.time ? '<span class="t">' + E(D.time(m.time, m.approx)) + '</span>' : '';
      if (m.sender === 'System') { close(); const x = D.call(m), s = system(c, m); body += '<div class="call">' + (x ? '📞 ' + E(s.t) + (x.by && !x.missed ? ' · ' + E(nameOf(x.by)) : '') : E(m.text)) + ' ' + at + '</div>'; continue; }
      if (who !== m.sender || (last && gap(last, m) > 20)) { close(); who = m.sender; body += '<div class="g' + (who === 'Me' ? ' me' : '') + '"><div class="who">' + E(nameOf(who)) + at + '</div>'; }
      last = m; body += '<div class="m' + (m.deleted || m.unsent ? ' gone' : '') + '">';
      const to = m.replyTo != null ? c.byUid.get(m.replyTo) : null; if (to && (o.gone || !(to.deleted || to.unsent))) body += '<div class="re">' + E(nameOf(to.sender)) + ': ' + runs(line(D.emoji(E(quote(c, to))))) + '</div>';
      for (const a of m.attachments) {
        const k = D.kindOf(a); if (a.kind === 'link') continue;
        if (o.pics && a.file && k === 'image') { body += '<img class="p" alt="" src="pic:' + (pics.push(a.file) - 1) + '">'; continue; }
        const len = /\b\d+:\d\d\b/.exec(a.desc || ''); body += '<div class="a">[' + E(a.kind || 'attachment') + (len && /voice|audio/.test(a.kind) ? ', ' + len[0] : '') + ']</div>';
      }
      if (m.text) body += '<div class="x' + (jumbo(m.text) ? ' big' : '') + '">' + blocks(blocksOf(D.rich(c, m.text, D.platOf(c, m)))) + '</div>';
      if (m.reactions.length) body += '<div class="r">' + m.reactions.map((r) => runs(line(D.emoji(E(r.emoji)))) + ' ' + E(nameOf(r.by))).join(' · ') + '</div>';
      const s = [m.unsent ? 'Unsent' : m.deleted ? 'Deleted' : '', m.edited ? 'Edited' : '', m.failed ? 'Not delivered' : ''].filter(Boolean).join(' · '); if (s) body += '<div class="s">' + s + '</div>';
      body += '</div>';
    }
    close();
    const a = list[0], z = list[list.length - 1], range = a ? dateLong(a.date) + (a.date === z.date ? '' : ' to ' + dateLong(z.date)) : '', name = D.nameOf(c), now = new Date();
    return { n: list.length, range, name, pics, emos, html: '<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; img-src data:; style-src \'unsafe-inline\'"><title>' + E(name) + '</title><style>' + PAGE_CSS + '/*EMOJI*/</style></head><body><main><h1>' + E(name) + '</h1><p class="range">' + E(range) + ' · ' + list.length.toLocaleString('en-NZ') + ' message' + (list.length === 1 ? '' : 's') + '</p>' + body + '<footer>Saved from Messages on ' + E(dateLong(now.getFullYear() + '-' + String(now.getMonth() + 1).padStart(2, '0') + '-' + String(now.getDate()).padStart(2, '0'))) + '</footer></main></body></html>\n' };
  }
  /** Your own notes about people. */
  function inNotes(w, cs) {
    let out = [];
    for (const l of [w.one, w.all]) if (l && !out.length) for (const c of cs) {
      const all = c.notes.flatMap((g) => g.entries.map((e) => ({ g: g.name, d: e.date || '', t: e.title || '', x: e.text || '' }))); if (c.meta.notes) all.push({ g: 'About', d: '', t: '', x: c.meta.notes });
      for (const e of all) { const s = ((e.t ? e.t + ': ' : '') + e.x).replace(/\s+/g, ' ').normalize('NFC'), m = spot(l, s); if (m) { const from = Math.max(0, m.index - 40); out.push({ f: c.file, i: -1, n: D.nameOf(c), a: avatarOf(c), t: e.d ? D.day(e.d) : '', who: e.g, b: (from ? '…' : '') + s.slice(from, m.index), h: m[0], z: s.slice(m.index + m[0].length, m.index + 140), k: e.d }); } }
    }
    return out.sort((a, b) => (a.k < b.k ? 1 : a.k > b.k ? -1 : 0)).slice(0, 30).map(({ k, ...x }) => x);
  }
  /** Everywhere. who: 'me' or 'them'; kind: one of FIND_KINDS. With either, words aren't needed, and only messages are looked for. */
  function search(q, who, kind) {
    if (who || kind) {
      const fits = (c, m) => (kind === 'calls' || (m.sender !== 'System' && (!who || (who === 'me') === (m.sender === 'Me')))) && (!kind || hasKind(c, m, kind)), w = bare(q).length > 1 ? asked(q) : null, k = (x) => { const m = x.c.messages[x.i]; return (m.date || '') + (m.time || ''); }; let l = [];
      for (const y of w ? [w.one, w.all] : [null]) if ((y || !w) && !l.length) for (const c of S.convs) l = l.concat(find1(c, y, 101, fits));
      l.sort((a, b) => (k(a) < k(b) ? 1 : k(a) > k(b) ? -1 : 0)); return { people: [], hits: l.slice(0, 100).map((x) => hit(x, true)), more: l.length > 100 ? 1 : 0, notes: [] };
    }
    if (!q.trim()) return { people: [], hits: [], more: 0, notes: [] };
    const w = asked(q), cs = S.convs.slice().sort(newest);
    const people = cs.filter((c) => [D.nameOf(c), c.meta.nickname, c.meta.first_name, c.meta.surname, c.meta.participants, c.meta.phone, c.meta.email].some((n) => n && spot(w.all || w.one, n)));
    let hits = [];
    if (bare(q).length > 1) { for (const l of [w.one, w.all]) if (l && !hits.length) for (const c of cs) hits = hits.concat(find1(c, l, 60)); const k = (x) => { const m = x.c.messages[x.i]; return (m.date || '') + (m.time || ''); }; hits.sort((a, b) => (k(a) < k(b) ? 1 : -1)); }
    return { people: people.slice(0, 12).map(row), hits: hits.slice(0, 100).map((x) => hit(x, true)), more: hits.length > 100 ? 1 : 0, notes: bare(q).length > 1 ? inNotes(w, cs) : [] };
  }
  /* The PC's filters: who sent it and what's in it, with words or without. */
  const FIND_KINDS = [['pictures', 'Pictures'], ['videos', 'Videos'], ['voice', 'Voice messages'], ['links', 'Links'], ['files', 'Files'], ['calls', 'Calls'], ['reacted', 'With a reaction'], ['replies', 'Replies'], ['comments', 'With a comment'], ['starred', 'Starred'], ['edited', 'Edited'], ['deleted', 'Deleted']];
  /** By which app, as on the PC (findApps in actions.js): 'app:Discord'. */
  const appOf = (c, m) => { const p = D.platOf(c, m) || F.defaultService(c.meta); return /^(SMS|MMS|RCS)$/i.test(p) ? 'Text message' : p; };
  function appKinds(c) {
    const n = new Map(); for (const m of c.messages) if (m.sender !== 'System') { const a = appOf(c, m); n.set(a, (n.get(a) || 0) + 1); }
    return n.size < 2 ? [] : [...n].sort((a, b) => b[1] - a[1]).map(([a]) => ({ id: 'app:' + a, t: 'By ' + (a === 'Text message' ? 'text message' : a) }));
  }
  /** Every app there is, for the search of everything: the one with the most conversations first. */
  function apps() {
    const n = new Map(); for (const c of S.convs) for (const a of new Set(c.messages.filter((m) => m.sender !== 'System').map((m) => appOf(c, m)))) n.set(a, (n.get(a) || 0) + 1);
    return n.size < 2 ? [] : [...n].sort((a, b) => b[1] - a[1]).map(([a]) => ({ id: 'app:' + a, t: 'By ' + (a === 'Text message' ? 'text message' : a) }));
  }
  function hasKind(c, m, k) {
    if (k.startsWith('app:')) return m.sender !== 'System' && appOf(c, m) === k.slice(4);
    const at = (x) => m.attachments.some((a) => D.kindOf(a) === x);
    switch (k) {
      case 'pictures': return at('image'); case 'videos': return at('video'); case 'voice': return at('audio') && m.sender !== 'System'; case 'files': return at('file'); case 'links': return /https?:\/\//i.test(m.text || '');
      case 'calls': return m.sender === 'System' && /^📞/.test(m.text || '') && !c._callSkip.has(m.uid); case 'reacted': return m.reactions.length > 0; case 'replies': return m.replyTo != null || !!m.replyRaw; case 'comments': return (m.comments || []).length > 0; case 'starred': return starred(m);
      case 'edited': return !!m.edited || (m.history || []).length > 0; case 'deleted': return !!m.deleted || !!m.unsent; default: return true;
    }
  }
  /** What there is to choose from here: only what this conversation has. */
  function filters(f) {
    const c = get(f); if (!c) return null; const n = new Map();
    for (const m of c.messages) if (m.sender !== 'System' && !c._twinSkip.has(m.uid)) n.set(m.sender, (n.get(m.sender) || 0) + 1);
    return { who: [...n.keys()].sort((a, b) => (b === 'Me') - (a === 'Me') || n.get(b) - n.get(a)).map((id) => ({ id, t: id === 'Me' ? 'You' : D.who(c, id) })), kinds: FIND_KINDS.filter(([k]) => c.messages.some((m) => hasKind(c, m, k))).map(([id, t]) => ({ id, t })).concat(appKinds(c)) };
  }
  function find(f, q, who, kind) {
    const c = get(f), words = bare(q); if (!c || (words.length < 2 && !who && !kind)) return [];
    const a = words.length > 1 ? asked(q) : null, l = a && (together(c, a) ? a.one : a.all), t = hay(c), out = [];
    for (let i = t.length - 1; i >= 0 && out.length < 300; i--) {
      const m = c.messages[i]; if (c._twinSkip.has(m.uid) || (who && m.sender !== who) || (kind && !hasKind(c, m, kind))) continue;
      if (!l) { out.push(hit({ c, i, at: 0, n: 0, t: t[i] || (m.unsent ? 'Unsent' : 'Attachment') }, false)); continue; }
      const x = spot(l, t[i]); if (x) out.push(hit({ c, i, at: x.index, n: x[0].length, t: t[i] }, false));
    }
    return out;
  }

  /* ------------------------------------------------------------ details */
  const text = (t) => blocksOf(D.text(String(t || '')).replace(/\n/g, '<br>'));
  function details(f) {
    const c = get(f); if (!c) return null; const m = c.meta, g = D.isGroup(c), kv = [], add = (k, v, u) => { if (v) kv.push({ k, v: String(v), u: u || '' }); };
    if (!g) add('Nickname', m.nickname);
    for (const p of String(m.phone || '').split(',').map((s) => s.trim()).filter(Boolean)) add('Phone', p, 'tel:' + p.replace(/[^\d+]/g, ''));
    for (const e of String(m.email || '').split(',').map((s) => s.trim()).filter(Boolean)) add('Email', e, 'mailto:' + e);
    add('Birthday', /^\d{4}-\d\d-\d\d$/.test(m.birthday || '') ? dateLong(m.birthday) : m.birthday);
    { const x = g ? null : there(c); if (x) add('Their time', x.t + ' · ' + x.off); }
    for (const a of F.accounts(m)) if (a.handle && a.handle !== 'group') add(a.platform, a.handle, a.platform === 'Discord' && /^\d{15,}$/.test(a.id || '') ? 'https://discord.com/users/' + a.id : a.platform === 'Instagram' && /^[\w.]+$/.test(a.handle) ? 'https://ig.me/m/' + a.handle : '');
    const when = (s) => s.replace(/^(\d{4}-\d\d-\d\d)(?: (\d\d:\d\d))?/, (_, d, t) => D.day(d) + (t ? ' ' + D.time(t) : ''));
    if (g) { add('Made', m.created && when(m.created)); add('Owner', m.owner); add('Admins', m.admins); }
    const f1 = c.messages.find((x) => x.date); add('Messages', c.messages.length.toLocaleString('en-NZ') + (f1 ? ' since ' + new Date(f1.date + 'T12:00').toLocaleDateString('en-NZ', { month: 'long', year: 'numeric' }) : ''));
    return { f, n: D.nameOf(c), a: avatarOf(c), o: ring(c), g: g ? 1 : 0, kv, about: m.notes ? text(m.notes) : [], people: g ? F.participants(m).map((n) => { const p = D.member(c, n); return { n: D.who(c, n), was: p && D.nameOf(p) !== n ? n : '', a: avatarIn(c, n), f: p ? p.file : '' }; }) : [], log: String(m.member_log || '').split('\n').filter((x) => x.trim()).reverse().map(when),
      photos: F.photoList(m), groups: c.notes.map((n) => n.name), notes: noteGroups(c), aboutT: String(m.notes || ''), born: String(m.birthday || ''), zone: String(m.time_zone || ''), onl: F.onlineOnly(m) ? 1 : 0, close: F.isClose(m) ? 1 : 0, timer: F.responseTime(m) ? 1 : 0, within: F.replyWithin(m), pics: pics(f).length, links: links(f).length, files: files(f).length };
  }
  const noteGroups = (c) => c.notes.filter((n) => n.entries.length || n.desc).map((n) => ({ n: n.name, d: n.desc || '', e: n.entries.map((e) => ({ t: e.title || (e.date ? D.day(e.date) : 'Note'), d: e.title && e.date ? D.day(e.date) : '', b: text(e.text), was: { group: n.name, date: e.date || '', time: e.time || '', title: e.title || '', text: e.text || '' } })) }));
  /** What you've written about yourself (Data/Me.md; me.js on the computer). */
  let mine = null;
  const ABOUT_ME = [['notes', 'About you', 1], ['writing', 'How you write', 1], ['full_name', 'Full name'], ['nickname', 'Nicknames'], ['pronouns', 'Pronouns'], ['birthday', 'Birthday'], ['location', 'Where you live'], ['work', 'Work or study'], ['phone', 'Phone numbers'], ['email', 'Email addresses']];
  function loadMe(t) { try { mine = t ? F.parse(t, {}) : null; } catch (_) { mine = null; } }
  function you() {
    const m = mine ? mine.meta : {}, c = mine || { notes: [] };
    return { fields: ABOUT_ME.map(([k, l, long]) => { const v = String(m[k] || '').trim(); return { k, l, v, s: k === 'birthday' && /^\d{4}-\d\d-\d\d$/.test(v) ? dateLong(v) : v, long: long || 0, b: long && v ? text(v) : [] }; }), groups: c.notes.map((n) => n.name), notes: noteGroups(c) };
  }
  /** Those of one conversation, or with no name those of all of them. */
  function pics(f) {
    if (f === '') return S.convs.flatMap((c) => pics1(c).map((x) => { const m = c.messages[x.i], me = m.sender === 'Me', g = D.isGroup(c); x.c = c.file; if (me) x.who = 'You to ' + D.nameOf(c); else if (g) x.who += ' in ' + D.nameOf(c); return [(m.date || '') + ' ' + (m.time || ''), x]; })).sort((a, b) => (a[0] < b[0] ? 1 : a[0] > b[0] ? -1 : 0)).map((x) => x[1]);
    return pics1(get(f));
  }
  function pics1(c) {
    const out = [], mo = new Map(), month = (d) => { const k = (d || '').slice(0, 7); if (!mo.has(k)) mo.set(k, k ? new Date(k + '-15T12:00').toLocaleDateString('en-NZ', { month: 'long', year: 'numeric' }) : 'No date'); return mo.get(k); }; if (!c) return out;
    for (let i = c.messages.length - 1; i >= 0; i--) { const m = c.messages[i]; if (c._twinSkip.has(m.uid)) continue; for (const a of m.attachments) { const k = D.kindOf(a); if (k === 'image' || k === 'video') out.push({ f: a.file, i, m: month(m.date), v: k === 'video' ? 1 : 0, who: D.who(c, m.sender), t: [D.day(m.date), D.time(m.time, m.approx)].filter(Boolean).join(', '), d: (a.description && a.description.text) || a.desc || '' }); } }
    return out;
  }
  /**
   * Every picture, recording, video, sticker and emoji the conversations have, and how much each one matters: a, its age in days, counted
   * as less for people you only know online and as more for groups. The lowest come first. k: p picture, v video, s sound, e emoji or sticker, f file
   */
  function media() {
    const all = new Map(), now = Date.now(), put = (f, k, a) => { if (!f) return; const x = all.get(f); if (!x) all.set(f, { f, k, a: Math.round(a * 10) / 10 }); else if (a < x.a) x.a = Math.round(a * 10) / 10; };
    if (prefs.myPhoto) put(prefs.myPhoto, 'p', 0);
    for (const c of S.convs) {
      const much = isOnl(c) || isClose(c) ? 0.4 : D.isGroup(c) ? 1.4 : 1, days = (m) => (m.date ? Math.max(0, now - Date.parse(m.date + 'T12:00')) / 86400000 : 900) * much, last = c.last ? days(c.last) : 400, away = hidden(c) ? 200 : 0;
      put(c.meta.photo, 'p', Math.min(3, last / 20) + away / 10); for (const f of F.photoList(c.meta)) put(f, 'p', 120 + last + away);
      for (const m of c.messages) {
        const d = days(m) + away;
        for (const a of m.attachments) { const k = D.kindOf(a); put(a.file, k === 'image' ? 'p' : k === 'video' ? 'v' : k === 'audio' ? 's' : k === 'sticker' || k === 'lottie' ? 'e' : 'f', d); }
        if (m.text && m.text.includes('<')) for (const x of m.text.matchAll(/<(a?):\w{1,40}:(\d{5,25})>/g)) put('Emoji/Discord/' + x[2] + (x[1] ? '.gif' : '.png'), 'e', d / 4);
        for (const r of m.reactions) if (r.emoji[0] === '<') { const x = /^<(a?):\w+:(\d+)>$/.exec(r.emoji); if (x) put('Emoji/Discord/' + x[2] + (x[1] ? '.gif' : '.png'), 'e', d / 4); }
      }
    }
    return [...all.values()].sort((x, y) => x.a - y.a);
  }
  /** Voice messages, recordings of calls, and files: the newest first. */
  function files(f) {
    const c = get(f), out = []; if (!c) return out;
    for (let i = c.messages.length - 1; i >= 0; i--) { const m = c.messages[i]; if (c._twinSkip.has(m.uid)) continue; for (const a of m.attachments) { const k = D.kindOf(a); if ((k === 'audio' || k === 'file') && a.file) out.push({ i, a: att(a), who: m.sender === 'System' ? 'A call' : D.who(c, m.sender), t: [D.day(m.date), D.time(m.time, m.approx)].filter(Boolean).join(', ') }); } }
    return out;
  }
  function links(f) {
    const c = get(f), out = [], had = new Set(), dec = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } }; if (!c) return out;
    for (let i = c.messages.length - 1; i >= 0; i--) { const m = c.messages[i]; if (m.unsent || m.deleted) continue; for (let u of String(m.text || '').match(/https?:\/\/[^\s<>"]+/g) || []) { u = u.replace(/[)\].,!?;:'*_|]+$/, ''); const x = /^https?:\/\/([^/?#]+)([^#]*)/.exec(u); if (!x || had.has(u)) continue; had.add(u); out.push({ u, i, h: x[1].replace(/^www\./, ''), r: dec(x[2]).replace(/^\/$/, ''), who: D.who(c, m.sender), t: D.day(m.date) }); } }
    return out;
  }
  /** How much you've talked, by month and by app, when in the day, who starts, how soon each of you usually replies, and this day in earlier months and years. */
  const DAYMS = 86400000, middle = (l) => { const a = l.slice().sort((x, y) => x - y), h = a.length >> 1; return a.length % 2 ? a[h] : (a[h - 1] + a[h]) / 2; };
  const long = (n) => (n < 1 ? 'under a minute' : n < 60 ? Math.round(n) + ' min' : n < 600 ? dur(Math.round(n)) : n < 2880 ? Math.round(n / 60) + ' h' : Math.round(n / 1440) + ' days');
  function ago(t, n) { const y = +t.slice(0, 4), m = +t.slice(5, 7) - 1 - n, last = new Date(y, m + 1, 0), d = new Date(last.getFullYear(), last.getMonth(), Math.min(+t.slice(8, 10), last.getDate())); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); }
  function activity(f) {
    const c = get(f); if (!c) return null; const mo = new Map(), pl = new Map(), hr = new Array(24).fill(0), g = D.isGroup(c); let me = 0, them = 0, last = null, calls = 0, callMins = 0;
    const starts = [0, 0], gaps = [[], []], days = new Map(), now = new Date(), today = now.getFullYear() + '-' + String(now.getMonth() + 1).padStart(2, '0') + '-' + String(now.getDate()).padStart(2, '0');
    const back = new Map(); for (const k of [1, 3, 6]) back.set(ago(today, k), { k }); for (let k = 12; k <= 240; k += 12) back.set(ago(today, k), { k });
    for (const m of c.messages) {
      if (!m.date || m.scheduled || c._twinSkip.has(m.uid)) continue;
      if (m.sender === 'System') { const x = D.call(m); if (x && !c._callSkip.has(m.uid)) { calls++; callMins += x.mins || c._callLen.get(m.uid) || 0; last = null; } continue; }      // what's said after a call isn't a reply to what came before it
      const w = m.sender === 'Me' ? 0 : 1, k = m.date.slice(0, 7), o = mo.get(k) || [0, 0]; o[w]++; if (w) them++; else me++; mo.set(k, o);
      days.set(m.date, (days.get(m.date) || 0) + 1); const p = D.platOf(c, m); pl.set(p, (pl.get(p) || 0) + 1);
      const b = back.get(m.date); if (b && !m.deleted && !m.unsent) { if (b.i == null) Object.assign(b, { i: m.i, d: m.date, n: 0, t: '', s: '' }); b.n++; const t = D.plain(c, m).replace(/\s+/g, ' '); if (t.length <= 160 && t.length > b.t.length && !/^https?:\S+$/.test(t)) { b.t = t; b.s = D.who(c, m.sender); } }
      if (!m.time) continue; hr[+m.time.slice(0, 2)]++;
      const at = Date.parse(m.date + 'T' + m.time + ':00Z'); if (!last || at - last.at >= 6 * 3600000) starts[w]++;
      if (last && last.who !== m.sender && at >= last.at && at - last.at < 3 * DAYMS) gaps[w].push((at - last.at) / 60000);
      last = { at, who: m.sender };
    }
    let run = 0, best = 0, prev = 0, top = null; for (const d of [...days.keys()].sort()) { const t = Date.parse(d + 'T00:00:00Z'), n = days.get(d); run = t - prev === DAYMS ? run + 1 : 1; prev = t; best = Math.max(best, run); if (!top || n > top.n) top = { d, n }; }
    const other = g ? 'Everyone else' : convShort(c), facts = [], fact = (k, v) => facts.push({ k, v, u: '' });
    const reply = (l) => (l.length >= 5 ? long(middle(l)) : '–');
    if (starts[0] + starts[1] > 3) fact('Who starts', 'You ' + Math.round(100 * starts[0] / (starts[0] + starts[1])) + '% · ' + other + ' ' + Math.round(100 * starts[1] / (starts[0] + starts[1])) + '%');
    if (!g && (gaps[0].length >= 5 || gaps[1].length >= 5)) { fact('You usually reply in', reply(gaps[0])); fact(other + ' usually replies in', reply(gaps[1])); }
    if (days.size > 1) fact('Days with messages', days.size.toLocaleString('en-NZ')); if (best > 2) fact('Most days in a row', best.toLocaleString('en-NZ')); if (top && days.size > 1) fact('Busiest day', dateLong(top.d) + ' · ' + top.n.toLocaleString('en-NZ'));
    if (calls) fact('Calls', calls.toLocaleString('en-NZ') + (callMins ? ' · ' + dur(callMins) : ''));
    return { me, them, them_: other, months: [...mo].map(([k, v]) => ({ m: k, me: v[0], them: v[1] })), hours: hr, plats: [...pl].sort((a, b) => b[1] - a[1]).map(([p, n]) => ({ p: platOf(p), n })), facts,
      back: [...back.values()].filter((b) => b.i != null).map((b) => ({ i: b.i, t: b.k < 12 ? b.k + ' month' + (b.k > 1 ? 's' : '') + ' ago' : b.k / 12 + ' year' + (b.k > 12 ? 's' : '') + ' ago', d: dateLong(b.d), n: b.n, who: b.s, w: b.t })) };
  }

  /* ------------------------------------------------------------ drafts */
  const isMd = (d) => d.meta.markup === 'messages';
  // 1.13: pictures and files in a draft are lines at the start of its message (Drafts.filesOf); pre: those lines, to put them back
  const filesOf = (t) => { const x = Drafts.filesOf(t); return { files: x.files.map((p) => ({ f: p.path, n: p.name })), text: x.text, pre: Drafts.withFiles(x.files, '') }; };
  const inWords = (t) => { const x = Drafts.filesOf(t); return x.files.length ? x.files.map((p) => '[' + p.name + ']').concat(x.text.trim() ? [x.text] : []).join(' ') : x.text; };
  function draftText(d, t) { if (!isMd(d)) return t; return /^discord$/i.test(d.meta.platform || '') ? Markup.toDiscord(t) : Markup.toPlain(t); }
  function draft(f, picked) {
    const c = get(f), x = c && draftOf(c); if (!x) return null; const d = x.d, disc = /^discord$/i.test(d.meta.platform || '');
    const p = String(d.meta.platform || '').toLowerCase(), now = way(c, picked), w = Object.keys(WAYS).find((k) => k === p), use = w && w !== now && w !== 'sms' && send && send[w] ? w : now;
    const one = (y) => ({ id: y.id, by: by(y.author), at: y.date ? D.day(y.date) + (y.time ? ' ' + D.time(y.time) : '') : '', t: y.text });
    const draw = (whole, t = filesOf(whole).text) => D.withStyle(D.styleOf(c, d.meta.platform || ''), () => (isMd(d) || disc ? blocksOf(D.rich(c, draftText(d, t), disc ? 'Discord' : '')) : text(t)));
    const free = (t) => !isMd(d) || Markup.escape(Markup.toPlain(t)) === t;
    // (keep: its words in Messages' own markup, for a new version; k: the message an idea is an alternative to)
    const plain = (t) => (isMd(d) ? Markup.toPlain(t) : t), keep = (t) => (isMd(d) || disc ? t : Markup.escape(t)), words = (whole, re, z = filesOf(whole), t = z.text) => ({ files: z.files, pre: z.pre, edit: isMd(d) && free(t) ? Markup.toPlain(t) : t, free: free(t) ? 1 : 0, keep: z.pre + (z.pre && t ? '\n' : '') + keep(t), re: re || '', reQ: (Drafts.parseRef(re) || {}).quote || '' });
    const instead = (y) => { const L = y.instead ? Drafts.locate(d, y.instead, x.v.n, plain) : {}; return L.kind === 'msg' && L.m >= 0 && !L.later ? L.m : -1; };
    // what a comment is about: k: a message of this version; about: said in words
    const about = (c) => { const L = Drafts.locate(d, c.on, x.v.n, plain), q = c.on && c.on.quote; if (L.kind === 'msg' && L.m >= 0 && !L.later) return { k: L.m, about: L.from != null ? 'Messages ' + (L.from + 1) + ' to ' + (L.m + 1) : q ? '“' + q + '”' : '' }; const i = L.kind === 'idea' && (d.ideas || []).find((y) => y.id === L.id); return { k: -1, about: i ? 'The idea “' + plain(i.text).slice(0, 80) + '”' : L.kind === 'msg' || L.kind === 'idea' ? (q ? '“' + q + '”, which has gone since' : 'Something that has gone since') : L.kind === 'work' ? 'What’s being written on the computer' : L.kind === 'version' && L.v !== x.v.n ? 'Version ' + L.v : '' }; };
    // what's different from the version before, word by word, as the PC shows it: o is = + or -
    const was = d.versions[d.versions.length - 2], A = was ? was.messages.map((t) => draftText(d, inWords(t))) : [], B = x.v.messages.map((t) => draftText(d, inWords(t)));
    const ch = was && A.join('\n') !== B.join('\n') ? Drafts.alignMessages(A, B).map((p) => (p.b == null ? [{ o: '-', t: A[p.a] }] : p.a == null ? [{ o: '+', t: B[p.b] }] : Drafts.diffWords(A[p.a], B[p.b]).map((y) => ({ o: y.op, t: y.s })))) : [];
    return { n: x.v.n, by: x.v.author || '', at: x.v.date ? D.day(x.v.date) + ' ' + D.time(x.v.time) : '', note: x.v.note || '', plat: d.meta.platform || '', way: use || '', wayL: use ? WAYS[use].label : '', md: isMd(d) ? 1 : 0, ch,
      msgs: x.v.messages.map((t, i) => Object.assign({ raw: t, t: draftText(d, filesOf(t).text), w: plain(inWords(t)).slice(0, 200), b: draw(t) }, words(t, (x.v.replies || [])[i]))),
      reacts: held(c).map((r) => Object.assign(reactionOf(r.emoji), { ref: r.ref, i: r.m ? r.m.i : -1, who: r.m ? D.who(c, r.m.sender) : '', words: r.m ? quote(c, r.m) : (Drafts.parseRef(r.ref) || {}).quote || '', done: r.m && r.m.reactions.some((y) => y.by === 'Me' && F.canonEmoji(y.emoji) === r.emoji) ? 1 : 0, can: r.m && canReact(c, r.m) ? 1 : 0, app: r.m ? canReact(c, r.m) || '' : '', to: r.m ? point(c, r.m) : null })),
      older: d.versions.slice(0, -1).reverse().map((v) => ({ n: v.n, by: v.author || '', at: v.date ? D.day(v.date) + ' ' + D.time(v.time) : '', note: v.note || '', t: v.messages.map((t) => draftText(d, inWords(t))) })),
      ideas: (d.ideas || []).filter((y) => !y.earlier && !y.archived).map((y) => Object.assign(one(y), words(y.text, y.reply), { t: plain(inWords(y.text)), was: y.text, k: instead(y) })), threads: Drafts.threads(Drafts.commentsAt(d, x.v.n)).map((t) => Object.assign({ root: one(t.root), re: t.replies.map(one), done: t.root.resolved ? 1 : 0 }, about(t.root))) };
  }
  /** A conversation's file with its details and notes, but only the last days (at least 60 messages): to give to Claude, say. days 0: all of it. */
  function excerpt(text, days) {
    text = String(text).replace(/\r\n/g, '\n'); const at = [], re = /^## (\d{4}-\d\d-\d\d)\b/gm; let m; while ((m = re.exec(text))) at.push([m.index, m[1]]);
    if (!days || !at.length) return text;
    const last = new Date(at[at.length - 1][1] + 'T12:00'); last.setDate(last.getDate() - days); const from = last.getFullYear() + '-' + String(last.getMonth() + 1).padStart(2, '0') + '-' + String(last.getDate()).padStart(2, '0');
    let k = at.length - 1; const many = (i) => (text.slice(at[i][0]).match(/^\*\*[^*\n]+\*\*/gm) || []).length;
    while (k > 0 && (at[k - 1][1] >= from || many(k) < 60)) k--;
    if (!k) return text;
    const un = text.search(/^## Unknown date/m), head = text.slice(0, un >= 0 && un < at[0][0] ? un : at[0][0]).trimEnd();
    return head + '\n\n*Only the messages from ' + dateLong(at[k][1]) + ' on are here. The conversation goes back to ' + dateLong(at[0][1]) + '.*\n\n' + text.slice(at[k][0]);
  }
  const escapeMd = (t) => Markup.escape(t);

  /* ------------------------------------------------------------ what was asked Claude, and the answers (Data/Claude, written by Messages Phone) */
  const talks = new Map();
  let nobody = null;
  function loadTalk(f, text) { talks.set(f, String(text || '')); }
  function dropTalk(f) { talks.delete(f); }
  /** Claude's answer in parts, drawn: words, drafts (each message by itself) and notes. One that's still coming is shown as far as it goes. */
  function answer(f, t, coming) {
    const c = get(f), who = c || nobody || (nobody = F.emptyConversation('contact', {})), w = c && way(c), plat = w && WAYS[w] ? WAYS[w].plat : '', d = c && drafts.get(stem(c.file));
    return Talk.split(t, coming).map((p) => {
      if (p.k === 'text') return { k: 't', t: p.text, b: blocksOf(D.rich(who, p.text, 'Discord')), m: [], done: 0 };
      if (p.k === 'note' || p.k === 'me') return { k: p.k, t: p.text, b: [], m: [], done: Talk.noted(p.k === 'me' ? mine && mine.notes : c && c.notes, p.text) ? 1 : 0 };
      const m = p.messages.map((raw, i) => ({ raw, t: w === 'discord' ? Markup.toDiscord(raw) : Markup.toPlain(raw), b: D.withStyle(D.styleOf(who, plat), () => blocksOf(D.rich(who, Markup.toDiscord(raw), 'Discord'))), re: p.replies[i], reQ: ((p.replies[i] && Drafts.parseRef(p.replies[i])) || {}).quote || '' }));
      return { k: 'draft', t: m.map((x) => x.t).join('\n\n'), b: [], m, done: d && Talk.drafted(d.versions, p.messages) ? 1 : 0 };
    });
  }
  /** Everything that was said with Claude about a conversation. live: what's being asked now ({ q, about, a, state }). */
  function talk(f, live) {
    const l = Talk.parse(talks.get(f)).map((x, i) => ({ id: i, me: x.me ? 1 : 0, at: D.day(x.date) + ' ' + D.time(x.time), about: x.about, t: x.text, p: x.me ? [] : answer(f, x.text) }));
    if (live && live.q) {
      const a = l[l.length - 1], b = l[l.length - 2], kept = live.state === 'done' && a && b && !a.me && b.me && b.t.trim() === live.q.trim();
      if (!kept) { l.push({ id: l.length, me: 1, at: '', about: live.about || '', t: live.q, p: [] }); if (live.a) l.push({ id: l.length, me: 0, at: '', about: '', t: live.a, p: answer(f, live.a, live.state === 'going') }); }
    }
    return { l, ideas: askIdeas(f) };
  }
  function askIdeas(f) {
    const c = get(f); if (!c) return Talk.ideas(null);
    const last = c.last, b = bring(c.file) || {};
    return Talk.ideas({ name: convShort(c), group: D.isGroup(c), draft: !!draftOf(c), theirs: !!last && last.sender !== 'Me' && last.sender !== 'System', missed: (unread(c) || {}).n > 8, asked: (b.asked || []).length > 0, birthday: !!b.up });
  }
  /** For a question that isn't about one conversation: who said the last thing, when, in the ones used lately. */
  function latest() {
    return S.convs.filter((c) => c.last && c.last.date && !hidden(c)).sort(newest).slice(0, 40).map((c) => stem(c.file) + (isOnl(c) ? ' (online only)' : '') + ': ' + (c.last.sender === 'Me' ? 'me' : c.last.sender) + ', ' + c.last.date + (c.last.time ? ' ' + c.last.time : '') + ', “' + previewOf(c, 0).map((x) => x.t).join('').replace(/\s+/g, ' ').slice(0, 90) + '”').join('\n').slice(0, 7000);
  }
  /** "Reply to:" for a draft, from a message. */
  const ref = (f, i) => { const c = get(f); return Drafts.refOf(c.messages, c.messages[i], plainRef(c)); };

  /* ------------------------------------------------------------ looking back, over every conversation */
  /** This day in earlier years: who you talked to, the most that was said in one message, and the pictures. */
  function past() {
    const l = LookBack.past(S.convs, D.today(), { skip: copied, out: (c) => ((prefs.hiddenConvs || {})[c.file] || {}).mode === 'manual' }), at = new Map(l.map((y) => [y.date, { y, p: [] }]));
    if (l.length) for (const x of pics('')) { const c = get(x.c), y = at.get(c.messages[x.i].date); if (y && y.p.length < 24 && y.y.l.some((z) => z.c.file === x.c)) y.p.push(x); }
    return l.map((y) => ({ y: LookBack.ago(y.years), d: dateLong(y.date), l: y.l.map((z) => Object.assign(hit({ c: z.c, i: z.i, at: 0, n: 0, t: D.plain(z.c, z.c.messages[z.i]).replace(/\s+/g, ' ') || 'Attachment' }, true), { t: z.n === 1 ? '1 message' : z.n + ' messages' })), p: at.get(y.date).p.reverse() }));
  }
  const copied = (c, m) => c._twinSkip.has(m.uid);
  /** Every comment on a message, yours and Claude's, the newest first. */
  function comments() {
    return LookBack.comments(S.convs, { skip: copied }).map(({ c, i, x }) => { const m = c.messages[i]; return { f: c.file, i, n: D.nameOf(c), a: avatarOf(c), t: x.at ? D.day(x.at.slice(0, 10)) : '', who: x.by, b: x.text, h: '', z: aboutOf(x.on) || ((m.sender === 'System' ? '' : D.who(c, m.sender) + ': ') + (D.plain(c, m) || 'Attachment')).replace(/\s+/g, ' ').slice(0, 160) }; });
  }
  /** Every starred message, the newest first. */
  function stars() {
    const l = []; for (const c of S.convs) c.messages.forEach((m, i) => { if (starred(m) && !copied(c, m)) l.push({ c, m, i }); });
    const at = (m) => (m.date || '') + ' ' + (m.time || ''); l.sort((a, b) => (at(a.m) < at(b.m) ? 1 : at(a.m) > at(b.m) ? -1 : b.i - a.i));
    return l.map(({ c, m, i }) => ({ f: c.file, i, n: D.nameOf(c), a: avatarOf(c), t: m.date ? D.day(m.date) : '', who: D.who(c, m.sender), b: (D.plain(c, m) || (m.attachments[0] ? m.attachments[0].kind.replace(/^./, (x) => x.toUpperCase()) : 'Attachment')).replace(/\s+/g, ' ').slice(0, 400), h: '', z: '' }));
  }
  /**
   * Things to bring up with somebody: what they've asked since you last wrote, what you've noted to remember lately, and what the last
   * calls were about. All of it is your own archive's words, nothing made up.
   */
  function bring(f) {
    const c = named(f); if (!c) return null; const ms = c.messages;
    const asked = Bring.asked(ms, (m) => D.plain(c, m), (m) => c._twinSkip.has(m.uid)).map(({ i, t }) => { const m = ms[i]; return { i, key: m.key, who: D.who(c, m.sender), t, d: [D.day(m.date), D.time(m.time, m.approx)].filter(Boolean).join(' ') }; });
    const calls = Bring.calls(ms).map((i) => ({ i, t: 'Call', d: D.day(ms[i].date), b: text(ms[i].summary.text), was: { group: '', date: ms[i].date || '', time: '', title: '', text: '' } }));
    const notes = Bring.notes(c.notes, D.today()).map(({ g, e }) => ({ t: e.title || g, d: e.date ? D.day(e.date) : '', b: text(e.text), was: { group: g, date: e.date || '', time: e.time || '', title: e.title || '', text: e.text || '' } }));
    const dd = drafts.get(stem(c.file)), ideas = Bring.ideas(dd).map((y) => ({ id: y.id, raw: y.text, t: isMd(dd) ? Markup.toPlain(y.text) : y.text, by: by(y.author), at: y.date ? D.day(y.date) : '' }));
    return { up: Bring.birthdayWords(birthday(c)), ideas, asked, calls, notes };
  }
  /** Who you've talked with over the last so many days (0: ever), and how much. */
  function everyone(days) {
    const a = LookBack.everyone(S.convs, D.today(), days, { skip: copied, call: (c, m) => { const x = D.call(m); return x && !c._callSkip.has(m.uid) ? x.mins || c._callLen.get(m.uid) || 0 : null; } }), n = a.me + a.them;
    const facts = [], fact = (k, v) => facts.push({ k, v, u: '' }), num = (x) => x.toLocaleString('en-NZ');
    fact('People and groups', num(a.people.length)); if (n) { fact('Messages a day', (n / a.span).toFixed(n < a.span * 10 ? 1 : 0)); fact('Busiest day', dateLong(a.top[0]) + ' · ' + num(a.top[1])); }
    if (a.calls) fact('Calls', num(a.calls) + (a.mins ? ' · ' + dur(a.mins) : ''));
    return { me: a.me, them: a.them, months: a.over.map(([m, me, them]) => ({ m, me, them })), hours: a.hours, facts, people: a.people.slice(0, 30).map(talked), quiet: days ? a.quiet.filter((p) => ((prefs.hiddenConvs || {})[p.c.file] || {}).mode !== 'manual').slice(0, 30).map(talked) : [], slow: a.people.filter((p) => !D.isGroup(p.c) && p.reply[0] != null).sort((x, y) => y.reply[0] - x.reply[0]).slice(0, 30).map(talked) };
    function talked(p) { const one = !D.isGroup(p.c), span = days === 30 ? 'the 30 days before' : 'the year before', s = [LookBack.change(p, span) || (p.was >= 20 ? num(p.was) + ' in ' + span : ''), one && p.reply[0] != null ? 'you usually reply in ' + long(p.reply[0]) : '', one && p.reply[1] != null ? convShort(p.c) + ' in ' + long(p.reply[1]) : ''].filter(Boolean).join(' · '); return { f: p.c.file, n: D.nameOf(p.c), a: avatarOf(p.c), me: p.me, them: p.them, s: s.slice(0, 1).toUpperCase() + s.slice(1) }; }
  }
  /** Everyone there's a draft for, the one changed last first. */
  function draftList() {
    return S.convs.map((c) => ({ c, d: draftOf(c) })).filter((x) => x.d).map(({ c, d }) => ({ k: (d.v.date || '') + (d.v.time || ''), h: { f: c.file, i: -1, n: D.nameOf(c), a: avatarOf(c), t: d.v.date ? D.day(d.v.date) : '', who: d.v.author || '', b: d.v.messages.map((t) => (isMd(d.d) ? Markup.toPlain(inWords(t)) : draftText(d.d, inWords(t)))).join('\n').trim().slice(0, 400) || ((d.v.reacts || []).length ? 'Reactions: ' + d.v.reacts.map((r) => r.emoji).join(' ') : ''), h: '', z: '' } })).sort((a, b) => (a.k < b.k ? 1 : a.k > b.k ? -1 : 0)).map((x) => x.h);
  }
  /** How many of each there are. */
  const browse = () => ({ drafts: draftList().length, pics: pics('').length, past: past().reduce((n, y) => n + y.l.length, 0), said: comments().length, stars: stars().length });

  /* ------------------------------------------------------------ for the widgets */
  function widget() {
    const o = (c) => { const r = ring(c); return { f: c.file, n: convShort(c), a: avatarOf(c), p: previewOf(c, unread(c)).map((x) => x.t).join('').slice(0, 90), t: D.short(c.last), at: c.last && c.last.date ? Date.parse(c.last.date + 'T' + (c.last.time || '00:00')) : 0, u: unread(c) ? 1 : 0, k: r ? r.k : '', since: r ? r.since : 0, limit: r ? r.limit : 0, z: r && replyMark(c) ? replyMark(c).until || 0 : 0 }; };
    return { round: look().small, online: S.convs.filter(hasTimer).sort(onlineCompare).slice(0, 8).map(o), recent: S.convs.filter((c) => c.messages.length && !(hidden(c) && !unread(c))).sort(newest).slice(0, 8).map(o) };
  }
  const people = () => S.convs.filter((c) => c.messages.length && !hidden(c)).sort(newest).map((c) => ({ f: c.file, n: D.nameOf(c), a: avatarOf(c), w: way(c) ? 1 : 0, k: [c.meta.nickname, c.meta.first_name, c.meta.surname].filter(Boolean).join(' ') }));

  /** Messages for later (later.js on the computers): what's written, and when it goes. */
  const timed = () => Object.entries(prefs.later || {}).filter(([, x]) => x && convs.has(x.file) && +x.at > 0 && WAYS[x.app]).map(([id, x]) => {
    const steps = Array.isArray(x.steps) ? x.steps : null, left = steps && steps.slice(+x.gone || 0).filter((s) => s && s.kind === 'send');      // (a draft: its reactions and messages)
    const c = get(x.file), raw = String((left && left[0] ? left[0].text : x.text) || ''), t = c.meta.type === 'group' ? null : F.theirTime(c.meta, new Date(+x.at));
    return { id, f: x.file, app: x.app, l: WAYS[x.app].label, t: Markup.toPlain(x.md || x.app === 'discord' ? inWords(raw) : Markup.escape(raw)).replace(/\s+/g, ' ').trim(), raw, md: x.md ? 1 : 0, at: +x.at, hold: x.hold ? 1 : 0, st: String(x.state || ''), why: String(x.why || ''), th: t ? D.time(t.hm) : '', ref: String(x.ref || ''), reply: x.reply || null, draft: +x.draft || 0, gone: +x.gone || 0, of: steps ? steps.length : 0, n: left ? left.length : 1, steps, pics: Array.isArray(x.pics) ? x.pics.filter((p) => /^Later\/[\w-]+\/[\w-]+\.\w+$/.test(p)) : [], names: Array.isArray(x.names) ? x.names.map(String) : undefined };
  }).sort((a, b) => a.at - b.at);
  const api = { infoOf, stars, apps, mute, unseen, told, untold, lookFor, timed, around, amended, loadMe, you, reminders, refOf, atRef, page, pageCount, loadTalk, dropTalk, talk, latest, thereIs, setPrefs, setLayout, look, load, drop, loadDraft, dropDraft, ready, setSend, setRead, setEmoji, list, draftList, seen, tidyRead, replyMenu, mark, hide, open, newAt, rows, shown, onDate, dayAt, days, info, custom, spell, spellDraft, emojis, oneEmoji, review, settle, pending, search, find, filters, copy, details, pics, links, files, media, activity, draft, excerpt, escapeMd, ref, widget, people, past, comments, bring, everyone, browse, whereIs };
  /** The one way in for Swift: a name and its arguments as JSON. → JSON */
  function call(name, args) { const r = api[name].apply(null, args ? JSON.parse(args) : []); return r === undefined ? 'null' : JSON.stringify(r); }
  return Object.assign({ call, blocksOf }, api);
})();
