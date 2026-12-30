/*
 * Looking back over everyone (2.48, Ctrl+Shift+H, as in the iPhone app): this day in earlier years, every picture, video and link, every comment,
 * and who you've talked with most. Only looks: nothing here changes a file.
 * The first part is shared with the iPhone app (ios/tools/bring-core.js), so both say the same.
 */
(function (root) {
  'use strict';
  const dayMs = 86400000, addDays = (iso, n) => { const d = new Date(iso + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  /**
   * This day in earlier years, the latest first: [{ date, years, n, l: [{ c, i, n }] }]. For each conversation the most that was said in one message (i),
   * and how many there were; the busiest first. o.skip(c, m): a copy of another one. o.out(c): left out altogether.
   */
  function past(convs, today, o) {
    const years = new Map();
    for (const c of convs) {
      if (o.out && o.out(c)) continue; const days = new Map();
      c.messages.forEach((m, i) => { if (m.date && m.date.slice(4) === today.slice(4) && m.date < today && m.sender !== 'System' && !m.scheduled && !o.skip(c, m)) { const l = days.get(m.date); if (l) l.push(i); else days.set(m.date, [i]); } });
      for (const [date, l] of days) {
        let best = l[0], most = -1; for (const i of l) { const m = c.messages[i], n = m.unsent || m.deleted ? 0 : Math.min(160, (m.text || '').replace(/https?:\S+/g, '').length); if (n > most) { most = n; best = i; } }
        const y = years.get(date) || { date, years: +today.slice(0, 4) - +date.slice(0, 4), n: 0, l: [] }; years.set(date, y); y.n += l.length; y.l.push({ c, i: best, n: l.length });
      }
    }
    for (const y of years.values()) y.l.sort((a, b) => b.n - a.n);
    return [...years.values()].sort((a, b) => (a.date < b.date ? 1 : -1));
  }
  /** How much more or less than before, in words; '' when there was too little to say. */
  const change = (p, span) => { const n = p.me + p.them; if (p.was < 20 || !n) return ''; const k = n / p.was, times = k < 9.95 ? k.toFixed(1).replace(/\.0$/, '') : Math.round(k); return k >= 1.95 ? times + ' times as many as ' + span : k >= 1.1 ? Math.round((k - 1) * 100) + '% more than ' + span : k <= 0.9 ? Math.round((1 - k) * 100) + '% fewer than ' + span : 'about as many as ' + span; };
  const ago = (n) => (n === 1 ? 'A year ago' : n + ' years ago');
  /** Every comment on a message, yours and Claude's, the newest first: [{ c, i, x }]. */
  function comments(convs, o) {
    const out = []; for (const c of convs) c.messages.forEach((m, i) => { if (m.comments && m.comments.length && !o.skip(c, m)) for (const x of m.comments) out.push({ c, i, x }); });
    return out.map((y, k) => [y, k]).sort((a, b) => { const p = a[0].x.at || '', q = b[0].x.at || ''; return p < q ? 1 : p > q ? -1 : a[1] - b[1]; }).map((y) => y[0]);
  }
  /**
   * Who you've talked with over the last so many days (0: ever), and how much. o.call(c, m) → its minutes for a call that counts, null for anything else.
   * was (2.67): how many there were in as many days before those; reply: how soon you and they usually answer, in minutes (null: under five times).
   * quiet: those there was a lot from before, and much less since, the biggest change first.
   * → { me, them, calls, mins, people: [{ c, me, them, was, reply: [you, them] }], quiet: [the same], over: [[month, or day when it's at most three months, me, them]], hours, top: [date, n], span: days }
   */
  const middle = (l) => { if (l.length < 5) return null; const a = l.sort((x, y) => x - y), h = a.length >> 1; return a.length % 2 ? a[h] : (a[h - 1] + a[h]) / 2; };
  function everyone(convs, today, days, o) {
    const from = days ? addDays(today, -days + 1) : '', before = days ? addDays(from, -days) : '', people = [], quiet = [], over = new Map(), dy = new Map(), hours = new Array(24).fill(0); let me = 0, them = 0, calls = 0, mins = 0, first = '';
    for (const c of convs) {
      let a = 0, b = 0, was = 0, next = null; const gaps = [[], []];
      for (let i = c.messages.length - 1; i >= 0; i--) {
        const m = c.messages[i]; if (!m.date || m.scheduled || o.skip(c, m)) continue; if (m.date < before) break; if (m.date < from) { if (m.sender !== 'System') was++; continue; }
        if (m.sender === 'System') { const x = o.call(c, m); if (x != null) { calls++; mins += x; next = null; } continue; }
        const mine = m.sender === 'Me', k = days && days <= 92 ? m.date : m.date.slice(0, 7), v = over.get(k) || [0, 0]; v[mine ? 0 : 1]++; over.set(k, v); if (mine) a++; else b++;
        dy.set(m.date, (dy.get(m.date) || 0) + 1); if (m.time) {
          hours[+m.time.slice(0, 2)]++; const at = Date.parse(m.date + 'T' + m.time + ':00Z');      // (from the last thing the other said to the first answer, within three days, as in Activity)
          if (next && next.who !== m.sender && next.at >= at && next.at - at < 3 * dayMs) gaps[next.who === 'Me' ? 0 : 1].push((next.at - at) / 60000); next = { at, who: m.sender };
        }
        if (!first || m.date < first) first = m.date;
      }
      me += a; them += b; const p = { c, me: a, them: b, was, reply: gaps.map(middle) }; if (a + b) people.push(p); if (was >= 20 && a + b <= was * 0.6) quiet.push(p);
    }
    quiet.sort((x, y) => (y.was - y.me - y.them) - (x.was - x.me - x.them));
    people.sort((x, y) => y.me + y.them - x.me - x.them);
    return { me, them, calls, mins, people, quiet, hours, over: [...over].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([k, v]) => [k, v[0], v[1]]), top: [...dy].sort((a, b) => b[1] - a[1])[0] || null, span: days || (first ? Math.round((Date.parse(today) - Date.parse(first)) / dayMs) + 1 : 1) };
  }
  /**
   * When they usually write: the two hours of the day in which they did on the most days of the last four months, as the hour those start (0 to 23, your
   * time); null when there's too little to go by, or no such time.
   */
  function usual(ms, today, skip) {
    const from = addDays(today, -120), at = Array.from({ length: 24 }, () => new Set()), days = new Set();
    for (let i = ms.length - 1; i >= 0; i--) { const m = ms[i]; if (!m.date || m.date > today) continue; if (m.date < from) break; if (m.sender === 'Me' || m.sender === 'System' || !m.time || (skip && skip(m))) continue; at[+m.time.slice(0, 2)].add(m.date); days.add(m.date); }
    if (days.size < 10) return null;
    let best = 0, most = 0; for (let h = 0; h < 24; h++) { const n = new Set([...at[h], ...at[(h + 1) % 24]]).size; if (n > most) { most = n; best = h; } }
    return most / days.size >= 0.35 ? best : null;
  }
  /** The next time it's that hour, at least ten minutes from now. */
  function nextHour(h, now) { const d = new Date(now); d.setHours(h, 0, 0, 0); if (d.getTime() < now + 600000) d.setDate(d.getDate() + 1); return d.getTime(); }
  root.LookBack = { past, ago, comments, everyone, change, usual, nextHour };
  if (typeof module === 'object' && module.exports) module.exports = root.LookBack;
})(typeof self !== 'undefined' ? self : globalThis);

