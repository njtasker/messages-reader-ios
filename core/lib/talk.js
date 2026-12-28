/*
 * What was asked Claude in the app, and the answers: Data/Claude/<conversation>.md (2.46). Messages Phone writes it
 * (App/phone/source/Claude.cs), as it runs Claude Code for the question; the PC app and the iPhone app both show it.
 *
 *   ## <who> · 2026-12-28 19:12           a question ("> " lines first: the message it was about), or an answer (## Claude · …)
 *   ```draft                              in an answer: a suggested reply. "> " lines, an empty line between messages, and
 *   > hey!!                               perhaps "Reply to: …" before one, as in a draft's file
 *   ```
 *   ```note                               in an answer: something to remember about them
 * A line that starts with # is written \#. Pure: no page, no files.
 */
'use strict';
(function (root) {
  const HEAD = /^## (.+) · (\d{4}-\d\d-\d\d) (\d\d:\d\d)$/gm;
  /** → [{ me, who, date, time, about, text }], oldest first. */
  function parse(t) {
    t = String(t || '').replace(/\r\n?/g, '\n'); const at = [], out = []; let m; HEAD.lastIndex = 0;
    while ((m = HEAD.exec(t))) at.push([m.index, m.index + m[0].length, m[1], m[2], m[3]]);
    at.forEach((x, i) => {
      let s = t.slice(x[1], i + 1 < at.length ? at[i + 1][0] : undefined).replace(/^\n|\s+$/g, '').replace(/^\\(\\*#)/gm, '$1'), about = ''; const me = x[2] !== 'Claude';
      if (me) { const q = /^((?:>.*\n)+)\n/.exec(s); if (q) { about = q[1].trim().replace(/^> ?/gm, ''); s = s.slice(q[0].length); } }
      out.push({ me, who: x[2], date: x[3], time: x[4], about, text: s });
    });
    return out;
  }
  /** An answer in parts: { k: 'text' | 'note' | 'me' (about yourself), text } and { k: 'draft', messages, replies }. One that's still coming is given as far as it goes. */
  function split(t, coming) {
    const out = []; let had = [], kind = '';
    const end = () => {
      const s = had.join('\n').replace(/^\n+|\s+$/g, ''); if (!s) return;
      if (kind !== 'draft') { out.push({ k: kind || 'text', text: s }); return; }
      const messages = [], replies = [], quoted = /^>/m.test(s); let now = null, ref = '';
      for (const l of had) {
        const r = !now && /^Reply to:\s*(.+)$/.exec(l), q = /^> ?(.*)$/.exec(l);
        if (r) ref = r[1]; else if (quoted ? q : l.trim()) { if (!now) { now = []; messages.push(now); replies.push(ref); ref = ''; } now.push(quoted ? q[1] : l); } else now = null;
      }
      const l = messages.map((x, i) => [x.join('\n').replace(/\s+$/, ''), replies[i]]).filter((x) => x[0].trim());
      if (l.length) out.push({ k: 'draft', messages: l.map((x) => x[0]), replies: l.map((x) => x[1]) });
    };
    for (const l of String(t || '').replace(/\r\n?/g, '\n').split('\n')) {
      const o = !kind && /^```(draft|note|me)\s*$/.exec(l);
      if (o) { end(); had = []; kind = o[1]; } else if (kind && /^```\s*$/.test(l)) { end(); had = []; kind = ''; } else had.push(l);
    }
    if (coming && !kind && /^`{1,3}\w*$/.test(had[had.length - 1] || '')) had.pop();      // the start of a block
    end();
    return out;
  }
  const same = (x) => String(x || '').replace(/\s+/g, ' ').trim().toLowerCase();
  /** Is this suggestion a version of the draft already; is this note in the notes? */
  const drafted = (versions, messages) => { const a = messages.map(same).join('|'); return (versions || []).some((v) => (v.messages || []).map(same).join('|') === a); };
  const noted = (groups, text) => (groups || []).some((g) => g.entries.some((e) => same(e.text).includes(same(text))));
  /** Good things to ask right now: { t: what's on the button, q: what's asked }. o: { name, group, draft, theirs (they wrote last), missed (many new ones), asked (questions not answered), birthday } or nothing, for everyone. */
  function ideas(o) {
    const l = [], add = (t, q) => l.push({ t, q: q || t });
    if (!o) { add('Who’s waiting for a reply?', 'Who’s waiting for a reply from me, and what do they want to know?'); add('Anything I promised?', 'What have I said I’d do for people lately that I may not have done yet?'); add('Who should I catch up with?', 'Who haven’t I talked to in a while that I’d normally talk to? Suggest something to say to one or two of them.'); return l; }
    const n = o.group ? 'them' : o.name;
    if (o.draft) add('Check my draft', 'Read the draft as ' + n + ' would. Is there anything to change?');
    if (o.theirs) add('Help me reply', 'Help me reply to the latest messages.'); else add('What could I say next?', 'I’d like to write to ' + n + ' again. Suggest something natural to say or ask about, as a draft.');
    if (o.group || o.missed) add('Catch me up', 'What have I missed? Tell me what matters, and anything meant for me.');
    if (o.asked) add('What haven’t I answered?', 'Is there anything ' + n + ' asked or told me lately that I haven’t answered?');
    add('What’s going on with ' + n + '?', 'What’s been going on in ' + (o.group ? 'this group' : n + '’s life') + ' lately, and is there anything coming up?');
    if (o.birthday) add('Birthday ideas', n + '’s birthday is coming up. Suggest something to say, and a present that would suit.');
    return l;
  }
  const api = { parse, split, ideas, drafted, noted, EVERYONE: 'Everyone.md' };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Talk = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
