'use strict';
/*
 * Drafts (2.9): replies the owner works out with Claude (or by himself), shown in the Draft panel, every change kept.
 *
 * The draft being worked on is a small file of its own, Data/Drafts/<conversation>.md (the same name as the
 * conversation's file), so Claude can read and add to it without opening the big conversation file:
 *
 *   ---
 *   format: messages-draft/1
 *   conversation: Jane Smith
 *   platform: Discord
 *   ---
 *
 *   # Draft to Jane Smith
 *
 *   *(legend)*
 *
 *   ## Version 1 · 2026-12-17 19:20 · Claude
 *   *First go: short and warm.*
 *
 *   > hey!! yes i'm free saturday
 *   >
 *   > after 2 though
 *
 *   > what time were you thinking?
 *
 * Each version is a set of messages (bubbles): blocks of "> " lines, separated by a blank line. A message that replies
 * to one in the conversation has a line just before it (2.13): Reply to: 2026-12-18 21:48 · Tom · "first words…".
 * Reactions (2.44) are part of a version too, before its messages: React: ❤️ · 2026-12-18 21:48 · Tom · "first words…",
 * one line each. They're made first when it's sent, and a version can be only reactions.
 * `markup: messages` (2.13) says the messages are written in Messages markdown (markup.js), turned into each app's own
 * formatting when it's sent; a draft without it was written in its platform's formatting. Versions are only ever
 * added: if an earlier one is changed or removed, the app puts it back and keeps the changed text as a new version.
 * When the owner sends it (the synced messages match a version), the file moves to Data/Drafts/Sent/<conversation>/
 * with the messages it became (`sent:`), out of the way of anything reading the conversation; the message menu has
 * "Drafting history…". The pure part (Drafts) is tested in Node: App/dev/test-drafts.js.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.Drafts = api;
})(typeof self !== 'undefined' ? self : this, function () {
  const VERSION_RE = /^##\s+Version\s+(\d+)\s*(?:·\s*(\d{4}-\d\d-\d\d)(?:\s+(\d{1,2}:\d\d))?)?\s*(?:·\s*(.*?))?\s*$/i;
  const LEGEND = '*Drafts of the owner’s next message(s), newest version last. Each version: `## Version N · YYYY-MM-DD HH:MM · Claude` (or `You`), an optional line in italics saying what changed, then the messages: each message is a block of "> " lines, and a blank line separates messages. A message that replies to one in the conversation has a `Reply to: YYYY-MM-DD HH:MM · Sender · "its first words"` line just before it. A reaction to one of theirs is a line before the messages: `React: ❤️ · YYYY-MM-DD HH:MM · Sender · "its first words"` (made first when it’s sent; a version can be only reactions). Earlier versions are never changed: add a new version instead. With `markup: messages` above, messages are written in Messages markdown (**bold**, *italic*, ~~strike~~, Discord’s other markdown, {big}iMessage effects{/big}), which the app turns into each app’s own formatting when it sends them; otherwise in the formatting of the app it will be sent on.*';
  // 2.17: ideas and comments, which are never sent, before the versions
  const LEGEND2 = '*`## Ideas`: messages being considered, not in the draft (never sent): `### Idea N · YYYY-MM-DD HH:MM · Claude` (or `You`), optionally `Instead of: version V, message M` (an alternative to that message), then the message as "> " lines. `## Comments`: notes about the draft, never sent: `### Comment N · YYYY-MM-DD HH:MM · Claude` (or `You`), then ` · reply to N` for a reply and ` · resolved in version V on` once dealt with in version V (it stays open in the versions before); then `On: version V, message M` (or `idea N`), with ` · "the words it’s about"` for part of the message (`version V, messages A to B` for several; no `On:` line = the whole draft; a second `On:` line = where that is in a later version); then the comment. Each version has its comments as they were: ` · in version V on` says when one came in (or `in versions V to W`: it was taken out after W), and `#### In version V on` comes before what a comment says from then on. Ideas marked ` · earlier draft` were left over from a draft since sent or discarded: probably not for this one. Ideas and comments can be changed; versions can’t. To put an idea away, add ` · archived` to its heading.*';
  // 2.21: ideas put away, in a file of their own (Data/Drafts/Archived ideas/<conversation>.md)
  const LEGEND_ARCH = '*Ideas put away while drafting to them: not in use, and never sent. No need to read them when drafting, unless the owner asks about one. Each: `### Idea N · when it was written · who by · archived when`, then the message as "> " lines, with any comments on it under `## Comments`. Messages brings one back from here when the owner restores it (Draft panel → Ideas → the box icon).*';
  const REPLY_RE = /^Reply to:\s*(.+?)\s*$/i;
  const REACT_RE = /^React(?:ion)?:\s*(\S+)\s*(?:·|to\b:?)\s*(.+?)\s*$/i;
  const SECTION_RE = /^##\s+(Ideas|Comments)\s*:?\s*$/i;
  const IDEA_RE = /^###\s+Idea\b\s*#?(\d+)?\s*(.*)$/i;
  const COMMENT_RE = /^###\s+Comment\b\s*#?(\d+)?\s*(.*)$/i;
  const EDIT_RE = /^####\s+(?:In|From|Since)\s+versions?\s+([^·]+?)\s*(·.*)?$/i;
  const INSTEAD_RE = /^Instead of:\s*(.+?)\s*$/i;
  const ON_RE = /^On:\s*(.+?)\s*$/i;

  /* 2.84: versions something holds for: "4 on", "2 to 3", "2 to 3, 6 on" → [{ a, b }], b null for "on". A bare "4" is "4 on" (from: what's done in a version carries on). */
  function readRuns(s, from) {
    const out = [];
    for (const p of String(s).split(/\s*(?:,|and)\s*/)) {
      const m = /^(\d+)(?:\s*(?:to|-|–)\s*(\d+)|\s*(on|onwards?|only))?$/i.exec(p.trim()); if (!m) return null;
      out.push({ a: +m[1], b: m[2] ? +m[2] : /^only$/i.test(m[3] || '') ? +m[1] : m[3] || from ? null : +m[1] });
    }
    return out.length ? out : null;
  }
  const sayRuns = (runs) => 'version' + (runs.length > 1 || (runs[0].b != null && runs[0].b !== runs[0].a) ? 's ' : ' ') + runs.map((r) => (r.b == null ? r.a + ' on' : r.b === r.a ? r.a + ' only' : r.a + ' to ' + r.b)).join(', ');
  const inRuns = (runs, n) => runs.some((r) => n >= r.a && (r.b == null || n <= r.b));
  /** The same from version n on: on or off. What was before stays. */
  function runsFrom(runs, n, on) {
    const out = runs.filter((r) => r.a < n).map((r) => ({ a: r.a, b: r.b == null || r.b >= n ? n - 1 : r.b })), last = out[out.length - 1];
    if (on) { if (last && last.b === n - 1) last.b = null; else out.push({ a: n, b: null }); }
    return out;
  }

  /** " · 2026-12-20 10:05 · Claude · reply to 2 · resolved" (any order) → its parts. */
  function headBits(rest) {
    const o = { date: '', time: '', author: '', replyTo: null, resolved: false };
    for (const b of String(rest || '').split('·').map((s) => s.trim()).filter(Boolean)) {
      let m;
      if ((m = /^(\d{4}-\d\d-\d\d)(?:\s+(\d{1,2}:\d\d))?$/.exec(b))) { o.date = m[1]; o.time = m[2] ? m[2].padStart(5, '0') : ''; }
      else if ((m = /^(?:a\s+)?(?:reply|replying)\s+to\s+(?:comment\s+)?#?(\d+)$/i.exec(b))) o.replyTo = +m[1];
      else if (/^resolved$/i.test(b)) o.resolved = true;
      else if ((m = /^resolved\s+(?:in|from|since)\s+versions?\s+(.+)$/i.exec(b)) && readRuns(m[1], true)) o.done = readRuns(m[1], true);   // 2.84
      else if ((m = /^(?:in|from|since)\s+versions?\s+(.+)$/i.exec(b)) && readRuns(m[1], true)) o.span = readRuns(m[1], true);
      else if (/^(?:from\s+)?(?:an?\s+)?earlier(?:\s+drafts?)?$/i.test(b)) o.earlier = true;   // 2.21, ideas only
      else if ((m = /^archived(?:\s+(\d{4}-\d\d-\d\d)(?:\s+(\d{1,2}:\d\d))?)?$/i.exec(b))) o.archived = { date: m[1] || '', time: m[2] ? m[2].padStart(5, '0') : '' };
      else if (!o.author) o.author = b;
    }
    return o;
  }
  /**
   * What a comment is about, or what an idea is an alternative to:
   * "version 3, message 2 · "some words"" → { v: 3, m: 1, quote }   (m counts from 0 here, from 1 in the file)
   * "version 3" → { v: 3 } · "idea 4 · "words"" → { idea: 4, quote } · "the whole draft" → null · anything else → { raw }.
   */
  function parseOn(s) {
    const orig = String(s || '').trim();
    // 2.86: several messages: m is the last (where it's shown, so what reads only m and quote stays right), from the first; the words in each, if only some
    const r = /^version\s+(\d+)\s*,?\s*messages\s+#?(\d+)\s*(?:to|-|–)\s*#?(\d+)((?:\s*·\s*(?:from|to)\s+["“][^"“”]*["”])*)$/i.exec(orig);
    if (r && +r[2] > 0 && +r[3] > +r[2]) { const w = (k) => { const x = new RegExp('·\\s*' + k + '\\s+["“]([^"“”]*)["”]', 'i').exec(r[4]); return (x && x[1].trim()) || null; }; return { v: +r[1], m: +r[3] - 1, from: +r[2] - 1, quote: w('to'), quoteFrom: w('from') }; }
    let rest = orig, quote = null;
    const q = /^(.*?)\s*(?:·|,|:)?\s*["“]([\s\S]*)["”]\s*$/.exec(rest);
    if (q && q[1]) { rest = q[1].trim(); quote = q[2].replace(/\s+/g, ' ').trim() || null; }
    let m = /^version\s+(\d+)(?:\s*(?:,|·)?\s*message\s+#?(\d+))?$/i.exec(rest);
    if (m) return m[2] ? { v: +m[1], m: +m[2] - 1, quote } : { v: +m[1] };
    if ((m = /^v(\d+)\s*m(\d+)$/i.exec(rest))) return { v: +m[1], m: +m[2] - 1, quote };
    if ((m = /^idea\s+#?(\d+)$/i.exec(rest))) return { idea: +m[1], quote };
    if ((m = /^unsaved\s+message\s+#?(\d+)$/i.exec(rest))) return { work: +m[1], quote };   // 2.17.1: in the version the owner is writing (Drafts/Working)
    if (/^(the\s+)?(whole\s+)?(draft|everything)$/i.test(orig)) return null;
    return { raw: orig };
  }
  function formatOn(on) {
    if (!on) return '';
    if (on.raw) return on.raw;
    if (on.from != null && on.v != null && on.from < on.m) { const q = (k, t) => (t ? ' · ' + k + ' "' + String(t).replace(/\s+/g, ' ').replace(/["“”]/g, "'") + '"' : ''); return 'version ' + on.v + ', messages ' + (on.from + 1) + ' to ' + (on.m + 1) + q('from', on.quoteFrom) + q('to', on.quote); }
    const s = on.idea != null ? 'idea ' + on.idea : on.work != null ? 'unsaved message ' + on.work : 'version ' + on.v + (on.m != null ? ', message ' + (on.m + 1) : '');
    return s + (on.quote ? ' · "' + String(on.quote).replace(/\s+/g, ' ') + '"' : '');
  }
  const headDate = (x) => (x.date ? ' · ' + x.date + (x.time ? ' ' + x.time : '') : '') + (x.author ? ' · ' + x.author : '');

  function parse(text) {
    const lines = String(text || '').replace(/\r/g, '').split('\n');
    const meta = {};
    let i = 0;
    if (lines[0] === '---') {
      i = 1;
      let key = null;
      for (; i < lines.length && lines[i] !== '---'; i++) {
        const l = lines[i];
        if (key && /^ {2}/.test(l)) { meta[key] += (meta[key] ? '\n' : '') + l.slice(2); continue; }
        const m = /^([\w-]+):\s*(.*)$/.exec(l);
        if (!m) continue;
        if (m[2] === '|') { key = m[1]; meta[key] = ''; } else { key = null; meta[m[1]] = m[2].trim(); }
      }
      i++;
    }
    const versions = [], ideas = [], comments = [];
    let cur = null, msg = null, pendingReply = null, mode = null, idea = null, cm = null;
    for (; i < lines.length; i++) {
      const l = lines[i];
      const vm = VERSION_RE.exec(l);
      if (vm) { mode = 'version'; cur = { n: +vm[1], date: vm[2] || '', time: vm[3] ? vm[3].padStart(5, '0') : '', author: (vm[4] || '').trim(), note: '', messages: [], replies: [], reacts: [] }; versions.push(cur); msg = null; pendingReply = null; continue; }
      const sm = SECTION_RE.exec(l);
      if (sm) { mode = sm[1].toLowerCase(); cur = null; msg = null; idea = null; cm = null; continue; }
      if (/^##\s/.test(l)) { mode = null; cur = null; msg = null; idea = null; cm = null; continue; }   // some other heading ends a section
      if (mode === 'ideas') {
        const im = IDEA_RE.exec(l);
        if (im) { idea = Object.assign({ id: im[1] ? +im[1] : null, text: null, reply: null, instead: null }, headBits(im[2])); delete idea.replyTo; delete idea.resolved; ideas.push(idea); msg = null; continue; }
        if (!idea) continue;
        if (l.startsWith('> ') || l === '>') {
          // a second message under one heading is an idea of its own
          if (!msg && idea.text != null) { idea = { id: null, date: idea.date, time: idea.time, author: idea.author, text: null, reply: null, instead: null, ...(idea.earlier ? { earlier: true } : {}), ...(idea.archived ? { archived: idea.archived } : {}) }; ideas.push(idea); }
          if (!msg) { msg = []; idea.text = ''; }
          msg.push(l === '>' ? '' : l.slice(2));
          idea.text = msg.join('\n');
          continue;
        }
        msg = null;
        let m;
        if (idea.text == null && (m = INSTEAD_RE.exec(l))) { idea.instead = parseOn(m[1]); continue; }
        if (idea.text == null && (m = REPLY_RE.exec(l))) { idea.reply = m[1]; continue; }
        continue;
      }
      if (mode === 'comments') {
        const cmm = COMMENT_RE.exec(l);
        if (cmm) { cm = Object.assign({ id: cmm[1] ? +cmm[1] : null, on: null, lines: [] }, headBits(cmm[2])); comments.push(cm); continue; }
        if (!cm) continue;
        const om = !cm.lines.some((x) => x.trim()) && !cm.hasOn ? ON_RE.exec(l) : null;
        if (om) { cm.on = parseOn(om[1]); cm.hasOn = true; continue; }
        const mv = cm.hasOn && !cm.lines.some((x) => x.trim()) ? ON_RE.exec(l) : null, to = mv && parseOn(mv[1]);      // 2.84: where it is in a later version
        if (to && to.v != null && to.m != null && cm.on && cm.on.v != null) { (cm.moved = cm.moved || []).push(to); continue; }
        const em = EDIT_RE.exec(l), runs = em && readRuns(em[1], true);      // 2.84: what it says from a version on
        if (runs) { const b = headBits(em[2]); cm.edits = cm.edits || []; cm.first = cm.first || cm.lines; cm.lines = []; cm.edits.push({ runs, date: b.date, time: b.time, lines: cm.lines }); continue; }
        cm.lines.push(/^\\+#/.test(l) ? l.slice(1) : l);
        continue;
      }
      if (!cur) continue;
      if (l.startsWith('> ') || l === '>') { if (!msg) { msg = []; cur.messages.push(msg); cur.replies.push(pendingReply); pendingReply = null; } msg.push(l === '>' ? '' : l.slice(2)); continue; }
      msg = null;
      const rm = REPLY_RE.exec(l);
      if (rm) { pendingReply = rm[1]; continue; }
      const xm = REACT_RE.exec(l);
      if (xm) { if (!cur.reacts.some((r) => r.emoji === xm[1] && r.ref === xm[2])) cur.reacts.push({ emoji: xm[1], ref: xm[2] }); continue; }
      const t = l.trim();
      if (!cur.messages.length && !cur.note && /^\*[^*].*\*$/.test(t)) cur.note = t.slice(1, -1).trim();
    }
    for (const v of versions) {
      const keep = v.messages.map((m) => m.join('\n').replace(/\s+$/, '')).map((t, i) => ({ t, r: v.replies[i] || null })).filter((x) => x.t.trim() !== '');
      v.messages = keep.map((x) => x.t);
      v.replies = keep.map((x) => x.r);
      if (!v.replies.some(Boolean)) delete v.replies;   // only there when a message replies
      if (!v.reacts.length) delete v.reacts;
    }
    // ideas and comments: numbered (ones written without a number get the next free one), empty ones dropped
    const outIdeas = ideas.filter((x) => x.text != null && x.text.replace(/\s+$/, '').trim()).map((x) => Object.assign(x, { text: x.text.replace(/\s+$/, '') }));
    number(outIdeas);
    const outComments = comments.map((c) => {
      const words = (l) => l.join('\n').replace(/^(?:[ \t]*\n)+/, '').replace(/\s+$/, '');
      const o = { id: c.id, date: c.date, time: c.time, author: c.author, on: c.on, replyTo: c.replyTo, resolved: c.resolved, text: words(c.first || c.lines) };
      if (o.replyTo != null) o.on = null; else if (c.moved) o.moved = c.moved;
      if (c.span) o.span = c.span;
      if (c.done) { o.done = c.done; o.resolved = c.done.some((r) => r.b == null); }
      if (c.edits) { const l = c.edits.map((e) => ({ runs: e.runs, date: e.date, time: e.time, text: words(e.lines) })).filter((e) => e.text.trim()); if (l.length) { o.edits = l; o.first = o.text; const e = l.filter((x) => x.runs.some((r) => r.b == null)).pop(); if (e) o.text = e.text; } }
      return o;
    }).filter((c) => c.text.trim());
    number(outComments);
    return { meta, versions, ideas: outIdeas, comments: outComments };
  }
  /** Gives every item without an id (or with one used twice) the next free number. */
  function number(list) {
    const used = new Set();
    let next = Math.max(0, ...list.map((x) => (x.id > 0 ? x.id : 0))) + 1;
    for (const x of list) {
      if (x.id > 0 && !used.has(x.id)) used.add(x.id);
      else { x.id = next++; used.add(x.id); }
    }
  }
  const nextId = (list) => Math.max(0, ...(list || []).map((x) => x.id || 0)) + 1;

  function serialize(d, name) {
    const meta = Object.assign({ format: 'messages-draft/1' }, d.meta || {});
    if (name) meta.conversation = name;
    const out = ['---'];
    for (const k of ['format', 'conversation', 'platform', 'markup', 'started', 'sent_at', 'sent', 'reacted', 'discarded_at']) {
      if (meta[k] == null || meta[k] === '') continue;
      const v = String(meta[k]);
      if (v.includes('\n')) { out.push(k + ': |'); for (const l of v.split('\n')) out.push('  ' + l); } else out.push(k + ': ' + v);
    }
    out.push('---', '', '# Draft to ' + (meta.conversation || 'someone'), '', LEGEND);
    const ideas = d.ideas || [], comments = d.comments || [];
    if (ideas.length || comments.length) out.push('', LEGEND2);
    extrasOut(out, ideas, comments);
    for (const v of d.versions) {
      out.push('', '## Version ' + v.n + (v.date ? ' · ' + v.date + (v.time ? ' ' + v.time : '') : '') + (v.author ? ' · ' + v.author : ''));
      if (v.note) out.push('*' + v.note.replace(/\s+/g, ' ').replace(/^\*+|\*+$/g, '') + '*');
      if (v.reacts && v.reacts.length) { out.push(''); for (const r of v.reacts) out.push('React: ' + r.emoji + ' · ' + r.ref); }
      v.messages.forEach((m, i) => {
        out.push('');
        if (v.replies && v.replies[i]) out.push('Reply to: ' + v.replies[i]);
        for (const l of String(m).split('\n')) out.push(l === '' ? '>' : '> ' + l);
      });
    }
    return out.join('\n') + '\n';
  }
  /** The ideas and comments sections (a draft's, or the archive's): ideas from earlier drafts after the others. */
  function extrasOut(out, ideas, comments) {
    if (ideas.length) {
      out.push('', '## Ideas');
      for (const x of ideas.filter((y) => !y.earlier).concat(ideas.filter((y) => y.earlier))) {
        out.push('', '### Idea ' + x.id + headDate(x) + (x.earlier ? ' · earlier draft' : '') + (x.archived ? ' · archived' + (x.archived.date ? ' ' + x.archived.date + (x.archived.time ? ' ' + x.archived.time : '') : '') : ''));
        if (x.instead) out.push('Instead of: ' + formatOn(x.instead));
        if (x.reply) out.push('Reply to: ' + x.reply);
        for (const l of String(x.text).split('\n')) out.push(l === '' ? '>' : '> ' + l);
      }
    }
    if (comments.length) {
      out.push('', '## Comments');
      for (const c of comments) {
        out.push('', '### Comment ' + c.id + headDate(c) + (c.replyTo != null ? ' · reply to ' + c.replyTo : '') + (c.span && c.span.length ? ' · in ' + sayRuns(c.span) : '') + (c.done && c.done.length ? ' · resolved in ' + sayRuns(c.done) : c.resolved ? ' · resolved' : ''));
        if (c.on && c.replyTo == null) for (const on of [c.on].concat(c.moved || [])) out.push('On: ' + formatOn(on));
        const put = (t) => { for (const l of String(t).split('\n')) out.push(/^\\*#/.test(l) ? '\\' + l : l); };
        put(c.edits ? c.first : c.text);
        for (const e of c.edits || []) { out.push('#### In ' + sayRuns(e.runs) + headDate(e)); put(e.text); }
      }
    }
  }

  /* ------------------------------------------------------------ 2.21: archived ideas */
  const emptyArchive = () => ({ meta: { markup: 'messages' }, versions: [], ideas: [], comments: [] });
  function serializeArchive(a, name) {
    const out = ['---', 'format: messages-ideas/1', 'conversation: ' + (name || (a.meta && a.meta.conversation) || ''), 'markup: messages', '---', '',
      '# Archived ideas for ' + (name || (a.meta && a.meta.conversation) || 'someone'), '', LEGEND_ARCH];
    extrasOut(out, a.ideas || [], a.comments || []);
    return out.join('\n') + '\n';
  }
  /**
   * Moves ideas (by id) from a draft into the archive, with their comments. The archive numbers its own; an alternative
   * keeps the first words of the message it was for, as version numbers mean nothing there. md(text): the idea in
   * Messages markdown; plain(text): a message's words. → what unarchiving exactly needs (undoArchive), in order.
   */
  function archiveIdeas(d, arch, ids, now, md, plain) {
    const moved = [];
    for (const id of ids) {
      const at = d.ideas.findIndex((x) => x.id === id);
      if (at < 0) continue;
      const x = d.ideas[at];
      const drop = threads(d.comments).filter((t) => t.root.on && t.root.on.idea === id).flatMap((t) => [t.root, ...t.replies]);
      const nx = { id: nextId(arch.ideas), date: x.date, time: x.time, author: x.author, text: md ? md(x.text) : x.text, reply: x.reply || null, instead: null, archived: { date: now.date, time: now.time } };
      if (x.earlier) nx.earlier = true;
      if (x.instead && x.instead.raw) nx.instead = x.instead;
      else if (x.instead && x.instead.m != null) {
        const v = d.versions.find((y) => y.n === x.instead.v);
        const w = v && v.messages[x.instead.m] != null ? (plain ? plain(v.messages[x.instead.m]) : v.messages[x.instead.m]).replace(/\s+/g, ' ').trim() : '';
        if (w) nx.instead = { raw: '"' + (w.length > 100 ? w.slice(0, 100).trim() + '…' : w) + '"' };
      }
      const map = new Map();
      for (const c of drop) map.set(c.id, nextId(arch.comments) + map.size);
      arch.ideas.push(nx);
      arch.comments.push(...drop.map((c) => Object.assign({}, c, { id: map.get(c.id), replyTo: c.replyTo != null ? map.get(c.replyTo) || null : null, on: c.on ? { idea: nx.id, quote: c.on.quote || null } : null })));
      d.ideas.splice(at, 1);
      d.comments = d.comments.filter((c) => !drop.includes(c));
      moved.push({ archId: nx.id, at, idea: x, comments: drop });
    }
    return moved;
  }
  /** Takes an idea out of the archive with its comments: { idea, comments } or null. */
  function takeArchived(arch, id) {
    const i = arch.ideas.findIndex((x) => x.id === id);
    if (i < 0) return null;
    const drop = threads(arch.comments).filter((t) => t.root.on && t.root.on.idea === id).flatMap((t) => [t.root, ...t.replies]);
    arch.comments = arch.comments.filter((c) => !drop.includes(c));
    return { idea: arch.ideas.splice(i, 1)[0], comments: drop };
  }
  /** Puts back exactly what archiveIdeas moved (skipping any already restored). → how many. */
  function undoArchive(d, arch, moved) {
    let n = 0;
    for (const m of moved.slice().reverse()) {
      if (!takeArchived(arch, m.archId)) continue;
      const idea = Object.assign({}, m.idea);
      putBack(d, idea, m.comments, m.at);
      n++;
    }
    return n;
  }
  function putBack(d, idea, comments, at) {
    if (idea.id == null || d.ideas.some((x) => x.id === idea.id)) idea.id = nextId(d.ideas);
    delete idea.archived;
    d.ideas.splice(Math.min(at, d.ideas.length), 0, idea);
    const map = new Map();
    const used = new Set(d.comments.map((c) => c.id));
    let next = Math.max(nextId(d.comments), nextId(comments));
    for (const c of comments) { const id = used.has(c.id) ? next++ : c.id; used.add(id); map.set(c.id, id); }
    for (const c of comments) d.comments.push(Object.assign({}, c, { id: map.get(c.id), replyTo: c.replyTo != null ? map.get(c.replyTo) : null, on: c.on ? { idea: idea.id, quote: c.on.quote || null } : null }));
    return idea.id;
  }
  /** Back from the archive to the draft's ideas, at the top, as one for this draft. → its id there, or null. */
  function restoreIdea(d, arch, id, plain) {
    const t = takeArchived(arch, id);
    if (!t) return null;
    const x = t.idea;
    const idea = { id: nextId(d.ideas), date: x.date, time: x.time, author: x.author, text: x.text, reply: x.reply || null, instead: null };
    // still an alternative to a message, if that message is in the draft now
    const last = d.versions[d.versions.length - 1];
    if (last && x.instead && x.instead.raw) {
      const w = normQ(x.instead.raw).replace(/^"|"$/g, '').replace(/…$/, '');
      const m = w ? last.messages.findIndex((y) => { const p = normQ(plain ? plain(y) : y); return /…"$/.test(x.instead.raw) ? p.startsWith(w) : p === w; }) : -1;
      if (m >= 0) idea.instead = { v: last.n, m };
    }
    return putBack(d, idea, t.comments.map((c, i) => Object.assign({}, c)), 0);
  }

  /** What makes a version itself (its number aside). */
  function sig(v) { return JSON.stringify([v.date, v.time, v.author, v.note, v.messages].concat(v.replies && v.replies.some(Boolean) ? [v.replies] : [], v.reacts && v.reacts.length ? [{ reacts: v.reacts.map((r) => [r.emoji, r.ref]) }] : [])); }

  /**
   * Keeps versions from ever changing: the ones seen before (known), as they were, then every version in the file
   * that isn't one of them, numbered on. → { versions, changed } (changed: the file needs writing back).
   */
  function protect(known, parsed) {
    if (!known || !known.length) return { versions: parsed, changed: false };
    const seen = new Set(known.map(sig));
    const out = known.map((v) => Object.assign({}, v));
    const byN = new Map(known.map((v) => [v.n, v]));
    for (const v of parsed) {
      if (seen.has(sig(v))) continue;
      const c = Object.assign({}, v);
      if (byN.has(v.n)) c.note = 'An altered copy of version ' + v.n + ', kept as a new version (earlier versions never change).' + (v.note && v.note !== byN.get(v.n).note ? ' ' + v.note : '');
      out.push(c);
    }
    out.forEach((v, i) => { v.n = i + 1; });
    const changed = out.length !== parsed.length || out.some((v, i) => sig(v) !== sig(parsed[i]) || v.n !== parsed[i].n);
    return { versions: out, changed };
  }

  /* ------------------------------------------------------------ differences between versions */
  const tokens = (s) => String(s || '').match(/\s+|[^\s]+/g) || [];
  /** Word by word: [{ op: '=' | '+' | '-', s }]. */
  function diffWords(a, b) {
    const A = tokens(a), B = tokens(b);
    if (A.length * B.length > 4e6) return [{ op: '-', s: a }, { op: '+', s: b }];
    const n = A.length, m = B.length;
    const L = Array.from({ length: n + 1 }, () => new Uint16Array(m + 1));
    for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) L[i][j] = A[i] === B[j] ? L[i + 1][j + 1] + 1 : Math.max(L[i + 1][j], L[i][j + 1]);
    const tk = [];
    let i = 0, j = 0;
    while (i < n && j < m) {
      if (A[i] === B[j]) { tk.push({ op: '=', s: A[i] }); i++; j++; }
      else if (L[i + 1][j] >= L[i][j + 1]) tk.push({ op: '-', s: A[i++] });
      else tk.push({ op: '+', s: B[j++] });
    }
    while (i < n) tk.push({ op: '-', s: A[i++] });
    while (j < m) tk.push({ op: '+', s: B[j++] });
    // changes only a space apart read as one: the old words, then the new ones ("were you thinking" → "suits you")
    const out = [];
    const push = (op, s) => { if (!s) return; const last = out[out.length - 1]; if (last && last.op === op) last.s += s; else out.push({ op, s }); };
    for (let k = 0; k < tk.length;) {
      if (tk[k].op === '=') { push('=', tk[k].s); k++; continue; }
      let e = k, del = '', add = '';
      while (e < tk.length && (tk[e].op !== '=' || (/^\s+$/.test(tk[e].s) && e + 1 < tk.length && tk[e + 1].op !== '=' && tk[e + 1].op !== undefined))) {
        if (tk[e].op !== '+') del += tk[e].s;
        if (tk[e].op !== '-') add += tk[e].s;
        e++;
      }
      push('-', del); push('+', add);
      k = e;
    }
    return out;
  }

  /** Pairs up the messages of two versions: [{ a: index | null, b: index | null }] in order. */
  function alignMessages(A, B) {
    const n = A.length, m = B.length;
    const L = Array.from({ length: n + 1 }, () => new Array(m + 1).fill(0));
    for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) L[i][j] = A[i] === B[j] ? L[i + 1][j + 1] + 1 : Math.max(L[i + 1][j], L[i][j + 1]);
    const pairs = [];
    let i = 0, j = 0, ga = [], gb = [];
    const flush = () => {
      // unmatched in a gap: the most alike pair up (a changed message), the rest were added or removed
      const k = Math.min(ga.length, gb.length);
      for (let x = 0; x < k; x++) pairs.push({ a: ga[x], b: gb[x] });
      for (let x = k; x < ga.length; x++) pairs.push({ a: ga[x], b: null });
      for (let x = k; x < gb.length; x++) pairs.push({ a: null, b: gb[x] });
      ga = []; gb = [];
    };
    while (i < n && j < m) {
      if (A[i] === B[j]) { flush(); pairs.push({ a: i, b: j }); i++; j++; }
      else if (L[i + 1][j] >= L[i][j + 1]) ga.push(i++);
      else gb.push(j++);
    }
    while (i < n) ga.push(i++);
    while (j < m) gb.push(j++);
    flush();
    // removed messages are shown where they were: before the next message that's still there
    return pairs;
  }

  /* ------------------------------------------------------------ was it sent? */
  /** Words for comparing a draft with what was sent: lower case, no formatting marks or punctuation. */
  function words(s) {
    return String(s || '').replace(/^\[file: Drafts\/Files\/[^\]\n]*\]$/gm, ' ').toLowerCase().replace(/<a?:(\w+):\d+>/g, ' $1 ').replace(/https?:\/\/\S+/g, ' link ')
      .replace(/[*_~|`>#\[\]()]/g, ' ').replace(/[^\p{L}\p{N}\p{Extended_Pictographic}' ]+/gu, ' ').split(/\s+/).filter(Boolean);
  }
  function dice(a, b) {
    if (!a.length || !b.length) return 0;
    const count = new Map();
    for (const w of a) count.set(w, (count.get(w) || 0) + 1);
    let common = 0;
    for (const w of b) { const c = count.get(w); if (c) { common++; count.set(w, c - 1); } }
    return (2 * common) / (a.length + b.length);
  }
  /**
   * The run of sent messages that best matches a draft. draft: its messages; sent: the texts of the owner's messages since
   * the draft began, in order. → { start, count, score } (score 0–1), or null.
   */
  function matchSent(draft, sent) {
    const dw = words(draft.join('\n'));
    if (!dw.length || !sent.length) return null;
    let best = null;
    for (let s = 0; s < sent.length; s++) {
      let acc = [];
      for (let k = 1; s + k <= sent.length && k <= draft.length + 4; k++) {
        acc = acc.concat(words(sent[s + k - 1]));
        const score = dice(dw, acc);
        if (!best || score > best.score + 1e-9) best = { start: s, count: k, score };
      }
    }
    return best;
  }
  /* ------------------------------------------------------------ 2.70: pictures and files (draftpics.js) */
  const FILE_RE = /^\[file: (Drafts\/Files\/[a-z0-9]{6,40}\.[a-z0-9]{1,8}) · ([^\]\n]*)\]$/;
  /** A message's files (the lines it starts with) and its words. → { files: [{ path, name }], text } */
  function filesOf(t) {
    const l = String(t == null ? '' : t).split('\n'), files = [];
    for (let m; l.length && (m = FILE_RE.exec(l[0])); l.shift()) files.push({ path: m[1], name: m[2] || m[1].split('/').pop() });
    return { files, text: files.length ? l.join('\n') : String(t == null ? '' : t) };
  }
  const withFiles = (files, text) => files.map((f) => '[file: ' + f.path + ' · ' + String(f.name || '').replace(/[\]\n\r]/g, ' ').replace(/·/g, '-').trim() + ']').concat(String(text || '').trim() || !files.length ? [text || ''] : []).join('\n');

  /** How alike the draft must be to what was sent to count as sent: short drafts must match closely. */
  function sentEnough(draft, m) {
    if (!m) return false;
    const n = words(draft.join('\n')).length;
    return m.score >= (n <= 3 ? 0.99 : n <= 8 ? 0.75 : 0.6);
  }

  /* ------------------------------------------------------------ 2.17: where a comment or an alternative is now */
  const normQ = (s) => String(s || '').replace(/<a?:(\w+):\d+>/g, ':$1:').replace(/[\u2018\u2019]/g, "'").replace(/[\u201c\u201d]/g, '"').replace(/\s+/g, ' ').trim().toLowerCase();
  const hasQuote = (text, q) => !q || normQ(text).includes(normQ(q));
  /**
   * Where message m (from 0) of version fromN is in version toN, following it through each version in between: the
   * same message, or a changed one still mostly alike, or the same words moved elsewhere. → index, or -1 (it's gone).
   */
  function follow(versions, fromN, m, toN, cache) {
    const vi = versions.findIndex((v) => v.n === fromN), ti = versions.findIndex((v) => v.n === toN);
    if (vi < 0 || ti < 0 || ti < vi || m == null || m < 0) return -1;
    let cur = m;
    if (cur >= versions[vi].messages.length) return -1;
    for (let i = vi; i < ti && cur >= 0; i++) {
      const A = versions[i].messages, B = versions[i + 1].messages;
      const key = i;
      let pairs = cache && cache.get(key);
      if (!pairs) { pairs = alignMessages(A, B); if (cache) cache.set(key, pairs); }
      const p = pairs.find((x) => x.a === cur);
      let next = -1;
      if (p && p.b != null && (A[cur] === B[p.b] || dice(words(A[cur]), words(B[p.b])) >= 0.5)) next = p.b;
      if (next < 0) next = B.indexOf(A[cur]);
      cur = next;
    }
    return cur;
  }
  /**
   * Where a comment's `on` (or an idea's `instead`) is when looking at version viewN:
   * { kind: 'draft' } the whole draft · { kind: 'version', v, later } · { kind: 'idea', id, gone, outdated }
   * · { kind: 'msg', m, later, outdated } (m = index in viewN, -1 when the message has gone; outdated: the message or
   * the words quoted aren't there any more; later: made on a newer version than the one shown).
   * plain(text) gives a message's words without formatting marks.
   */
  function locate(d, on, viewN, plain, cache) {
    plain = plain || ((t) => t);
    if (!on || on.raw) return { kind: 'draft' };
    if (on.work != null) return { kind: 'work', key: on.work };
    if (on.idea != null) {
      const x = (d.ideas || []).find((i) => i.id === on.idea);
      return x ? { kind: 'idea', id: on.idea, outdated: !hasQuote(plain(x.text), on.quote) } : { kind: 'idea', id: on.idea, gone: true, outdated: true };
    }
    if (on.m == null) return { kind: 'version', v: on.v, later: on.v > viewN };
    if (on.v > viewN) return { kind: 'msg', m: -1, later: true, outdated: false };
    const m = follow(d.versions, on.v, on.m, viewN, cache);
    if (m < 0) return { kind: 'msg', m: -1, outdated: true };
    const v = d.versions.find((x) => x.n === viewN);
    const out = { kind: 'msg', m, outdated: !hasQuote(plain(v.messages[m]), on.quote) };
    if (on.from != null) { const a = follow(d.versions, on.v, on.from, viewN, cache); if (a >= 0 && a < m) { out.from = a; out.fromQuote = on.quoteFrom && hasQuote(plain(v.messages[a]), on.quoteFrom) ? on.quoteFrom : null; } }
    return out;
  }
  /**
   * Version v, made elsewhere (the iPhone app) from version `base`, put at the end: ideas that became messages leave the ideas, and messages put aside
   * become ideas, each with its comments. used: [{ id, was, m }]: idea id (its words then) is message m of v. aside: [{ m, instead }]: message m of `base`
   * was put aside (instead: message `instead` of v took its place). What isn't so any more is passed over. md: a message's text in v's own markup.
   * → { used: [idea], aside: [text] }, for the note. (A version written on the computer: draftSaveWork, drafttools.js.)
   */
  function remake(d, v, base, used, aside, plain, md) {
    md = md || ((t) => t);
    const B = d.versions.find((x) => x.n === base), at = (m) => (Number.isInteger(m) && m >= 0 && m < v.messages.length ? m : -1);
    const gone = (used || []).map((u) => ({ x: d.ideas.find((y) => y.id === u.id && normQ(y.text) === normQ(u.was)), m: at(u.m) })).filter((u) => u.x && u.m >= 0);
    const out = B ? (aside || []).filter((a, i, l) => B.messages[a.m] != null && l.findIndex((y) => y.m === a.m) === i).map((a) => ({ m: a.m, to: at(a.instead), id: 0 })) : [];
    const moves = [];
    for (const c of d.comments) {
      const on = (commentAt(d, c, base) || {}).on; if (c.replyTo != null || !on || on.raw) continue;
      const u = on.idea != null ? gone.find((y) => y.x.id === on.idea) : null; if (u) { moves.push(() => commentMoved(d, c, { v: v.n, m: u.m, quote: hasQuote(v.messages[u.m], on.quote) ? on.quote || null : null }, v.n, plain)); continue; }
      if (on.m == null || !out.length || !commentAt(d, c, base).there) continue;
      const L = locate(d, on, base, plain), o = L.kind === 'msg' && L.m >= 0 && !L.later && !L.outdated ? out.find((y) => y.m === L.m) : null;
      if (o) moves.push(() => commentToIdea(d, c, o.id, on.quote, v.n));
    }
    d.versions.push(v); commentsFrom(d, base, v.n);
    for (const o of out) {
      o.id = nextId(d.ideas);
      const x = { id: o.id, date: v.date, time: v.time, author: B.author || 'You', text: md(B.messages[o.m]), reply: (B.replies || [])[o.m] || null, instead: o.to >= 0 ? { v: v.n, m: o.to } : null };
      const k = o.to >= 0 ? d.ideas.findIndex((y) => gone.some((u) => u.x === y && u.m === o.to)) : -1;      // where the idea was that took its place
      if (k >= 0) d.ideas.splice(k, 0, x); else d.ideas.push(x);
    }
    d.ideas = d.ideas.filter((y) => !gone.some((u) => u.x === y));
    for (const f of moves) f();
    return { used: gone.map((u) => u.x), aside: out.map((o) => B.messages[o.m]) };
  }
  /** The comment a reply belongs to (following replies to replies), or the comment itself. */
  function rootOf(comments, c) {
    const byId = new Map(comments.map((x) => [x.id, x]));
    let r = c;
    for (let k = 0; r && r.replyTo != null && k < 50; k++) { const p = byId.get(r.replyTo); if (!p) break; r = p; }
    return r;
  }
  /** Comments as threads: [{ root, replies: [] }] in file order. */
  function threads(comments) {
    const out = [], byRoot = new Map();
    for (const c of comments || []) {
      const r = rootOf(comments, c);
      if (r === c) { const t = { root: c, replies: [] }; out.push(t); byRoot.set(c.id, t); }
    }
    for (const c of comments || []) {
      const r = rootOf(comments, c);
      if (r !== c && byRoot.has(r.id)) byRoot.get(r.id).replies.push(c);
    }
    return out;
  }

  /* ------------------------------------------------------------ 2.84: the comments as they are in each version */
  /*
   * What's done to a comment while looking at a version (adding, changing, resolving, reopening, deleting it) counts for that
   * version and every later one; earlier versions keep it as it was. In the file: "· in version 4 on" (from when it's there; not
   * written when that's where its On: line or its date says it starts), "· resolved in version 5 on", a second On: line where its
   * message is somewhere else in a later version, and "#### In version 5 on · date time" before what it says from then on.
   * Ideas aren't part of any version, so neither are the comments on them: c.resolved and c.text are simply how they are.
   * Everyone else's reading of a raw comment stays right for the newest version: its text and resolved are those.
   */
  const lastN = (d) => (d.versions.length ? d.versions[d.versions.length - 1].n : 0);
  const loose = (d, c) => { const r = rootOf(d.comments, c); return !d.versions.length || !!(r.on && (r.on.idea != null || r.on.work != null)); };
  /** The version a comment starts in when nothing says so: the one it's on, or the newest there was when it was written. */
  function startOf(d, c) {
    if (c.on && c.on.v != null) return c.on.v;
    const at = (x) => x.date + ' ' + (x.time || '99'), v = c.date ? d.versions.filter((x) => x.date && at(x) <= at(c)) : [];
    return Math.max(v.length ? v[v.length - 1].n : 1, c.replyTo != null ? spanOf(d, rootOf(d.comments, c), true)[0].a : 1);
  }
  function spanOf(d, c, root) { return c.span && c.span.length ? c.span : [{ a: root && c.replyTo != null ? 1 : startOf(d, c), b: null }]; }
  /** Resolved with no version said (older files, or Claude's): from its last answer on, as that's when it was dealt with. */
  function doneOf(d, c) {
    if (c.done) return c.done; if (!c.resolved) return [];
    const re = d.comments.filter((x) => x.replyTo != null && rootOf(d.comments, x) === c);
    return [{ a: re.length ? Math.max(...re.map((x) => spanOf(d, x)[0].a)) : 1, b: null }];
  }
  /** One comment in version n: { there, resolved, text, on }. */
  function commentAt(d, c, n) {
    if (loose(d, c)) return { there: true, resolved: !!c.resolved, text: c.text, on: c.on };
    const e = (c.edits || []).filter((x) => inRuns(x.runs, n)).pop(), on = [c.on].concat((c.moved || []).filter((x) => x.v <= n)).pop();
    return { there: inRuns(spanOf(d, c), n), resolved: inRuns(doneOf(d, c), n), text: e ? e.text : c.edits ? c.first : c.text, on };
  }
  /** Every comment as version n has it (copies): what's there, with its words, place and whether it's resolved. */
  function commentsAt(d, n) {
    const out = [];
    for (const t of threads(d.comments || [])) {
      const r = commentAt(d, t.root, n); if (!r.there) continue;
      for (const c of [t.root, ...t.replies]) { const x = c === t.root ? r : commentAt(d, c, n); if (x.there) out.push(Object.assign({}, c, { on: x.on, resolved: x.resolved, text: x.text })); }
    }
    return out.sort((a, b) => d.comments.findIndex((c) => c.id === a.id) - d.comments.findIndex((c) => c.id === b.id));
  }
  const settle = (d, c) => { if (c.done) { c.resolved = c.done.some((r) => r.b == null); if (!c.done.length) delete c.done; } if (c.edits) { const e = c.edits.filter((x) => x.runs.some((r) => r.b == null)).pop(); c.text = e ? e.text : c.first; } };
  /** A new comment, made in version n (o: { on, replyTo, text, author, date, time }). → it */
  function commentAdd(d, o, n) {
    const c = { id: nextId(d.comments), date: o.date || '', time: o.time || '', author: o.author || 'You', on: o.replyTo != null ? null : o.on || null, replyTo: o.replyTo != null ? o.replyTo : null, resolved: false, text: o.text };
    d.comments.push(c); if (!loose(d, c) && !(c.on && c.on.v === n)) c.span = [{ a: n, b: null }];
    return c;
  }
  /** From version n on, a comment (by id) is resolved, or open again. False if it isn't there, or is so already. */
  function commentResolve(d, id, on, n) {
    const c = d.comments.find((x) => x.id === id); if (!c) return false;
    if (loose(d, c)) { if (!!c.resolved === !!on) return false; c.resolved = !!on; delete c.done; return true; }
    const was = doneOf(d, c), now = runsFrom(was, n, on); if (JSON.stringify(was) === JSON.stringify(now)) return false;
    c.done = now; settle(d, c); return true;
  }
  /** From version n on, it says this. */
  function commentEdit(d, id, text, n, at) {
    const c = d.comments.find((x) => x.id === id); if (!c) return false;
    if (loose(d, c) || spanOf(d, c)[0].a >= n) { c.text = text; delete c.edits; delete c.first; return true; }
    if (commentAt(d, c, n).text === text && !(c.edits || []).some((e) => e.runs.some((r) => r.b == null || r.b >= n) && e.text !== text)) return false;
    if (!c.edits) { c.edits = []; c.first = c.text; }
    c.edits = c.edits.map((e) => Object.assign({}, e, { runs: runsFrom(e.runs, n, false) })).filter((e) => e.runs.length);
    c.edits.push({ runs: [{ a: n, b: null }], date: (at || {}).date || '', time: (at || {}).time || '', text }); settle(d, c); return true;
  }
  /** From version n on it's gone, with its answers; if it only came in that version, altogether. → whether it was there */
  function commentRemove(d, id, n) {
    const c = d.comments.find((x) => x.id === id); if (!c) return false;
    const th = threads(d.comments).find((t) => t.root === c), all = th ? [c, ...th.replies] : [c], out = new Set();
    for (const x of all) { if (loose(d, x) || spanOf(d, x)[0].a >= n) out.add(x); else x.span = runsFrom(spanOf(d, x), n, false); }
    d.comments = d.comments.filter((x) => !out.has(x)); return true;
  }
  /** Version n (the newest) was made from version base, which wasn't the one before it: the comments go on from how they were there. */
  function commentsFrom(d, base, n) {
    if (!base || base >= n - 1) return;
    for (const c of d.comments) {
      if (loose(d, c)) continue; const was = commentAt(d, c, base), now = commentAt(d, c, n);
      if (was.there !== now.there) c.span = runsFrom(spanOf(d, c), n, was.there);
      if (was.there && was.text !== now.text) { c.edits = (c.edits || []).map((e) => Object.assign({}, e, { runs: runsFrom(e.runs, n, false) })).filter((e) => e.runs.length); c.edits.push({ runs: [{ a: n, b: null }], date: '', time: '', text: was.text }); }
      if (was.there && was.resolved !== now.resolved) c.done = runsFrom(doneOf(d, c), n, was.resolved);
      settle(d, c);
    }
  }
  /** In version n its message is here. Nothing is written when following the message there finds it anyway. */
  function commentMoved(d, c, on, n, plain) {
    if (c.on && c.on.v != null) { const L = locate(d, commentAt(d, c, n).on, n, plain); if (L.kind === 'msg' && L.m === on.m && !L.outdated && (L.from == null ? null : L.from) === (on.from == null ? null : on.from)) return; c.moved = (c.moved || []).filter((x) => x.v < n).concat(on); return; }
    c.on = on; delete c.moved; delete c.span;      // it was on an idea, or on a message not saved yet: it starts here
  }
  /** Its message was put with the ideas in version n: an open comment goes on there, with its answers, and stays as it was in the versions before. */
  function commentToIdea(d, c, idea, quote, n) {
    if (loose(d, c)) { c.on = { idea, quote: quote || null }; delete c.moved; delete c.span; return; }
    const at = commentsAt(d, n), t = threads(at).find((x) => x.root.id === c.id), copy = t && !t.root.resolved ? [t.root, ...t.replies] : [];
    commentRemove(d, c.id, n);
    const ids = new Map(); let next = nextId(d.comments); for (const x of copy) ids.set(x.id, next++);
    for (const x of copy) d.comments.push({ id: ids.get(x.id), date: x.date, time: x.time, author: x.author, on: x.replyTo == null ? { idea, quote: quote || null } : null, replyTo: x.replyTo == null ? null : ids.get(x.replyTo) || ids.get(c.id), resolved: false, text: x.text });
  }

  /* ------------------------------------------------------------ 2.44: which message a Reply to: or React: line means */
  /** 2026-12-18 21:48 · Tom · "first words…" [· 2 of 3: the second of three that look the same] */
  function parseRef(ref) {
    const x = /^(\d{4}-\d\d-\d\d)(?:\s+~?(\d\d?:\d\d))?\s*·\s*(.+?)\s*·\s*"(.*)"(?:\s*·\s*(\d+) of (\d+))?\s*$/.exec(String(ref || ''));
    return x ? { date: x[1], time: x[2] ? x[2].padStart(5, '0') : '', sender: x[3], quote: x[4], k: x[5] ? +x[5] : 0, n: x[6] ? +x[6] : 0 } : null;
  }
  const refEmo = (s) => String(s || '').replace(/<a?:(\w+):\d*(?:>|$)/g, ':$1:').replace(/<a?:\w*$/, '');   // Discord's own emoji by name (the end can be cut off)
  const refNorm = (s) => refEmo(s).replace(/[\u201c\u201d]/g, '"').replace(/[\u2018\u2019]/g, "'").replace(/\s+/g, ' ').trim().toLowerCase();
  /** What a message is called in one: its words, or [photo] when there are none. textOf(m): its plain words. */
  const refText = (m, textOf) => refEmo(textOf(m)).trim() || (m.attachments && m.attachments[0] ? '[' + m.attachments[0].kind + ']' : '');
  /**
   * The messages it could be, the best matches only, oldest first. strict (reactions): the words have to match, not only
   * the time, so nothing goes on the wrong message.
   */
  function refMatches(messages, ref, textOf, strict) {
    const x = parseRef(ref);
    if (!x) return [];
    const head = x.quote.replace(/…$/, ''), cut = !!head && head !== x.quote, want = refNorm(head || x.quote);   // (a message can be just “…”)
    let best = [], top = 0;
    for (let i = messages.length - 1; i >= 0; i--) {
      const m = messages[i];
      if (m.date !== x.date) { if (m.date && m.date < x.date) break; continue; }
      if (m.sender !== x.sender || m.sender === 'System') continue;
      const t = refNorm(refText(m, textOf)), bare = !String(textOf(m) || '').trim();
      const words = !want ? (bare ? 2 : 0) : !cut && t === want ? 3 : t.startsWith(want) ? 2 : t.includes(want.slice(0, 20)) ? 1 : 0;
      const score = words + (x.time && m.time === x.time ? 1 : 0);
      if (!score || (strict && (!words || score < 2)) || score < top) continue;
      if (score > top) { best = []; top = score; }
      best.unshift(m);
    }
    return best;
  }
  function findRef(messages, ref, textOf, strict) {
    const list = refMatches(messages, ref, textOf, strict), x = parseRef(ref);
    return !list.length ? null : x.k && x.n === list.length && x.k <= x.n ? list[x.k - 1] : list[list.length - 1];
  }
  function refOf(messages, m, textOf) {
    let t = refText(m, textOf).replace(/\s+/g, ' ').trim().replace(/"/g, '”');
    if (t.length > 40) t = t.slice(0, 40).replace(/\s+\S*$/, '') + '…';
    const ref = (m.date || '') + (m.time ? ' ' + m.time : '') + ' · ' + m.sender + ' · "' + t + '"';
    const same = refMatches(messages, ref, textOf);
    return same.length > 1 && same.includes(m) ? ref + ' · ' + (same.indexOf(m) + 1) + ' of ' + same.length : ref;
  }

  return { commentAt, commentsAt, commentAdd, commentResolve, commentEdit, commentRemove, commentsFrom, commentMoved, commentToIdea, lastN, filesOf, withFiles, parseRef, refMatches, findRef, refOf, parse, serialize, protect, sig, diffWords, alignMessages, words, dice, matchSent, sentEnough, LEGEND, LEGEND2, parseOn, formatOn, follow, locate, remake, hasQuote, normQ, rootOf, threads, nextId, number, emptyArchive, serializeArchive, archiveIdeas, undoArchive, restoreIdea, LEGEND_ARCH };
});

