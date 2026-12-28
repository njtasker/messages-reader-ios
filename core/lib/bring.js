/*
 * Things to bring up (2.47, as in the iPhone app): what they've asked since you last wrote, what you put aside to say later, your notes of the last
 * few months, what the last calls were about, and a birthday that's near. All of it is the archive's own words; nothing's made up.
 * The first part is shared with the iPhone app (ios/tools/bring-core.js).
 */
(function (root) {
  'use strict';
  const addDays = (iso, n) => { const d = new Date(iso + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  /** 1: their birthday is today, 2: tomorrow, 0: neither (or it isn't known, or it's a group). */
  function birthday(meta, today) {
    const b = /^(?:\d{4}-|--)(\d\d-\d\d)$/.exec(String((meta && meta.birthday) || '').trim()); if (!b || meta.type === 'group') return 0;
    const is = (day) => day.slice(5) === b[1] || (b[1] === '02-29' && day.slice(5) === '02-28' && new Date(+day.slice(0, 4), 1, 29).getMonth() !== 1);
    return is(today) ? 1 : is(addDays(today, 1)) ? 2 : 0;
  }
  const birthdayWords = (n) => (n === 1 ? 'It’s their birthday today' : n === 2 ? 'It’s their birthday tomorrow' : '');
  /** The questions in some text, and what it asks to be told, sent or shown. */
  const questions = (t) => (String(t || '').replace(/https?:\/\/\S+/g, '').match(/[^.!?\n…]*[^.!?\n…\s][^.!?\n…]*[.!?…]*/g) || []).map((x) => x.trim()).filter((x) => /\?/.test(x) || /\b(tell me|let me know|lmk|send me|show me|remind me)\b/i.test(x));
  /** Asked since you last wrote, oldest first: [{ i, t }]. plain(m): its words; skip(m): a copy of another one. */
  function asked(ms, plain, skip) {
    const l = [];
    for (let i = ms.length - 1; i >= 0 && l.length < 40; i--) {
      const m = ms[i]; if (m.sender === 'Me' && !m.scheduled) break; if (m.sender === 'System' || m.unsent || m.deleted || (skip && skip(m))) continue;
      const q = questions(plain(m)); if (q.length) l.push({ i, t: q.join(' ') });
    }
    return l.reverse();
  }
  /** The last two calls something was written about, newest first: [i] */
  function calls(ms) { const l = []; for (let i = ms.length - 1; i >= 0 && l.length < 2 && ms.length - i < 4000; i--) if (ms[i].summary && ms[i].summary.text) l.push(i); return l; }
  /** Your notes of the last 90 days, and the undated ones in Things to remember, newest first: [{ g: the group's name, e }] */
  function notes(groups, today) {
    const from = addDays(today, -90), l = [];
    for (const g of groups || []) for (const e of g.entries) if (e.date ? e.date >= from : /remember/i.test(g.name)) l.push({ g: g.name, e });
    return l.map((x, k) => [x, k]).sort((a, b) => ((a[0].e.date || '') < (b[0].e.date || '') ? 1 : (a[0].e.date || '') > (b[0].e.date || '') ? -1 : a[1] - b[1])).map((x) => x[0]).slice(0, 10);
  }
  /** What's been put aside to say later, those from earlier drafts last. */
  const ideas = (d) => ((d && d.ideas) || []).filter((x) => !x.archived && String(x.text || '').trim()).sort((a, b) => (a.earlier ? 1 : 0) - (b.earlier ? 1 : 0)).slice(0, 20);
  const api = { birthday, birthdayWords, questions, asked, calls, notes, ideas };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Bring = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
