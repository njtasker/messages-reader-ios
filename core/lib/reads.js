/*
 * Read and unread (2.51), the same here, on your phone and in the apps the messages came from. Never a read receipt: that's a rule, not a setting.
 *
 * What's unread is in the settings every computer and phone shares: settings.unread[file] = { n, react?, rp?, on?, hand? }
 *   on    { ob, dc, ig, x: where that app's unread messages start } ("2026-12-20 23:05#0": the first of theirs of that minute). ob: OpenBubbles (iMessage and
 *         texts), dc: Discord, ig: Instagram, x: anything else
 *   n     how many there are (for older versions, which only knew that)
 *   react a reaction, in words; rp: the app it was in     hand: you marked it unread yourself, so answering doesn't hide it, but looking at it again does
 * What goes where:
 *   iMessage   both ways, through OpenBubbles, which tells your own devices apart from telling them (`notifyOthers`: always false here, OBAgent.Mark)
 *   Discord    both ways: Discord has no read receipts in DMs. There by an ordinary request; back over the connection Messages keeps to it, always as invisible
 *              (dclive.js; settings.dcReads)
 *   Instagram  both ways: read receipts are off in the owner's Instagram settings, so marking a chat read there only tells his own devices (settings.igMarkRead).
 *              A chat that has them on while most have them off is an exception he made there, and is left alone (readsIgOk)
 * The first part is shared with the iPhone app (ios/tools/bring-core.js).
 */
(function (root) {
  'use strict';
  const APPS = ['ob', 'dc', 'ig'], FAR = 5000;
  /** Instagram: may this chat be marked as read? off: 1, 0 or null for it; all: the same for every chat seen. Not if it's one of a few that still have receipts on. */
  const quiet = (off, all) => off !== 0 || all.filter((x) => x === 1).length <= all.filter((x) => x === 0).length;
  const appOf = (service) => { const s = String(service || '').replace(/^via /i, '').trim().toLowerCase(); return /^(imessage|sms|mms|rcs)$/.test(s) ? 'ob' : s === 'discord' ? 'dc' : s === 'instagram' ? 'ig' : 'x'; };
  const theirs = (m) => m.sender !== 'Me' && m.sender !== 'System' && !m.scheduled;
  const is = (m, def, app) => theirs(m) && (!app || appOf(m.service || def) === app);

  /** Where message i of theirs is, in a way that lasts when messages are added, changed or read again from the file. */
  function keyOf(ms, def, i) {
    const m = ms[i], app = appOf(m.service || def), t = m.time || '';
    let k = 0;
    for (let j = i - 1; j >= 0 && ms[j].date === m.date; j--) if ((ms[j].time || '') === t && is(ms[j], def, app)) k++;
    return (m.date || '') + ' ' + t + '#' + k;
  }
  /** Theirs in that app from a key to the end: [i], oldest first. If that very message has gone, from the next one. */
  function after(ms, def, app, key) {
    const [, date, time, nth] = /^(\S*) ([^#]*)#(\d+)$/.exec(String(key)) || [], l = [];
    if (nth === undefined) return l;
    for (let i = ms.length - 1; i >= 0 && ms.length - i <= FAR && !(ms[i].date && ms[i].date < date); i--) if (is(ms[i], def, app)) l.push(i);
    l.reverse();
    let k = 0;
    const at = l.findIndex((i) => { const m = ms[i]; return m.date === date && (m.time || '') === time ? k++ === +nth : m.date > date || (!!time && !!m.time && m.time > time); });
    return at < 0 ? [] : l.slice(at);
  }
  /** What's unread: { n, first: the first one's index or -1, per: { ob: 2 } } */
  function count(ms, def, u) {
    const out = { n: 0, first: -1, per: {} };
    if (!u) return out;
    if (!u.on) {      // from a version that only counted
      let n = u.n || 0;
      for (let i = ms.length - 1; i >= 0 && n > 0 && ms.length - i <= FAR; i--) if (theirs(ms[i])) { n--; out.n++; out.first = i; }
      return out;
    }
    for (const app of Object.keys(u.on)) {
      const l = after(ms, def, app, u.on[app]); if (!l.length) continue;
      out.per[app] = l.length; out.n += l.length;
      if (out.first < 0 || l[0] < out.first) out.first = l[0];
    }
    return out;
  }
  /** With its number right, and without the apps that have nothing unread any more; null: nothing's unread. */
  function tidy(ms, def, u) {
    if (!u) return null;
    if (!u.on) return u.n || u.react ? u : null;
    const c = count(ms, def, u), on = {};
    for (const app of Object.keys(c.per)) on[app] = u.on[app];
    if (!c.n && !u.react) return null;
    const o = { n: c.n, on }; if (u.react) { o.react = u.react; if (u.rp) o.rp = u.rp; } if (u.hand && c.n) o.hand = true;
    return o;
  }
  /** Messages of theirs that have just come in ([i]). What was unread stays so. */
  function add(ms, def, u, list) {
    const o = { n: 0, on: Object.assign({}, u && u.on) }; if (u && u.hand) o.hand = true;
    if (u && !u.on && u.n) { const c = count(ms, def, { n: u.n + list.length }); if (c.first >= 0) for (let i = c.first; i < ms.length; i++) if (theirs(ms[i])) { const a = appOf(ms[i].service || def); if (!o.on[a]) o.on[a] = keyOf(ms, def, i); } }
    for (const i of list) {
      const app = appOf(ms[i].service || def), was = o.on[app] ? after(ms, def, app, o.on[app]) : [];
      if (!was.length || was[0] > i) o.on[app] = keyOf(ms, def, i);
    }
    return tidy(ms, def, o);
  }
  /** Read up to and with message i (you reacted to it, there or on your phone). What you've marked unread by hand stays so. */
  function past(ms, def, u, i) {
    if (!u || u.hand || !u.on || i < 0) return u;
    const o = Object.assign({}, u, { on: {} });
    for (const app of Object.keys(u.on)) { const l = after(ms, def, app, u.on[app]).filter((j) => j > i); if (l.length) o.on[app] = keyOf(ms, def, l[0]); }
    return tidy(ms, def, o);
  }
  /** Marked unread by hand, from message i on (one of yours: from their next one, or their last). null: they've never written. */
  function from(ms, def, i) {
    const o = { n: 0, on: {}, hand: true };
    let at = -1;
    for (let j = Math.max(0, i); j < ms.length; j++) if (theirs(ms[j])) { at = j; break; }
    if (at < 0) at = last(ms, def);
    if (at < 0) return null;
    for (let j = at; j < ms.length; j++) if (theirs(ms[j])) { const a = appOf(ms[j].service || def); if (!o.on[a]) o.on[a] = keyOf(ms, def, j); }
    return tidy(ms, def, o);
  }
  /** Their last message (in that app): its index, or -1. */
  function last(ms, def, app) { for (let i = ms.length - 1; i >= 0 && ms.length - i <= FAR; i--) if (is(ms[i], def, app)) return i; return -1; }
  /** Read in one app. */
  function drop(ms, def, u, app) {
    if (!u) return null;
    const o = Object.assign({}, u, { on: Object.assign({}, u.on) }); delete o.on[app];
    if (o.rp === app) { delete o.react; delete o.rp; }
    return tidy(ms, def, o);
  }
  /** Is it unread as far as that app goes? 1, 0, or null: can't tell (written by a version that only counted). */
  const state = (u, app) => (!u ? 0 : !u.on && u.n ? null : (u.on && u.on[app]) || u.rp === app ? 1 : 0);

  /**
   * Here and there, compared with how they were last time (was: { m: here, o: there }, null: never looked).
   *   m: here now; o: there now (undefined: can't be seen just now); hand: marked unread by you; fresh: they've written since last time
   *   recent: their last message there is only days old. Read here but unread there on the first look, that's a chat you've read here; an old one is left as it is
   * → { here: 0|1 to set here, there: 0|1 to set there, now: what to keep }. there is only kept once it's been done: until then `now` is as it was.
   */
  function step(was, m, o, hand, fresh, recent) {
    const first = !was || was.o === null;      // never seen how it is there
    const keep = (a, b) => ({ m: a, o: b });
    const here = (v) => ({ here: v, there: null, now: keep(v, o) });
    const there = (v) => ({ here: null, there: v, now: keep(v, v), was: keep(was && (!first || was.m !== v) ? was.m : 1 - v, o === undefined ? (was ? was.o : null) : o) });
    const none = { here: null, there: null, now: keep(m, o === undefined ? (was ? was.o : null) : o) };
    if (o === undefined) return was && was.m !== m && (m === 0 || hand) ? there(m) : none;
    if (m === o) return none;
    if (first && m === 1) return hand ? there(1) : here(0);      // the first look: what's been read there is read
    if (first) return recent || fresh || (was && was.m === 1) ? there(0) : none;
    if (fresh) return m === 1 ? (hand ? there(1) : here(0)) : there(0);
    const mine = was.m !== m, other = was.o !== null && was.o !== o;
    if (mine && other) return m === 0 ? there(0) : here(0);      // both changed, and differ: read wins
    if (mine) return m === 0 ? there(0) : hand ? there(1) : here(0);
    return other ? here(o) : none;
  }
  /** How long unread messages are on screen before they count as read (ms): a glance for a few words, up to ten seconds for a lot. */
  const lookFor = (words) => Math.min(10000, 1500 + 130 * Math.max(0, words));
  const words = (t) => (String(t || '').match(/\S+/g) || []).length;

  const api = { APPS, quiet, appOf, theirs, keyOf, after, count, tidy, add, past, from, last, drop, state, step, lookFor, words };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Reads = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
