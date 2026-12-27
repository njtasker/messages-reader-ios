'use strict';
/* Turning conversations into HTML. Text from messages always goes through esc() on its way in. */
const Draw = (function () {
  const F = MsgFormat;
  let P = {};                      // the settings that travel with the archive (prefs.json)
  let people = new Map();          // conversations by file stem, for who's who in groups
  const LOC = 'en-NZ';
  let tx = false;                  // the transcript layout: everybody in one column, with names (phone.js look())

  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const pad = (n) => String(n).padStart(2, '0');
  const iso = (d) => d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
  const today = () => iso(new Date());
  const dayObj = (s) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); };
  const addDays = (s, n) => { const d = dayObj(s); d.setDate(d.getDate() + n); return iso(d); };
  const dataUrl = (rel) => Store.url('data/' + rel);
  const stem = (file) => file.replace(/\.md$/i, '');
  const isGroup = (c) => F.convType(c.meta) === 'group';
  const nameOf = (c) => F.displayName(c.meta, stem(c.file));
  const platOf = (c, m) => m.service || F.defaultService(c.meta);

  function time(hm, approx) {
    if (!hm) return '';
    const [h, m] = hm.split(':').map(Number);
    return (approx ? '~' : '') + (P.clock === '24' ? hm : (h % 12 || 12) + ':' + pad(m) + ' ' + (h < 12 ? 'am' : 'pm'));
  }
  function day(s) {
    if (!s) return 'Unknown date';
    if (s === today()) return 'Today';
    if (s === addDays(today(), -1)) return 'Yesterday';
    const o = { weekday: 'long', day: 'numeric', month: 'long' };
    if (s.slice(0, 4) !== today().slice(0, 4)) o.year = 'numeric';
    return dayObj(s).toLocaleDateString(LOC, o);
  }
  /** For the list: a time today, a weekday this week, else a date. */
  function short(m) {
    if (!m || !m.date) return '';
    if (m.date === today()) return time(m.time) || 'Today';
    if (m.date === addDays(today(), -1)) return 'Yesterday';
    if (m.date > addDays(today(), -7) && m.date < today()) return dayObj(m.date).toLocaleDateString(LOC, { weekday: 'long' });
    const o = { day: 'numeric', month: 'short' };
    if (m.date.slice(0, 4) !== today().slice(0, 4)) o.year = 'numeric';
    return dayObj(m.date).toLocaleDateString(LOC, o);
  }

  /* ------------------------------------------------------------ colours */
  const hex = (c) => (/^#[0-9a-f]{6}$/i.test(String(c || '')) ? c : '');
  function lum(h) { const v = [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255).map((x) => (x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4))); return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]; }
  const HUES = ['#5865F2', '#E1306C', '#C2410C', '#00809B', '#7360F2', '#2E8B4A', '#D9480F', '#8E5A3C', '#1773BD', '#C2185B'];
  const hash = (s) => { let h = 0; for (const c of String(s)) h = (h * 31 + c.codePointAt(0)) >>> 0; return h; };
  function plat(name) {
    const known = F.PLATFORMS.find((p) => p.name.toLowerCase() === String(name).toLowerCase());
    const mine = (P.customPlatforms || []).find((p) => p && String(p.name).toLowerCase() === String(name).toLowerCase());
    const over = (P.platformColors || {})[name] || {};
    const color = hex(over.color) || (mine && hex(mine.color)) || (known && known.color) || HUES[hash(String(name).toLowerCase()) % HUES.length];
    const color2 = over.color ? hex(over.color2) : (mine && hex(mine.color2)) || (known && known.color2) || '';
    return { name, color, color2, text: (color2 ? (lum(color) + lum(color2)) / 2 : lum(color)) > 0.42 ? '#111113' : '#ffffff' };
  }

  /* ------------------------------------------------------------ text */
  const URL_RE = /\b(?:https?:\/\/|www\.)[^\s<>"']+/gi;
  const CUSTOM = /&lt;(a?):(\w{1,40}):(\d{5,25})&gt;/g;
  /* Drawn as the other person sees them, by the same rules as emoji.js. Apple's are this phone's own, so only Discord's and
   * Android's are pictures (from the computer, kept once seen). */
  const EMO = /\p{RI}\p{RI}|[#*0-9]\ufe0f?\u20e3|\p{Extended_Pictographic}(?:\ufe0f|\ufe0e|\p{EMod})?(?:[\u{E0020}-\u{E007E}]+\u{E007F})?(?:\u200d(?:\p{Extended_Pictographic}(?:\ufe0f|\p{EMod})?|\p{EMod}))*/gu;
  const TEXTY = /^[\u2764\u263a\u2639]$/;
  let emap = null, est = '';
  const DEVICE = { iPhone: '', Android: 'google', Windows: '' };
  function styleOf(c, p) {
    const set = P.emojiStyle || 'match';
    if (set !== 'match') return set === 'twemoji' || set === 'google' ? set : '';
    if (/^discord$/i.test(p)) return 'twemoji';
    if (/^(imessage|whatsapp|telegram)$/i.test(p)) return '';
    const of = (x) => DEVICE[F.viewsOn(x.meta)] || '';
    if (!isGroup(c)) return of(c);
    const u = new Set(F.participants(c.meta).map((n) => { const x = member(c, n); return x ? of(x) : ''; }));
    return u.size === 1 ? [...u][0] : '';
  }
  function emoPic(s) {
    if (/\ufe0e$/.test(s) || (Array.from(s).length === 1 && !/\p{Emoji_Presentation}/u.test(s) && !TEXTY.test(s))) return '';
    const k = Array.from(s).map((x) => x.codePointAt(0)).filter((x) => x !== 0xfe0f).map((x) => x.toString(16)).join('-'), e = emap[k];
    if (!e) return '';
    const order = est === 'google' ? [2] : [1];
    for (const i of order) if (e[i] !== 0 && e[i] != null) return '/emoji/' + (i === 1 ? 'twemoji/' + (e[i] || k) + '.svg' : 'google/' + (e[i] || k) + '.png');
    return '';
  }
  function emoji(html) {
    if (est && emap) html = html.replace(EMO, (s) => { const u = emoPic(s); return u ? '<img class="emo" src="' + u + '" alt="' + s + '" draggable="false" data-gone="3">' : s; });
    return html.replace(CUSTOM, (_, a, n, id) => '<img class="cemo" src="' + dataUrl('Emoji/Discord/' + id + (a ? '.gif' : '.png')) + '" alt=":' + n + ':" loading="lazy">')
      .replace(/([\u2764\u263a\u2639\u203c\u2049])(?![\ufe0e\ufe0f])/g, '$1\ufe0f');
  }
  let mark = null;       // words to highlight (search)
  function words(s) {
    if (!mark) return emoji(esc(s));
    let out = '', last = 0, m;
    mark.lastIndex = 0;
    while ((m = mark.exec(s))) { if (!m[0]) break; out += emoji(esc(s.slice(last, m.index))) + '<mark>' + esc(m[0]) + '</mark>'; last = m.index + m[0].length; }
    return out + emoji(esc(s.slice(last)));
  }
  const link = (u, h) => (/^https?:\/\//i.test(u) ? '<a href="' + esc(u) + '" target="_blank" rel="noopener noreferrer">' + h + '</a>' : h);
  function text(s) {
    let out = '', last = 0;
    for (const m of String(s).matchAll(URL_RE)) {
      const raw = m[0].replace(/[).,!?;:'"\]}>]+$/, '');
      if (!raw) continue;
      out += words(s.slice(last, m.index)) + link(/^www\./i.test(raw) ? 'https://' + raw : raw, words(raw));
      last = m.index + raw.length;
    }
    return out + words(s.slice(last));
  }
  function mentionNames(c) {
    if (c._names) return c._names;
    const n = new Set(['me', 'everyone', 'here', 'someone', 'role', (P.myName || '').trim()]);
    for (const p of F.participants(c.meta)) n.add(p);
    for (const x of [F.contactLabel(c.meta), F.displayName(c.meta), c.meta.nickname, c.meta.first_name]) if (x) n.add(String(x).trim());
    for (const a of F.accounts(c.meta)) if (a.platform === 'Discord' && a.handle && a.handle !== 'group') n.add(a.handle);
    return (c._names = [...n].filter((x) => x && x.length <= 40));
  }
  function mentions(c, s, ig) {
    if (s.indexOf('@') < 0) return text(s);
    return RichText.splitMentions(s, ig ? ['everyone', 'me'] : mentionNames(c), ig).map((p) => (p.text != null ? text(p.text)
      : p.handle ? link('https://www.instagram.com/' + encodeURIComponent(p.handle) + '/', words(p.mention)) : '<span class="mention">' + words(p.mention) + '</span>')).join('');
  }
  function rich(c, s, pl) {
    if (pl === 'Discord') return RichText.discord(s, { leaf: (x) => mentions(c, x, false), link });
    if (pl === 'Instagram') return RichText.instagram(s, { leaf: (x) => mentions(c, x, true) });
    return text(s);
  }
  /** As one plain piece of text: previews, search, copying. */
  function plain(c, m) {
    const p = platOf(c, m), s = m.text || '';
    return (p === 'Discord' ? RichText.discordPlain(s) : p === 'Instagram' ? Markup.plainFaces(RichText.instagramPlain(s)) : s).replace(/<a?:(\w{1,40}):\d{5,25}>/g, ':$1:');
  }
  function transcript(s) {
    return String(s).split('\n').map((p) => (!p.trim() ? '<br>' : '<p>' + esc(p).replace(/\[([^\]\n]{1,300})\]/g, '<i class="tone">$1</i>').replace(/\{([^}\n]{1,60})\}/g, '<i class="tone">$1</i>') + '</p>')).join('');
  }
  function jumbo(t) {
    t = String(t).replace(/<a?:\w+:\d+>/g, '😀').replace(/\s/g, '');
    if (!t || t.length > 40 || !/\p{Extended_Pictographic}/u.test(t) || !/^(?:\p{RI}\p{RI}|\p{Extended_Pictographic}|\p{EMod}|\ufe0f|\u200d)+$/u.test(t)) return false;
    try { return Array.from(new Intl.Segmenter().segment(t)).length <= 3; } catch (_) { return t.length <= 8; }
  }

  /* ------------------------------------------------------------ people */
  /** The contact someone in a group is, if the group's details say. */
  function member(c, name) {
    if (!c._members) {
      c._members = new Map();
      for (const l of String(c.meta.members || '').split('\n')) { const i = l.lastIndexOf(': '); if (i > 0) c._members.set(l.slice(0, i).trim(), l.slice(i + 2).trim().toLowerCase()); }
    }
    const s = c._members.get(name);
    return s && s !== '-' ? people.get(s) || null : null;
  }
  const label = (c, sender) => (tx && sender === 'Me' ? (P.myName || '').trim() || 'Me' : who(c, sender));
  const who = (c, sender) => { if (sender === 'Me') return 'You'; if (!isGroup(c)) return F.contactLabel(c.meta) || nameOf(c); const m = member(c, sender); return m ? nameOf(m) : sender; };
  function initials(n) { const w = String(n).replace(/[^\p{L}\p{N}\s]/gu, ' ').trim().split(/\s+/).filter(Boolean); return w.length ? (Array.from(w[0])[0] + (w.length > 1 ? Array.from(w[w.length - 1])[0] : '')).toUpperCase() : '#'; }
  function avatar(photo, name, group) {
    return '<span class="av" style="--h:' + (hash(name) % 360) + '" aria-hidden="true"><b>' + (group && !photo ? ICON.people : esc(initials(name))) + '</b>' +
      (photo ? '<img src="' + esc(dataUrl(photo)) + '" alt="" loading="lazy" data-gone="1">' : '') + '</span>';
  }
  const avatarOf = (c) => avatar(c.meta.photo, nameOf(c), isGroup(c));
  const meAvatar = () => avatar(P.myPhoto ? P.myPhoto : '', (P.myName || '').trim() || 'Me').replace('/_me.jpg"', '/_me.jpg?v=' + (+P.myPhotoV || 0) + '"');
  const avatarIn = (c, sender) => { if (sender === 'Me') return meAvatar(); const m = isGroup(c) ? member(c, sender) : c; return m ? avatarOf(m) : avatar('', sender); };

  /* ------------------------------------------------------------ attachments */
  const dims = {};       // sizes of pictures seen before, so the page doesn't jump as they load
  const shape = (u) => (dims[u] ? ' style="aspect-ratio:' + dims[u][0] + '/' + dims[u][1] + ';width:' + Math.round(Math.min(dims[u][0], 300, 340 * dims[u][0] / dims[u][1])) + 'px"' : '');
  const EXT = (f) => (/\.([a-z0-9]+)$/i.exec(f || '') || [])[1] || '';
  const IMG = /^(png|jpe?g|gif|webp|heic|avif)$/i, VID = /^(mp4|m4v|mov|webm)$/i, AUD = /^(ogg|oga|opus|m4a|mp3|wav|aac|flac|caf)$/i;
  function kindOf(a) {
    const e = EXT(a.file);
    if (!a.file) return 'none';
    if (a.kind === 'sticker' && /^json$/i.test(e)) return 'lottie';
    if (IMG.test(e)) return a.kind === 'sticker' || a.kind === 'memoji' ? 'sticker' : 'image';
    if (/^(voice memo|audio)$/.test(a.kind) || AUD.test(e)) return 'audio';
    return VID.test(e) ? 'video' : 'file';
  }
  function said(tr) {
    if (!tr || !tr.text) return '';
    const long = tr.text.length > 260;
    return (long ? '<details class="tr"><summary>' + esc(tr.text.replace(/\s+/g, ' ').slice(0, 140)) + '…</summary>' : '<div class="tr">') + transcript(tr.text) + (long ? '</details>' : '</div>');
  }
  function att(a, i) {
    const k = kindOf(a), u = a.file ? esc(dataUrl(a.file)) : '', d = esc(a.desc || a.kind);
    if (k === 'image') return '<button type="button" class="pic" data-pic="' + u + '" aria-label="' + d + '"><img src="' + u + '" alt="' + d + '" loading="lazy" data-gone="2"' + shape(a.file) + ' data-f="' + esc(a.file) + '"></button>';
    if (k === 'sticker') return '<img class="stk" src="' + u + '" alt="' + d + '" loading="lazy" data-gone="2">';
    if (k === 'lottie') return '<div class="stk lottie" data-lottie="' + u + '" role="img" aria-label="' + d + '"></div>';
    if (k === 'video') return '<div class="vid"><video src="' + u + '#t=0.01" controls playsinline preload="none" data-lazy="1" aria-label="' + d + '"></video></div>' + said(a.transcript);
    if (k === 'audio') return '<div class="voice" data-src="' + u + '"><button type="button" class="v-play" aria-label="Play">' + ICON.play + '</button><div class="v-bar" role="slider" tabindex="0" aria-label="Position" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0"><i></i></div><span class="v-t">' + esc((/\b\d+:\d\d\b/.exec(a.desc) || [''])[0]) + '</span><button type="button" class="v-rate" aria-label="Speed">1×</button></div>' + said(a.transcript);
    if (k === 'file') return '<a class="file" href="' + u + '" target="_blank" rel="noopener" download>' + ICON.file + '<span>' + d + '<small>' + esc(EXT(a.file).toUpperCase()) + '</small></span></a>';
    if (a.transcript && a.transcript.text) return said(a.transcript);
    if (a.kind === 'link') { const m = /(https?:\/\/[^\s)]+)/.exec(a.desc || ''); return '<div class="file">' + ICON.link + '<span>' + (m ? link(m[1], d) : d) + '</span></div>'; }
    return '<div class="file off">' + ICON.file + '<span>' + d + '<small>Not saved</small></span></div>';
  }

  /* ------------------------------------------------------------ calls (as calls.js does it) */
  function call(m) {
    if (m.sender !== 'System' || !/^\s*📞/.test(m.text || '')) return null;
    const t = m.text.replace(/^\s*📞\s*/, ''), mins = /\((\d+) min\)/.exec(t);
    return { mins: mins ? +mins[1] : 0, missed: /\bmissed\b|no answer|didn.t answer/i.test(t), ended: /\bended\b/i.test(t), video: /\bvideo\b/i.test(t), t };
  }
  function pairCalls(c) {
    c._callLen = new Map(); c._callSkip = new Set();
    let open = null;
    for (const m of c.messages) {
      const x = call(m);
      if (!x) continue;
      if (x.mins || x.missed) { open = null; continue; }
      if (!x.ended) { open = m; continue; }
      if (open && open.time && m.time) {
        const n = Math.round((Date.parse(m.date + 'T' + m.time) - Date.parse(open.date + 'T' + open.time)) / 60000);
        if (n >= 0 && n < 720) { c._callLen.set(open.uid, Math.max(1, n)); if (!m.summary && !m.attachments.length && !m.comments.length) c._callSkip.add(m.uid); }
      }
      open = null;
    }
  }
  const len = (n) => (n < 60 ? n + ' min' : Math.floor(n / 60) + ' h' + (n % 60 ? ' ' + (n % 60) + ' min' : ''));

  /** The same message sent to several apps is in the file once for each: shown once, with the apps named. */
  function pairTwins(c) {
    c._twin = new Map(); c._twinSkip = new Set();
    const ms = c.messages, at = (m) => (m.date && m.time ? Date.parse(m.date + 'T' + m.time) : 0);
    for (let i = 0; i < ms.length; i++) {
      const a = ms[i];
      if (a.sender !== 'Me' || !a.text || !at(a) || c._twinSkip.has(a.uid)) continue;
      const key = F.normText(plain(c, a)), apps = [platOf(c, a)];
      if (key.length < 2) continue;
      for (let j = i + 1; j < ms.length && j < i + 30 && at(ms[j]) - at(a) < 10 * 60000; j++) {
        const b = ms[j];
        if (b.sender !== 'Me' || c._twinSkip.has(b.uid) || apps.includes(platOf(c, b)) || b.deleted !== a.deleted || F.normText(plain(c, b)) !== key) continue;
        apps.push(platOf(c, b)); c._twinSkip.add(b.uid); c._twin.set(a.uid, apps);
      }
    }
  }

  /* ------------------------------------------------------------ messages */
  const mins = (hm) => { const [h, m] = hm.split(':').map(Number); return h * 60 + m; };
  const gap = (a, b) => (a && b && a.date === b.date && a.time && b.time ? mins(b.time) - mins(a.time) : 0);
  const joins = (c, a, b) => !!a && !!b && a.sender === b.sender && a.date === b.date && a.sender !== 'System' && gap(a, b) <= 15 && F.samePlatform(platOf(c, a), platOf(c, b));

  function notes(m) {
    return (m.note ? '<div class="cm"><b>Note</b>' + esc(m.note) + '</div>' : '') +
      (m.comments || []).map((x) => '<div class="cm"><b>' + esc(x.by || x.who || x.author || 'Comment') + ' · not sent</b>' + esc(x.text).replace(/\n/g, '<br>') + '</div>').join('');
  }
  function reactions(m) {
    if (!m.reactions.length) return '';
    const by = new Map();
    for (const r of m.reactions) by.set(r.emoji, (by.get(r.emoji) || []).concat(r.by));
    return '<span class="rx">' + [...by].map(([e, w]) => '<span' + (m.reactions.some((r) => r.pend && r.emoji === e) ? ' class="pend"' : '') + ' aria-label="' + esc(e + ' ' + w.join(', ')) + '">' + emoji(esc(e)) + (w.length > 1 ? '<small>' + w.length + '</small>' : '') + '</span>').join('') + '</span>';
  }
  function system(c, m) {
    const x = call(m);
    if (!x) return '<div class="sys" data-i="' + m.i + '">' + text(m.text || '') + (m.time ? ' · ' + time(m.time, m.approx) : '') + notes(m) + '</div>';
    const n = x.mins || c._callLen.get(m.uid) || 0;
    const title = (x.missed ? 'Missed ' + (x.video ? 'video ' : '') + 'call' : (x.video ? 'Video call' : 'Call') + (x.ended ? ' ended' : '')) + (n ? ' · ' + len(n) : '');
    return '<div class="callc' + (x.missed ? ' missed' : '') + '" data-i="' + m.i + '"><div class="ch">' + ICON.phone + '<b>' + esc(title) + '</b><span>' + time(m.time, m.approx) + '</span></div>' +
      (m.summary ? '<div class="sum">' + transcript(m.summary.text) + '</div>' : '') + m.attachments.map(att).join('') + notes(m) + '</div>';
  }
  /** The picture and the name above somebody's first message, in the transcript layout. */
  const headOf = (c, sender, tm) => '<div class="from"><b>' + esc(label(c, sender)) + '</b>' + (tm ? '<time>' + tm + '</time>' : '') + '</div>';
  const hue = (c, s) => { const i = isGroup(c) ? F.participants(c.meta).indexOf(s) : -1; return ' n' + ((i >= 0 ? i : hash(s)) % 8 + 1); };
  function message(c, m, first, last) { est = styleOf(c, platOf(c, m)); try { return message1(c, m, first, last); } finally { est = ''; } }
  function message1(c, m, first, last) {
    const me = m.sender === 'Me', p = platOf(c, m), pl = plat(p), away = !F.samePlatform(p, F.defaultService(c.meta));
    let h = '<div class="m ' + (me ? 'me' : 'them') + (first ? ' first' : '') + (last ? ' last' : '') + (m.deleted || m.unsent ? ' gone' : '') + (m.scheduled ? ' sched' : '') + (m.reactions.length ? ' has-rx' : '') + (me ? '' : hue(c, m.sender)) + (away ? ' alt' : '') + '" data-i="' + m.i + '"' +
      (me || (tx && away) ? ' style="--c:' + pl.color + ';--c2:' + (pl.color2 || pl.color) + ';--ct:' + pl.text + '"' : '') + '>';
    if (tx) h += first ? avatarIn(c, m.sender) : '<span class="av none"></span>';
    else if (!me && isGroup(c)) h += last ? avatarIn(c, m.sender) : '<span class="av none"></span>';
    h += '<div class="mb">';
    if (tx) { if (first) h += headOf(c, m.sender, time(m.time, m.approx)); }
    else if (first && !me && isGroup(c)) h += '<div class="from">' + esc(who(c, m.sender)) + '</div>';
    const orig = m.replyTo != null ? c.messages.find((x) => x.uid === m.replyTo) : null;
    if (orig) h += '<button type="button" class="re" data-jump="' + orig.i + '">' + ICON.reply + '<span><b>' + esc(label(c, orig.sender)) + '</b> ' + emoji(esc((plain(c, orig) || (orig.attachments[0] ? orig.attachments[0].kind : '')).replace(/\s+/g, ' ').slice(0, 120))) + '</span></button>';
    else if (m.replyRaw) h += '<div class="re">' + ICON.reply + '<span>' + emoji(esc(String(m.replyRaw).slice(0, 120))) + '</span></div>';
    const atts = m.attachments.map(att).join('');
    if (atts) h += '<div class="atts">' + atts + '</div>';
    // in the transcript, reactions come after the last word
    const rx = reactions(m), mt = P.showTimes && m.time && !(tx && first) ? '<small class="mt">' + time(m.time, m.approx) + '</small>' : '', end = (tx && rx ? '  ' + rx : '') + mt;
    if (m.text) h += '<div class="b' + (jumbo(m.text) ? ' jumbo' : '') + '">' + rich(c, m.text, p) + end + '</div>';
    else if (!atts) h += '<div class="b none">' + (m.unsent ? 'Unsent message' : '(empty)') + end + '</div>';
    else h += tx ? rx : '';
    if (!tx) h += rx;
    const sub = [];
    if (m.scheduled && !m.deleted) sub.push('Not sent yet' + (m.scheduledFor ? ' · for ' + esc(day(m.scheduledFor.slice(0, 10)) + ' ' + time(m.scheduledFor.slice(11, 16))) : ''));
    if (m.deleted) sub.push(m.scheduled ? 'Deleted before it was sent' : 'Deleted');
    if (m.unsent && m.text) sub.push('Unsent');
    if (m.edited || (m.history || []).length) sub.push('Edited');
    if (m.failed) sub.push('<span class="err">Not delivered</span>');
    if (m.effect) sub.push('Sent with ' + esc(m.effect));
    const tw = c._twin.get(m.uid);
    if (tw) sub.push('Sent by ' + esc(tw.join(' and ')));
    else if (away && last && !tx) sub.push(esc(p));
    if (m === c._status) sub.push(esc(m.status.replace(/\b([01]?\d|2[0-3]):([0-5]\d)\b/g, (t) => time(t.padStart(5, '0')))));
    if (sub.length) h += '<div class="sub">' + sub.join(' · ') + '</div>';
    return h + notes(m) + '</div></div>';
  }
  /** What a tap on a message shows under it. */
  function more(c, m, tools) {
    const bits = [[m.date ? day(m.date) : '', time(m.time, m.approx)].filter(Boolean).join(', '), platOf(c, m)];
    if (m.status) bits.push(m.status);
    if (m.ai) bits.push('copied from a screenshot by AI, so small mistakes are possible');
    const rx = m.reactions.map((r) => r.emoji.replace(/^<a?:(\w+):\d+>$/, ':$1:') + ' ' + who(c, r.by)).join(', ');
    const cp = m.text ? '<button type="button" class="txt" data-copy="' + m.i + '">Copy text</button>' : '';
    return '<div class="more">' + (tools ? tools.replace(/<\/div>$/, cp + '</div>') : '') + '<div>' + esc(bits.filter(Boolean).join(' · ')) + '</div>' + (rx ? '<div>' + esc(rx) + '</div>' : '') +
      m.attachments.filter((a) => a.description && a.description.text).map((a) => '<div class="ds">' + esc(a.description.text) + '<small>' + (/claude/i.test(a.description.source) ? 'Described by Claude' : a.description.edited ? 'Your description' : 'Described by AI on your PC') + '</small></div>').join('') +
      (m.history || []).slice().reverse().map((v) => '<div class="ds">' + esc(v.text) + '<small>Before it was edited' + '</small></div>').join('') +
      (tools ? '' : cp) + '</div>';
  }
  /** At the very top: who it is, since when, and where. */
  function intro(c) {
    const n = c.messages.length, f = c.messages.find((m) => m.date), by = new Map();
    for (const m of c.messages) if (m.sender !== 'System') { const p = platOf(c, m); by.set(p, (by.get(p) || 0) + 1); }
    const o = f && { day: 'numeric', month: 'long', year: 'numeric' };
    return '<div class="intro">' + avatarOf(c) + '<b>' + esc(nameOf(c)) + '</b><div>' + n.toLocaleString(LOC) + ' message' + (n === 1 ? '' : 's') + (f ? ' since ' + dayObj(f.date).toLocaleDateString(LOC, o) : '') + '</div>' +
      (by.size > 1 ? '<div class="i-p">' + [...by].sort((a, b) => b[1] - a[1]).map(([p, k]) => '<span><i style="background:' + plat(p).color + '"></i>' + esc(p) + ' ' + k.toLocaleString(LOC) + '</span>').join('') + '</div>' : '') + '</div>';
  }
  /** messages[from … to) as HTML */
  function range(c, from, to) {
    const ms = c.messages, skip = (m) => c._twinSkip.has(m.uid) || c._callSkip.has(m.uid);
    const near = (i, step) => { for (let j = i + step; j >= 0 && j < ms.length; j += step) if (!skip(ms[j])) return ms[j]; return null; };
    let h = from === 0 ? intro(c) : '';
    for (let i = from; i < to; i++) {
      const m = ms[i];
      if (skip(m)) continue;
      const a = near(i, -1), z = near(i, 1);
      if (i === c._newAt) h += '<div class="newl"><span>New</span></div>';
      if (!a || a.date !== m.date) h += '<h2 class="day">' + esc(day(m.date)) + (m.time ? ' <span>' + time(m.time, m.approx) + '</span>' : '') + '</h2>';
      else if (gap(a, m) >= 60) h += '<div class="tsep">' + time(m.time, m.approx) + '</div>';
      if (m.sender === 'System') { h += system(c, m); continue; }
      let first = !joins(c, a, m) || i === c._newAt;
      if (tx) {      // where it was sent, when that changes
        const p = platOf(c, m), def = F.defaultService(c.meta);
        let b = null; for (let j = i - 1; j >= 0 && j > i - 40; j--) if (!skip(ms[j]) && ms[j].sender !== 'System') { b = ms[j]; break; }
        if (b ? !F.samePlatform(p, platOf(c, b)) || (b.date !== m.date && !F.samePlatform(p, def)) : !F.samePlatform(p, def)) { h += '<div class="psep"><i style="background:' + plat(p).color + '"></i>' + esc(p) + '</div>'; first = true; }
      }
      h += message(c, m, first, !joins(c, m, z));
    }
    return h;
  }
  function prepare(c) {
    c.messages.forEach((m, i) => { m.i = i; });
    let z = null; for (let i = c.messages.length - 1; i >= 0 && !z; i--) { const m = c.messages[i]; if (m.sender !== 'System' && !m.scheduled) z = m; }
    c._status = z && z.sender === 'Me' && z.status && !z.deleted && !z.unsent ? z : null;      // "Read 9:41 pm" under what you sent last
    pairCalls(c); pairTwins(c); c._members = c._names = null; }
  function preview(c) {
    let m = null;
    for (let i = c.messages.length - 1; i >= 0; i--) { const x = c.messages[i]; if (!x.scheduled && !x.deleted) { m = x; break; } }
    if (!m) return '';
    const a = m.attachments[0], x = call(m);
    const body = m.sender === 'System' ? (x ? (x.missed ? 'Missed call' : 'Call') : m.text) : m.unsent ? 'Unsent a message' : plain(c, m) || (a ? ({ photo: 'Photo', video: 'Video', 'voice memo': 'Voice message', audio: 'Audio', gif: 'GIF', sticker: 'Sticker' }[a.kind] || a.desc || a.kind) : '');
    return emoji(esc((m.sender === 'Me' ? 'You: ' : isGroup(c) && m.sender !== 'System' ? who(c, m.sender) + ': ' : '') + body.replace(/\s+/g, ' ').slice(0, 160)));
  }

  const svg = (d, w) => '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="' + (w || 2) + '" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + d + '</svg>';
  const ICON = {
    up: svg('<path d="M12 20V5M5.5 11.5 12 5l6.5 6.5"/>', 2.6), check: svg('<path d="m5 12.500 4.500 4.500L19 7.500"/>', 2.4), reply: svg('<path d="M9.5 14.5L4.5 9.5l5-5"/><path d="M19.5 19.5v-4a6 6 0 0 0-6-6h-9"/>', 1.9), note: svg('<path d="M5 4h14v11l-5 5H5z"/><path d="M14 20v-5h5"/>'), date: svg('<rect x="4" y="5.5" width="16" height="14.5" rx="2.5"/><path d="M4 10h16M8.500 3v4M15.500 3v4"/>'), share: svg('<path d="M12 15V3.500M7.500 8 12 3.500 16.500 8"/><path d="M6 12H5v8.500h14V12h-1"/>'), next: svg('<path d="m9 4 8 8-8 8"/>', 2.4), plus: svg('<path d="M12 5v14M5 12h14"/>', 2.2), bell: svg('<path d="M6 10a6 6 0 0 1 12 0c0 5 2 6.500 2 6.500H4S6 15 6 10"/><path d="M10 20a2.200 2.200 0 0 0 4 0"/>'),
    back: svg('<path d="M15 4 7 12l8 8"/>', 2.4), find: svg('<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>'), more: svg('<circle cx="12" cy="12" r="9"/><path d="M8 12h.01M12 12h.01M16 12h.01"/>'),
    down: svg('<path d="m6 9 6 6 6-6"/>', 2.4), x: svg('<path d="M6 6l12 12M18 6 6 18"/>', 2.4), play: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7 4.5v15a1 1 0 0 0 1.5.86l12-7.5a1 1 0 0 0 0-1.72l-12-7.5A1 1 0 0 0 7 4.5z"/></svg>',
    pause: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="6" y="4.5" width="4.2" height="15" rx="1.2"/><rect x="13.8" y="4.5" width="4.2" height="15" rx="1.2"/></svg>',
    file: svg('<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/>'), link: svg('<path d="M10 14a4 4 0 0 0 6 .4l3-3a4 4 0 0 0-5.7-5.7l-1.2 1.2"/><path d="M14 10a4 4 0 0 0-6-.4l-3 3a4 4 0 0 0 5.7 5.7l1.2-1.2"/>'),
    phone: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M6.6 3.2 9 3a1.5 1.5 0 0 1 1.5 1l1 2.900a1.500 1.500 0 0 1-.4 1.600L9.700 9.900a11 11 0 0 0 4.400 4.400l1.400-1.400a1.500 1.500 0 0 1 1.600-.4l2.900 1a1.500 1.500 0 0 1 1 1.500l-.2 2.400a2.500 2.500 0 0 1-2.700 2.300A16 16 0 0 1 4.300 5.900 2.500 2.500 0 0 1 6.600 3.200z"/></svg>',
    people: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="9" cy="9" r="3.4"/><path d="M2.800 18.500c0-3.200 2.800-5 6.200-5s6.200 1.800 6.200 5z"/><circle cx="16.800" cy="9.600" r="2.600"/><path d="M16.700 18.500h4.700c0-2.800-2-4.600-4.900-4.600-.6 0-1.100.1-1.600.2 1.100 1 1.800 2.500 1.800 4.400z"/></svg>'
  };

  return { esc, dims, call, time, day, short, today, addDays, plat, rich, text, plain, who, member, avatar, avatarOf, avatarIn, nameOf, isGroup, platOf, stem, kindOf, att, range, prepare, preview, more, emoji, dataUrl, ICON, transcript, label, headOf, meAvatar, styleOf,
    withStyle: (st, fn) => { est = st; try { return fn(); } finally { est = ''; } }, setEmoji: (m) => { emap = m; }, setLayout: (t) => { tx = t; }, get tx() { return tx; },
    setPrefs: (p) => { P = p || {}; }, setPeople: (m) => { people = m; }, setMark: (re) => { mark = re; } };
})();
