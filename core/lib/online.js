/*
 * People you only know online (2.18, `online_only: true` in their details; it replaces pinning). Messages are all there
 * is between you, so (the first three can also be had by anyone, or left out: isClose and hasTimer, 2.61):
 *  - they're at the top of the list, whoever has waited longest first, with a ring round their picture: green when
 *    you wrote last, then yellow halfway to the time you aim to reply in (`reply_within`, 24 hours unless set), red at it;
 *  - a conversation that ended (goodnight, a call…) isn't waiting for a reply: starting a new one has twice as long,
 *    whoever wrote last. You can also say so yourself, or that it does need a reply (right-click them);
 *  - when it's overdue, the list says so at the top and Windows notifies you, more than once;
 *  - before anything is sent to them, it's shown again and Send waits a little (onlinePause; `send_wait` seconds a word);
 *    a reaction too (onlineReact, 2.44).
 */
'use strict';

const isOnlineOnly = (c) => !!c && !c.isMe && F.convType(c.meta) !== 'group' && F.onlineOnly(c.meta);
/** 2.61: at the top of the list; and the outline, with its reminders. Both come with online only, but can be had or left out by themselves. */
const isClose = (c) => !!c && !c.isMe && F.isClose(c.meta);
const hasTimer = (c) => !!c && !c.isMe && F.convType(c.meta) !== 'group' && F.responseTime(c.meta);
const ONL = { sig: '' };

/** Words that end a conversation for now. */
const ONL_BYE = new RegExp('\\b(good\\s?night|g\'?night|gn+|night+y?(\\s?night+)?|sleep (well|tight|good)|sweet dreams|bye+(\\s?bye+)?|cya|see (you|u|ya)( (later|soon|then|tomorrow|tmrw?|around|at|on|there))|' +
  '(talk|speak|chat|text|message|call)( to)?( you| u| ya)? (later|soon|tomorrow|tmrw?|then)|ttyl|ttys|catch (you|u|ya)( later)?|(gotta|got to|have to|need to|should|gonna|going to|about to|off to|heading to|time (for|to)) (go( now)?|sleep|bed|go to (bed|sleep))|' +
  'have (a|an) (good|great|lovely|nice|safe|amazing|fun|wonderful) (night|day|sleep|one|weekend|week|trip|flight|evening|afternoon|time|rest)|take care|good luck (today|tomorrow|with))\\b|^(night+|gn+|bye+)\\b|^(🌙|😴)', 'i');
const onlIsBye = (t) => !!t && t.length <= 220 && !/\?/.test(t) && ONL_BYE.test(t.replace(/[’‘]/g, "'"));

function onlAt(m, carry) {
  if (!m.date) return carry || 0;
  if (!m.time) return Math.max(carry || 0, Date.parse(m.date + 'T00:00'));
  return Date.parse(m.date + 'T' + m.time);
}

/**
 * Where a conversation stands → { kind, since, limit, ratio, why }:
 *   kind 'theirs' (they're waiting for you) | 'open' (it ended; start a new one) | 'mine' (they have your last message) | 'none'
 *   since: when the clock started; limit: hours; ratio: how much of it has gone (1 = due)
 */
function replyState(conv, now) {
  now = now || Date.now();
  const hours = F.replyWithin(conv.meta), ms = conv.messages;
  const talk = [];   // the last messages, newest first, with their times
  let call = 0, carry = 0;
  const from = Math.max(0, ms.length - 60);
  for (let i = from; i < ms.length; i++) {
    const m = ms[i];
    const at = carry = onlAt(m, carry);
    if (m.sender === 'System') { const c = callInfo(m); if (c && !c.missed && (c.mins || c.ended)) call = Math.max(call, at + c.mins * 60000); continue; }
    if (m.scheduled || m.unsent || (m.deleted && m.sender === 'Me')) continue;
    talk.unshift({ m, at, text: plainTextOf(conv, m) });
  }
  if (!talk.length && !call) return { kind: 'none', since: 0, limit: hours, ratio: 0, why: '' };
  const last = talk[0], lastAt = Math.max(last ? last.at : 0, call);
  const out = (kind, since, limit, why) => ({ kind, since, limit, why, ratio: Math.max(0, (now - since) / (limit * 3600000)) });
  const mark = replyMark(conv);
  if (mark && mark.mode === 'done') return out('open', lastAt, hours * 2, 'you said it doesn’t need a reply');
  const waiting = () => {
    // since the first of theirs you haven't answered (not since the latest, or every extra message would buy you time)
    let since = last.at;
    for (const x of talk) { if (x.m.sender === 'Me' || (x !== last && onlIsBye(x.text)) || (call && x.at < call)) break; since = x.at; }
    return out('theirs', since, hours, '');
  };
  if (mark && mark.mode === 'needs' && last && last.m.sender !== 'Me') return waiting();
  // it ended: a goodbye among the last few messages with no question after it, or a call around then
  const recent = talk.filter((x) => last.at - x.at < 45 * 60000).slice(0, 4);
  const bye = recent.findIndex((x) => onlIsBye(x.text));
  if (bye >= 0 && !recent.slice(0, bye).some((x) => /\?/.test(x.text))) return out('open', lastAt, hours * 2, 'the conversation had ended');
  if (call && (!last || last.at - call < 90 * 60000) && !(last && last.at > call && last.m.sender !== 'Me' && /\?/.test(last.text))) return out('open', lastAt, hours * 2, 'you’d had a call');
  if (last.m.sender === 'Me') return Object.assign(out('mine', last.at, hours, ''), { ratio: 0 });
  if ((last.m.reactions || []).some((r) => r.by === 'Me')) return out('open', lastAt, hours * 2, 'you reacted to their last message');
  return waiting();
}

/* what you said about a conversation yourself: gone once there's a new message */
const replyKey = (conv) => { const m = lastMsg(conv); return m ? (m.date || '') + ' ' + (m.time || '') + ' ' + m.sender + ' ' + F.normText(m.text).slice(0, 40) : ''; };
function replyMark(conv) {
  const x = (S.settings.replyMarks || {})[conv.file];
  return x && x.key === replyKey(conv) ? x : null;
}
function setReplyMark(conv, mode, until) {
  const map = S.settings.replyMarks = S.settings.replyMarks || {};
  const old = replyMark(conv) || {};
  if (mode === null && !until) delete map[conv.file];
  else map[conv.file] = { key: replyKey(conv), mode: mode || old.mode || '', until: until || 0 };
  saveSettings(); renderSidebar();
}
const replySnoozed = (conv, now) => { const x = replyMark(conv); return !!x && x.until > (now || Date.now()); };

function onlDur(msec) {
  const h = msec / 3600000;
  if (h < 1) return Math.max(1, Math.round(h * 60)) + ' min';
  if (h < 36) return Math.round(h) + ' h';
  const d = Math.round(h / 24);
  return d + ' day' + (d === 1 ? '' : 's');
}
/**
 * Green → lime → yellow (half the time gone) → orange → red (all of it). The colours are the theme's
 * (--onl-* in app.css, with a set of their own on the selected row), mixed in oklch so the ones between stay clear and
 * bright (an hsl or srgb mix goes olive and brown, worst on dark).
 */
const ONL_STOPS = [[0, 'ok'], [0.25, 'lime'], [0.5, 'mid'], [0.75, 'late'], [1, 'due']];
function onlColour(r) {
  const x = Math.max(0, Math.min(1, r)), i = Math.max(1, ONL_STOPS.findIndex(([at]) => x <= at));
  const [a, from] = ONL_STOPS[i - 1], [b, to] = ONL_STOPS[i];
  return 'color-mix(in oklch, var(--onl-' + to + ') ' + Math.round((x - a) / (b - a) * 100) + '%, var(--onl-' + from + '))';
}
function onlTip(conv, s) {
  const n = convShort(conv), left = s.limit * 3600000 * (1 - s.ratio);
  if (s.kind === 'none') return 'No messages yet';
  if (s.kind === 'mine') return 'You wrote last, ' + onlDur(Date.now() - s.since) + ' ago';
  if (s.kind === 'theirs') return n + ' has been waiting ' + onlDur(Date.now() - s.since) + (left > 0 ? ' · ' + onlDur(left) + ' left to reply' : ' · overdue');
  return 'You last talked ' + onlDur(Date.now() - s.since) + ' ago (' + s.why + ')' + (left > 0 ? ' · start a new conversation within ' + onlDur(left) : ' · time to start a new conversation');
}
const convShort = (conv) => conv.meta.nickname || conv.meta.first_name || convName(conv);

/** Their picture, with the ring (the list and People; not in the conversation). */
function ringAvatar(conv, size, big) {
  if (!hasTimer(conv)) return convAvatar(conv, size, big);
  const s = replyState(conv);
  return '<span class="ring' + (s.ratio >= 1 && !replySnoozed(conv) ? ' due' : '') + '" style="--rc:' + (s.kind === 'none' ? 'var(--sep2)' : onlColour(s.ratio)) + '" data-tip="' + esc(onlTip(conv, s)) + '">' + convAvatar(conv, size - 8, big) + ringLines() + '</span>';
}
/** What the outline is made of (app.css). The part that turns while someone's selected goes by the clock: the list is rebuilt often. */
const ringLines = () => { const t = performance.now(); return '<svg class="r-sv" style="--rt2:' + -Math.round(t % 16000) + 'ms" aria-hidden="true"><rect class="r-ln"/><rect class="r-fx"/><rect class="r-pc"/></svg><i class="r-hx"></i><i class="r-id" style="--rt:' + -Math.round(t % 8000) + 'ms"></i>'; };
/** The few words beside the date once it's more than half way. */
function dueChip(conv) {
  if (!hasTimer(conv)) return '';
  const s = replyState(conv);
  if (s.ratio < 0.5 || s.kind === 'mine' || s.kind === 'none') return '';
  const left = s.limit * 3600000 * (1 - s.ratio);
  return '<span class="c-due" style="--rc:' + onlColour(s.ratio) + '">' + (left > 0 ? onlDur(left) + ' left' : s.kind === 'theirs' ? 'Reply now' : 'Say hi') + '</span>';
}
/** Who comes first: the most overdue, whichever kind; those waiting for them last, the latest first. */
function onlineCompare(a, b) {
  const of = (c) => (hasTimer(c) ? replyState(c) : { kind: 'mine' }), x = of(a), y = of(b);   // without a response time: by when you last talked, after those who are waiting
  const score = (s) => (s.kind === 'none' ? -2 : s.kind === 'mine' ? -1 : s.ratio + (s.kind === 'theirs' ? 0.0001 : 0));
  const d = score(y) - score(x);
  return Math.abs(d) > 1e-9 ? d : sortKey(a) < sortKey(b) ? 1 : -1;
}

/** Has a response time, and it's up (not put off). */
function isOverdue(c) {
  if (!hasTimer(c) || replySnoozed(c)) return false;
  const s = replyState(c);
  return s.ratio >= 1 && s.kind !== 'mine' && s.kind !== 'none';
}

/** Top of the list, when someone's overdue. */
function nudgeHTML() {
  if (S.settings.nudges === false) return '';
  const due = S.convs.filter(hasTimer).map((c) => ({ c, s: replyState(c) })).filter((x) => x.s.ratio >= 1 && x.s.kind !== 'mine' && !replySnoozed(x.c)).sort((a, b) => b.s.ratio - a.s.ratio);
  if (!due.length) return '';
  const { c, s } = due[0], n = esc(convShort(c)), ago = onlDur(Date.now() - s.since);
  const text = s.kind === 'theirs'
    ? (s.ratio >= 2 ? '<b>' + n + ' has been waiting ' + ago + '.</b> Even a short reply now is better than a long one later.' : '<b>' + n + ' has been waiting ' + ago + '.</b> ' + (isOnlineOnly(c) ? 'Messages are nearly all you two have: write' : 'Write') + ' back soon.')
    : '<b>You and ' + n + ' last talked ' + ago + ' ago.</b> Ask how they are, or pick something up from last time.';
  return '<div class="nudge' + (s.ratio >= 2 ? ' late' : '') + '" data-nudge="' + esc(c.file) + '"><div>' + text + (due.length > 1 ? ' <span class="muted">+' + (due.length - 1) + ' more</span>' : '') + '</div>' +
    '<div class="nudge-b"><button type="button" class="btn small primary" data-nact="reply">' + (s.kind === 'theirs' ? 'Reply' : 'Say hi') + '</button><button type="button" class="btn small" data-nact="later">Later…</button></div></div>';
}
function nudgeClick(e) {
  const box = e.target.closest('[data-nudge]');
  if (!box) return false;
  const conv = S.convs.find((c) => c.file === box.dataset.nudge);
  const b = e.target.closest('[data-nact]');
  if (!conv) return true;
  if (b && b.dataset.nact === 'later') { const r = b.getBoundingClientRect(); openCtxMenu(r.left, r.bottom + 4, replyItems(conv, true)); return true; }
  openConv(conv);
  if (b && !S.settings.editMode) qmToggle(true);
  return true;
}
/** Right-click someone in the list, or "Later…". */
function replyItems(conv, later) {
  if (!hasTimer(conv)) return [];
  const s = replyState(conv), mark = replyMark(conv), out = [];
  const tomorrow = new Date(); tomorrow.setDate(tomorrow.getDate() + 1); tomorrow.setHours(9, 0, 0, 0);
  if ((s.kind === 'theirs' || s.kind === 'open') && s.ratio >= 0.5) {
    if (replySnoozed(conv)) out.push({ label: 'Remind me again now', icon: 'clock', act: () => setReplyMark(conv, mark.mode || null) });
    else out.push({ label: 'Remind me in 3 hours', icon: 'clock', act: () => setReplyMark(conv, '', Date.now() + 3 * 3600000) }, { label: 'Remind me tomorrow morning', icon: 'clock', act: () => setReplyMark(conv, '', tomorrow.getTime()) });
  }
  if (s.kind === 'theirs') out.push({ label: 'It doesn’t need a reply', icon: 'check', act: () => { setReplyMark(conv, 'done'); toast('Then you have ' + onlDur(F.replyWithin(conv.meta) * 2 * 3600000) + ' from their last message to start a new conversation', { key: 'reply', action: { label: 'Undo', fn: () => setReplyMark(conv, null) } }); } });
  else if (s.kind === 'open' && lastTalker(conv) !== 'Me') out.push({ label: 'It does need a reply', icon: 'reply', act: () => setReplyMark(conv, 'needs') });
  if (later && !out.length) out.push({ label: 'Nothing to put off', disabled: true, act: () => {} });
  return out;
}
function lastTalker(conv) { for (let i = conv.messages.length - 1; i >= 0; i--) if (conv.messages[i].sender !== 'System') return conv.messages[i].sender; return ''; }

/** On brings the other two with it (each can be turned off again); off leaves them as they are: someone you've met can still matter. */
function setOnlineOnly(conv, on) {
  const meta = conv.meta, close = F.isClose(meta), timer = F.responseTime(meta);
  meta.online_only = !!on;
  if (on) { delete meta.close; delete meta.response_time; } else { F.setMark(meta, 'close', close); F.setMark(meta, 'response_time', timer); }
  onlSave(conv);
  toast(on ? convShort(conv) + ' is marked online only: at the top of the list, with a response time, and a pause before you send'
    : convShort(conv) + ' isn’t marked online only any more' + (close || timer ? ', but ' + (close && timer ? 'stays close, with a response time' : close ? 'stays close' : 'keeps the response time') : ''), { key: 'online' });
}
function setClose(conv, on) {
  F.setMark(conv.meta, 'close', on); onlSave(conv);
  toast((isGroup(conv) ? convName(conv) : convShort(conv)) + (on ? ' is at the top of the list, and is never hidden for being quiet' : ' is with everyone else in the list'), { key: 'online' });
}
function setTimer(conv, on) {
  F.setMark(conv.meta, 'response_time', on); onlSave(conv);
  toast(on ? 'The outline shows how long ' + convShort(conv) + ' has been waiting: red after ' + onlDur(F.replyWithin(conv.meta) * 3600000) : 'No response time for ' + convShort(conv) + ' any more', { key: 'online' });
}
function onlSave(conv) {
  if (isClose(conv)) delete S.settings.hiddenConvs[conv.file];   // out of "Hidden"
  saveConv(conv); saveSettings(); renderSidebar();
}
/** For right-clicking someone in the list. */
function onlineItems(conv) {
  const close = isClose(conv), timer = hasTimer(conv), online = isOnlineOnly(conv);
  return [{ label: close ? 'Not close / important' : 'Close / important', icon: close ? 'x' : 'pin', act: () => setClose(conv, !close) },
    isGroup(conv) ? null : { label: timer ? 'No response time' : 'Show response time', icon: timer ? 'x' : 'clock', act: () => setTimer(conv, !timer) },
    isGroup(conv) ? null : { label: online ? 'Not online only' : 'Primarily online only', icon: online ? 'x' : 'chat', act: () => setOnlineOnly(conv, !online) }].filter(Boolean);
}
const ONL_WITHIN = [['6h', '6 hours'], ['12h', '12 hours'], ['24h', '24 hours'], ['2 days', '2 days'], ['3 days', '3 days'], ['7 days', '1 week']];
const ONL_WAIT = [['0', 'No wait'], ['0.05', '0.05 seconds a word'], ['0.1', '0.1 seconds a word'], ['0.15', '0.15 seconds a word'], ['0.2', '0.2 seconds a word'], ['0.3', '0.3 seconds a word'], ['0.4', '0.4 seconds a word'], ['0.6', '0.6 seconds a word']];
/** The settings in someone's details (peopleui.js, dialogs.js). */
function onlineFieldsHTML(meta) {
  const box = (k, on, title, note) => '<label class="check"><input type="checkbox" data-onl="' + k + '"' + (on ? ' checked' : '') + '> <b>' + title + '</b></label><p class="st-note">' + note + '</p>';
  const closeBox = box('close', F.isClose(meta), 'Close / important', 'At the top of your list, never hidden for being quiet, and Windows tells you when they write.');
  if (F.convType(meta) === 'group') return '<div class="onl-f">' + closeBox + '</div>';
  const now = F.replyWithin(meta), on = F.onlineOnly(meta), timer = F.responseTime(meta);
  const opts = ONL_WITHIN.slice();
  if (!opts.some(([v]) => F.replyWithin({ reply_within: v }) === now)) opts.push([String(meta.reply_within), onlDur(now * 3600000)]);
  const wait = F.sendWait(meta), waits = ONL_WAIT.slice();
  if (!waits.some(([v]) => +v === wait)) { waits.push([String(wait), wait + ' seconds a word']); waits.sort((a, b) => a[0] - b[0]); }
  return '<div class="onl-f">' + box('on', on, 'Primarily online only', 'You don’t see each other in person, so messages are nearly all they have to go on. Claude takes extra care over how things could be read, and you read each message again before it’s sent. Ticking this ticks the two below as well; untick either if you’d rather not.') +
    '<div class="field onl-w" data-for="on"' + (on ? '' : ' hidden') + '><label>Wait before sending</label><select class="inp" data-onl="wait">' + waits.map(([v, l]) => '<option value="' + esc(v) + '"' + (+v === wait ? ' selected' : '') + '>' + esc(l + (+v ? ' (' + onlSecs(20, +v) + ' s for 20 words)' : '')) + '</option>').join('') +
    '</select><span class="hint">Your message is shown once more, and Send unlocks after this. Longer messages wait longer.</span></div>' +
    closeBox + box('timer', timer, 'Response time indicator', 'A coloured outline round their picture shows how long they’ve been waiting, you’re reminded when it’s time, and whoever has waited longest comes first.') +
    '<div class="field onl-w" data-for="timer"' + (timer ? '' : ' hidden') + '><label>Aim to reply within</label><select class="inp" data-onl="within">' + opts.map(([v, l]) => '<option value="' + esc(v) + '"' + (F.replyWithin({ reply_within: v }) === now ? ' selected' : '') + '>' + esc(l) + '</option>').join('') +
    '</select><span class="hint">The outline goes from green to yellow to red over this time. After a goodnight or a call you have twice as long to start a new conversation.</span></div></div>';
}
function onlineCollect(el, meta) {
  const on = $('[data-onl="on"]', el), w = $('[data-onl="within"]', el), close = $('[data-onl="close"]', el), timer = $('[data-onl="timer"]', el);
  if (!close) return;
  if (!on) { F.setMark(meta, 'close', close.checked); return; }   // a group
  if (on.checked && !F.onlineOnly(meta)) close.checked = timer.checked = true;   // just ticked: these come with it
  meta.online_only = on.checked;
  F.setMark(meta, 'close', close.checked); F.setMark(meta, 'response_time', timer.checked);
  if (timer.checked && F.replyWithin({ reply_within: w.value }) !== 24) meta.reply_within = w.value; else if (timer.checked) delete meta.reply_within;
  const p = $('[data-onl="wait"]', el);
  if (on.checked) { if (+p.value !== F.sendWait({})) meta.send_wait = p.value; else delete meta.send_wait; }
  for (const f of $$('.onl-w', el)) f.hidden = !(f.dataset.for === 'on' ? on : timer).checked;
}

/* ---------------------------------------------------------------- reminders */
function inQuiet(d) {
  const t = d.getHours() * 60 + d.getMinutes(), a = hmToMin(S.settings.quietFrom || '22:30'), b = hmToMin(S.settings.quietTo || '08:30');
  return a === b ? false : a < b ? t >= a && t < b : t >= a || t < b;
}
/** Every minute, and every 15 from the host in the tray: the rings, and a Windows notification when someone's (nearly) overdue. */
function onlineTick() {
  if (S.loading) return;
  if (typeof remindTick === 'function') { remindTick(); laterTick(); }   // remind.js, later.js
  if (!document.hidden) renderTheirTime();
  const list = S.convs.filter(hasTimer);
  const sig = list.map((c) => { const s = replyState(c); return c.file + s.kind + Math.round(Math.min(1.02, s.ratio) * 60) + onlDur(Math.abs(s.limit * 3600000 * (1 - s.ratio))) + replySnoozed(c); }).join('|');
  if (sig !== ONL.sig && !document.hidden && !S.sbQuery.trim() && !sbFiltered()) renderSidebar();
  ONL.sig = sig;
  if (S.settings.nudges === false || inQuiet(new Date()) || (document.hasFocus() && (!askPhones().any || linkHere())) || linkPeerFront()) return;
  const tell = (title, text, c) => { H.notify(title, text, c.file); askNews(c, title, text, 'remind'); };   // your phone too (ask.js)
  const log = S.settings.nudgeLog = S.settings.nudgeLog || {};
  for (const c of list) {
    const s = replyState(c);
    if (s.kind !== 'theirs' && s.kind !== 'open') continue;
    if (replySnoozed(c) || isMuted(c)) continue;      // mute.js
    const key = replyKey(c), was = log[c.file] && log[c.file].key === key ? log[c.file] : { key, n: 0, at: 0, soon: false };
    const n = convShort(c), ago = onlDur(Date.now() - s.since);
    if (s.ratio >= 1) {
      if (Date.now() - was.at < Math.max(3, F.replyWithin(c.meta) / 4) * 3600000) continue;
      log[c.file] = { key, n: was.n + 1, at: Date.now(), soon: true };
      if (s.kind === 'theirs') tell((was.n ? n + ' is still waiting' : 'Reply to ' + n), 'It’s been ' + ago + (was.n ? '. Even a quick message would mean a lot.' : ' since they wrote.'), c);
      else tell('Say hi to ' + n, 'You last talked ' + ago + ' ago.', c);
    } else if (s.ratio >= 0.75 && !was.soon && s.kind === 'theirs') {
      log[c.file] = Object.assign(was, { soon: true, at: 0 });
      tell(n + ' is waiting for a reply', onlDur(s.limit * 3600000 * (1 - s.ratio)) + ' left of the time you gave yourself.', c);
    } else continue;
    saveSettings();
  }
}

/* ---------------------------------------------------------------- before sending */
/** Things that read colder on a screen than they're meant. Only a prompt to look again: nothing is stopped by it. */
function onlFlags(texts) {
  const out = [], all = texts.join('\n');
  const says = (re) => { const m = re.exec(all); return m ? m[0].trim() : ''; };
  const words = all.trim().split(/\s+/).filter(Boolean).length;
  let w;
  if (words <= 2 && /^(k+|ok(ay)?|fine|sure|cool|nice|yes|yeah|yep|no|nah|nope|lol|right|whatever)[.!]?$/i.test(all.trim())) out.push('On its own, “' + all.trim() + '” can read as cold or annoyed.');
  if (words > 2 && words <= 12 && /[a-z)]\.$/.test(all.trim()) && !/[!?😀-🙏❤]/u.test(all)) out.push('A short message that ends with a full stop can sound serious or upset.');
  if ((w = says(/\b(whatever|calm down|relax|obviously|as i said|like i said|per my|you always|you never|why (didn.t|don.t|can.t) you|your (fault|problem)|not my problem|don.t care|get over it|dramatic|overreact\w*)\b/i))) out.push('“' + w + '” is easy to hear as irritated without your voice.');
  if ((w = says(/\b[A-Z]{4,}(\s+[A-Z]{2,})+\b/))) out.push('Capitals (“' + dtSnippet(w, 30) + '”) can look like shouting.');
  if ((w = says(/(^|\s)(jk|just kidding|sarcasm|\/s|no offen[cs]e)\b/i))) out.push('A joke that needs “' + w + '” may still sting: is it clear it’s a joke?');
  if (/\bwe need to talk\b|\bcan i ask you something\b/i.test(all)) out.push('Left hanging, that can worry someone: say what it’s about.');
  return out;
}
/**
 * Reactions that can be taken wrongly. list: [{ emoji, text (what they wrote), theirs }]; alone: nothing is written with them;
 * asked: they've asked something you haven't answered.
 */
function onlRxFlags(list, alone, asked) {
  const out = [], bare = (e) => String(e).replace(/\ufe0f|[\u{1f3fb}-\u{1f3ff}]/gu, '');
  const has = (...es) => list.find((r) => r.theirs && es.includes(bare(r.emoji)));
  let r;
  if ((r = list.find((x) => x.theirs && ['😂', '🤣', '😆', '💀', '😹'].includes(bare(x.emoji)) && ONL_HARD.test(x.text)))) out.push('They may have meant that seriously: could ' + r.emoji + ' feel like being laughed at?');
  if ((r = has('👎'))) out.push('👎 can sting. Will they know what it’s about?');
  if ((r = has('❓'))) out.push('❓ can look annoyed, or like you don’t believe them. Asking in words is clearer.');
  if ((r = has('🙂', '🙄', '😐', '😑', '😒'))) out.push(r.emoji + ' often reads as sarcastic or annoyed.');
  if (alone && (r = has('👍', '👌', '🆗'))) out.push(r.emoji + ' on its own can read as “noted”, or as the end of the conversation.');
  if (alone && asked) out.push('They asked you something: a reaction on its own leaves it unanswered.');
  return out;
}
const ONL_HARD = /\b(sad|cry(ing)?|cried|upset|hurts?|died|dying|passed away|funeral|anxious|anxiety|scared|afraid|worried|depress\w*|lonely|hospital|hate (myself|my life)|(feel|feeling|felt) (so |really |kinda |pretty |very )?(bad|down|awful|terrible|horrible|sick)|broke up|miss (him|her|them|you)|i.?m sorry)\b/i;
/** Is something they asked since you last wrote still unanswered? */
function onlAsked(conv) {
  for (let i = conv.messages.length - 1, k = 0; i >= 0 && k < 20; i--, k++) {
    const m = conv.messages[i];
    if (m.sender === 'Me') return false;
    if (m.sender !== 'System' && !m.unsent && !m.deleted && /\?/.test(plainTextOf(conv, m).replace(/https?:\S+/g, ''))) return true;
  }
  return false;
}
/** Seconds to wait for this many words: like 12 words more, so a short one still gets a moment; no longer than for 166. */
const onlSecs = (words, perWord) => perWord > 0 ? Math.max(1, Math.round((12 + Math.max(2, Math.min(166, words))) * perWord)) : 0;
function onlWait(texts, meta) {
  return onlSecs(texts.join(' ').split(/\s+/).filter(Boolean).length, F.sendWait(meta));
}
const ONL_ASK_RX = ['Is it the right one, on the right message?', 'If they were having a bad day, how would this land?', 'Would a few words say it better, or go well with it?'];
const ONL_ASK = ['Could any of it be read more coldly than you mean, by someone who can’t see your face?', 'If they were having a bad day, how would this land?', 'Have you answered what they said, and asked something back?', 'Would you be happy to get this one?'];
/** One reaction as it's about to be made: the emoji as they'll see it, and the message it's for. */
function onlRxHTML(conv, r) {
  const prev = Emoji.use(Emoji.styleForAll([effectivePlatform(conv, r.m)], conv));
  let e; try { e = Emoji.html(r.emoji); } finally { Emoji.use(prev); }
  return '<div class="onl-rx"><span class="drx-e">' + e + '</span><span class="onl-rx-t"><small>' + (r.m.sender === 'Me' ? 'on your message' : 'on what ' + esc(convShort(conv)) + ' wrote') + '</small>' + quoteHTML(conv, r.m) + '</span></div>';
}
/**
 * A reaction about to be sent (on) or taken off straight away. → true (go ahead) | false | 'draft' (put it in a draft
 * instead: offered with canDraft). Anyone but someone online only: true at once.
 */
function onlineReact(conv, m, emoji, on, canDraft) {
  if (!isOnlineOnly(conv)) return Promise.resolve(true);
  if (!on) return confirmDialog('Take off your ' + (/^</.test(emoji) ? 'reaction' : emoji) + '?', esc(convShort(conv)) + ' may have seen it already, and may wonder why it’s gone.', 'Take it off');
  return onlinePause(conv, [], null, [{ emoji, m }], { quick: true, canDraft });
}
/** The next nine in the morning where they are. */
const onlMorning = (conv) => (remindTimes(conv).find((x) => x.t === 'In their morning') || {}).at || 0;
/**
 * Shows what's about to go to someone online only, and waits. → true (send) | false. Others: true at once.
 * reacts (2.44): the reactions going with it, [{ emoji, m }]. o.quick: just a reaction, sent as you chose it (onlineReact).
 * o.later (2.48): when it's night for them, it can go in their morning instead → 'morning' (onlMorning says when that is).
 */
function onlinePause(conv, texts, apps, reacts, o) {
  texts = texts.map((t) => String(t || '').trim()).filter(Boolean);
  reacts = reacts || []; o = o || {};
  const pics = o.pics || [];   // pictures that go with it (2.47)
  if (!isOnlineOnly(conv) || (!texts.length && !reacts.length && !pics.length)) return Promise.resolve(true);
  const sig = conv.file + '\n' + reacts.map((r) => r.emoji + r.m.uid + '\n').join('') + texts.join('\n\n') + pics.map((p) => '\n' + p.path).join('');
  if (!o.quick && ONL.okd && ONL.okd.sig === sig && Date.now() - ONL.okd.at < 10 * 60000) return Promise.resolve(true);   // read already (it failed, and you're trying again)
  const n = convShort(conv), only = !texts.length && !pics.length, go = o.go || (only ? 'React' : 'Send');
  const flags = (texts.length ? onlFlags(texts) : []).concat(onlRxFlags(reacts.map((r) => ({ emoji: r.emoji, text: plainTextOf(conv, r.m), theirs: r.m.sender !== 'Me' })), only, only && onlAsked(conv)));
  const there = only || o.go || isGroup(conv) ? null : F.theirTime(conv.meta), night = !!there && (+there.hm.slice(0, 2) >= 23 || +there.hm.slice(0, 2) < 7), dawn = night && o.later && !pics.length && laterCan() ? onlMorning(conv) : 0;
  let left = onlWait(texts, conv.meta);
  const prevEmo = Emoji.use(Emoji.styleForAll(apps || [F.defaultService(conv.meta)], conv));   // as they'll see it
  const msgs = reacts.map((r) => onlRxHTML(conv, r)).join('') + (pics.length ? pxHTML(pics) : '') + texts.map((t) => '<div class="onl-msg">' + Emoji.html(t) + '</div>').join('');
  Emoji.use(prevEmo);
  return new Promise((res) => {
    let timer = null;
    const entry = Modal.open({
      title: only ? 'React to ' + (reacts.length > 1 ? 'these ' + reacts.length + ' messages' : reacts[0].m.sender === 'Me' ? 'your own message' : n + '’s message') + '?' : 'Read it once more, as ' + n, cls: 'onl-dialog',
      body: '<p class="lead">' + esc(only ? ONL_ASK_RX[Math.floor(Math.random() * ONL_ASK_RX.length)] : ONL_ASK[Math.floor(Math.random() * ONL_ASK.length)]) + '</p>' +
        '<div class="onl-msgs">' + msgs + '</div>' +
        (flags.length ? '<div class="callout warn">' + ICON.alert + '<span>' + flags.map(esc).join('<br>') + '</span></div>' : '') +
        (night ? '<p class="onl-night">' + Emoji.html('🌙') + '<span>It’s ' + esc(fmtTime(there.hm)) + ' for ' + esc(n) + '</span>' + (dawn ? '<button type="button" class="btn" data-x="morning" data-tip="It goes by itself then, unless they write first">Send it in their morning · ' + esc(remindWhen(dawn)) + '</button>' : '') + '</p>' : ''),
      footer: (o.quick ? (o.canDraft ? '<button type="button" class="btn ghost" data-x="draft" data-tip="Keep it with your draft and send it later">' + ICON.compose + 'Add to ' + (draftHas(conv) ? 'the' : 'a') + ' draft</button>' : '')
        : '<button type="button" class="btn ghost" data-x="ask" data-tip="' + (clCan() === 'ok' ? 'Beside the conversation; what you wrote stays in the box' : 'Copies a request to paste to Claude; what you wrote stays here') + '">' + ICON.sparkle + 'Ask Claude to check it</button>') + '<span class="grow"></span>' +
        '<button type="button" class="btn" data-x="no">' + (o.quick ? 'Cancel' : 'Keep editing') + '</button><button type="button" class="btn primary" data-x="yes"' + (left > 0 ? ' disabled>' + go + ' · ' + left : '>' + go) + '</button>',
      onOpen: (el) => {
        const yes = $('[data-x="yes"]', el);
        setTimeout(() => $('[data-x="no"]', el).focus(), 20);
        if (left > 0) timer = setInterval(() => {
          left--;
          yes.textContent = go + (left > 0 ? ' · ' + left : '');
          if (left <= 0) { yes.disabled = false; clearInterval(timer); }
        }, 1000);
        el.addEventListener('click', (e) => {
          const b = e.target.closest('[data-x]');
          if (!b || b.disabled) return;
          if (b.dataset.x === 'ask') {
            // (beside the conversation Claude knows who it's about, and what to look out for: Claude.cs)
            const here = clCan() === 'ok' && S.cur === conv && !clGoing(conv.file), q = ('Check this before I send it' + (here ? '. ' : ' to ' + convName(conv) + ' (online only; follow the draft-reply skill’s “Online only” check). ') + 'Could any of it be misread or come across as cold? Keep it sounding like me' + (here ? '. If something should change, suggest the smallest change.' : ', and keep it fun. If something should change, suggest the smallest change.') + '\n\n' + reacts.map((r) => 'React: ' + r.emoji + ' · ' + draftRefOf(conv, r.m) + '\n').join('') + (reacts.length ? '\n' : '') + texts.map((t) => '> ' + t.replace(/\n/g, '\n> ')).join('\n\n'));
            if (here) { res(false); Modal.close(entry); clToggle(true); clAsk(conv, q); return; }
            H.copyText(q); toast('Copied: paste it to Claude');
          }
          const ok = b.dataset.x === 'draft' || b.dataset.x === 'morning' ? b.dataset.x : b.dataset.x === 'yes';
          if (ok === true) ONL.okd = { sig, at: Date.now() };
          res(ok); Modal.close(entry);
        });
      },
      onClose: () => { clearInterval(timer); res(false); }
    });
  });
}
