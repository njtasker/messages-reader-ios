/*
 * Muting (2.52): no notifications from a conversation, and it's faded in the list with a crossed-out bell. The same in Messages, on your phone, and in the apps
 * the conversation is in: muted or unmuted in any of them, it's so in all of them.
 *
 * settings.mutes[file] = { on, at (ms), by: 'here' | 'phone' | 'ob' | 'dc' | 'ig' | 'auto' }; without one it isn't muted. An entry with on: false is a decision too:
 * a big group chat you've unmuted stays unmuted.
 *   auto       a group chat with more than three people in it (you included) is muted when it's first seen, until you unmute it (settings.muteBig)
 *   for you    in a muted group chat you're still told when someone replies to you or mentions you (Mutes.forMe)
 *   Discord    neither way since 2.52.1 (dclive.js says why): muted there and muted here are separate
 *   Instagram  both ways, at its next sync
 *   iMessage   both ways with OpenBubbles on the computer that syncs it. "Hide Alerts" on an iPhone isn't something OpenBubbles is told about, or can set
 * The first part is shared with the iPhone app (ios/tools/bring-core.js).
 */
(function (root) {
  'use strict';
  const APPS = ['ob', 'dc', 'ig'], BIG = 3;
  const isOn = (map, file) => !!(map && map[file] && map[file].on);
  /** Muted by itself? people: everyone in the group but you. */
  const big = (people) => people + 1 > BIG;
  /**
   * Here and in one of its apps, compared with how they were last time (was: { m, o }, null: never compared). m, o: 1 muted, 0 not; o undefined: can't be seen just now.
   * decided: there's an entry for it here (made by hand, or taken from another app).
   *   → { here: 0|1 to set here, there: 0|1 to set there, now: what to keep once that's done, was: what to keep until then }
   */
  function step(was, m, o, decided) {
    const there = (v) => ({ here: null, there: v, now: { m: v, o: v }, was: { m: was ? was.m : 1 - v, o: o === undefined ? (was ? was.o : null) : o } });
    if (o === undefined) return was && was.m !== m ? there(m) : { here: null, there: null, now: was };
    if (m === o) return { here: null, there: null, now: { m, o } };
    if (was && was.m !== m) return there(m);      // you changed it here
    if (was && was.o !== null && was.o !== o) return { here: o, there: null, now: { m: o, o } };      // … or there
    // the first time: what's muted anywhere is muted everywhere, unless you've decided otherwise here
    return m === 1 || decided ? there(m) : { here: 1, there: null, now: { m: 1, o: 1 } };
  }
  /** Is message m in a group chat for you: an answer to something of yours, or does it mention you? me: { name, ig (your Instagram username) }; at(uid): the message it answers. */
  function forMe(m, def, me, at) {
    if (m.sender === 'Me' || m.sender === 'System') return false;
    const r = m.replyTo != null && at ? at(m.replyTo) : null;
    if (r && r.sender === 'Me') return true;
    const app = String(m.service || def || '').replace(/^via /i, '').toLowerCase(), t = String(m.text || '');
    const word = (w, before) => !!w && new RegExp('(^|[^\\p{L}\\p{N}_.])' + before + w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(?![\\p{L}\\p{N}_])', 'iu').test(t);
    if (app === 'discord') return word('me', '@') || word('everyone', '@');      // (discord.js writes a mention of you as @me)
    if (app === 'instagram') return word(me && me.ig, '@');
    return word(me && me.name, '@?');      // iMessage writes a mention as just the name
  }
  const api = { APPS, isOn, big, step, forMe };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Mutes = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
