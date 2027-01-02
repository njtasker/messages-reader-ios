/*
 * Messages — conversation file format (parser + serializer).
 *
 * One Markdown file per conversation:
 *
 *   ---                          front matter (contact / group details)
 *   format: messages/1          (files from version 1 say iphone-messages/1; both are read)
 *   type: contact
 *   first_name: Jane
 *   ...
 *   ---
 *   # Jane Smith                 title + legend (regenerated on every save)
 *   ## 2026-11-01 (Sunday)       one heading per day, oldest first
 *
 *   **Jane** 09:14               message header: sender, optional time, tags
 *   > Hey are you free later?    message text (every line starts with ">")
 *
 *   **Me** ~09:20 · SMS · AI
 *   Reply to: #3 · "Hey are you free later?"
 *   > Yeah!
 *   Reactions: ❤️ Jane
 *
 * Notes about the person (2.3) come before the messages, one section per group:
 *
 *   ## Notes: Real-life interactions
 *   Optional description of the group (plain lines).
 *
 *   ### 2026-08-12 ~09:00 · At breakfast      one note: optional date, time (~ = approximate) and title
 *   Plain text, as many lines and paragraphs as needed. A line starting with "#" is written "\#".
 *
 * The parser is deliberately lenient (so hand/AI edits with small mistakes
 * still load); the serializer always writes the canonical form.
 * Works in the browser (window.MsgFormat) and in Node (require).
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.MsgFormat = api;
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const FORMAT_ID = 'messages/1';
  const SERVICES = ['iMessage', 'SMS', 'MMS', 'RCS'];
  /*
   * Other messaging platforms. In files they're written as a header tag "via <Name>",
   * e.g. "**Jane** 21:12 · via WhatsApp". Any other name works too ("via Bumble");
   * these are just the ones the app knows (with colours and aliases).
   */
  const PLATFORMS = [
    { name: 'iMessage', color: '#0A7CFF', apple: true },
    { name: 'SMS', color: '#30C05A', apple: true, aliases: ['text', 'text message'] },
    { name: 'MMS', color: '#30C05A', apple: true },
    { name: 'RCS', color: '#30C05A', apple: true },
    { name: 'WhatsApp', color: '#128C7E', aliases: ['whats app', 'wa'] },
    { name: 'Messenger', color: '#0099FF', color2: '#A033FF', aliases: ['facebook messenger', 'fb messenger', 'facebook', 'fb'] },
    { name: 'Instagram', color: '#E1306C', color2: '#833AB4', aliases: ['ig', 'insta', 'instagram dm'] },
    { name: 'Snapchat', color: '#FFFC00', aliases: ['snap'] },
    { name: 'Discord', color: '#5865F2' },
    { name: 'Telegram', color: '#2AABEE' },
    { name: 'Signal', color: '#3A76F0' },
    { name: 'Slack', color: '#4A154B' },
    { name: 'Microsoft Teams', color: '#5B5FC7', aliases: ['teams', 'ms teams'] },
    { name: 'X', color: '#1D9BF0', aliases: ['twitter', 'x (twitter)', 'twitter dm', 'x dm'] },
    { name: 'LinkedIn', color: '#0A66C2', aliases: ['linked in'] },
    { name: 'TikTok', color: '#FE2C55', aliases: ['tik tok'] },
    { name: 'Reddit', color: '#FF4500' },
    { name: 'WeChat', color: '#07C160', aliases: ['weixin'] },
    { name: 'LINE', color: '#06C755' },
    { name: 'Viber', color: '#7360F2' },
    { name: 'Google Chat', color: '#1A73E8', aliases: ['hangouts', 'google hangouts'] },
    { name: 'Tinder', color: '#FD267A', color2: '#FF7854' },
    { name: 'Bumble', color: '#FFC629' },
    { name: 'Hinge', color: '#6B3FA0' },
    { name: 'Email', color: '#64748B', aliases: ['e-mail', 'mail', 'gmail', 'outlook'] }
  ];
  const PLATFORM_INDEX = new Map();
  for (const p of PLATFORMS) {
    PLATFORM_INDEX.set(p.name.toLowerCase(), p.name);
    for (const a of p.aliases || []) PLATFORM_INDEX.set(a, p.name);
  }
  const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  const CONTACT_KEYS = ['format', 'type', 'first_name', 'surname', 'nickname', 'phone', 'email', 'accounts', 'birthday', 'photo', 'photo_preset', 'photos', 'default_service', 'views_on', 'time_zone', 'online_only', 'close', 'response_time', 'reply_within', 'send_wait', 'added_from', 'enough_details', 'notes'];
  const GROUP_KEYS = ['format', 'type', 'name', 'participants', 'members', 'created', 'owner', 'admins', 'member_log', 'accounts', 'photo', 'photo_preset', 'photos', 'default_service', 'online_only', 'close', 'reply_within', 'notes'];
  const ATTACHMENT_KINDS = ['photo', 'video', 'live photo', 'audio', 'voice memo', 'gif', 'sticker', 'memoji', 'link', 'location', 'contact', 'file', 'document', 'other'];
  const TAPBACK_WORDS = {
    loved: '❤️', love: '❤️', heart: '❤️', hearted: '❤️',
    liked: '👍', like: '👍', thumbsup: '👍', 'thumbs up': '👍',
    disliked: '👎', dislike: '👎', 'thumbs down': '👎',
    laughed: '😂', 'laughed at': '😂', haha: '😂', laugh: '😂',
    emphasized: '‼️', emphasised: '‼️', '!!': '‼️', '‼': '‼️',
    questioned: '❓', question: '❓', '?': '❓', '❔': '❓'
  };

  let UID = 1;
  const nextUid = () => UID++;
  const pad = (n) => String(n).padStart(2, '0');

  function weekday(iso) {
    const [y, m, d] = iso.split('-').map(Number);
    return WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
  }

  function isValidDate(iso) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(iso)) return false;
    const [y, m, d] = iso.split('-').map(Number);
    const dt = new Date(Date.UTC(y, m - 1, d));
    return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
  }

  function canonService(s) {
    if (!s) return null;
    const t = String(s).trim().toLowerCase();
    if (t === 'imessage') return 'iMessage';
    if (t === 'sms' || t === 'text' || t === 'text message') return 'SMS';
    if (t === 'mms') return 'MMS';
    if (t === 'rcs') return 'RCS';
    return null;
  }

  /** Clean a user-typed platform name so it can't break a header line. */
  function sanitizePlatformName(s) {
    return String(s || '').replace(/[·•|,\r\n*#>]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 40);
  }

  /** Canonical name for any platform: Apple services, known apps (with aliases), or the cleaned name. */
  function canonPlatform(s) {
    let t = sanitizePlatformName(s).replace(/^(sent\s+)?(via|on|through|using)\s+/i, '');
    if (!t) return null;
    const apple = canonService(t);
    if (apple) return apple;
    return PLATFORM_INDEX.get(t.toLowerCase()) || t;
  }

  /** Built-in platform matched by its exact name (no aliases; "X" excluded) — for bare header tags like "· WhatsApp". */
  function knownPlatform(s) {
    const t = String(s || '').trim().toLowerCase();
    const p = PLATFORMS.find((x) => !x.apple && x.name.length > 1 && x.name.toLowerCase() === t);
    return p ? p.name : null;
  }

  const isApple = (name) => SERVICES.includes(name);
  const samePlatform = (a, b) => String(a || '').toLowerCase() === String(b || '').toLowerCase();

  function canonEmoji(e) {
    const t = String(e || '').trim();
    const low = t.toLowerCase();
    if (TAPBACK_WORDS[low]) return TAPBACK_WORDS[low];
    if (t === '❤' || t === '♥' || t === '♥️') return '❤️';
    if (t === '‼') return '‼️';
    return t;
  }

  function normText(s) {
    return String(s || '').normalize('NFKC').replace(/[︎️‍]/g, '').replace(/\s+/g, ' ').trim().toLowerCase();
  }

  /* ------------------------------------------------------------ messages */

  function newMessage(fields) {
    return Object.assign({
      uid: nextUid(),
      id: null,             // persisted numeric id (only written when something replies to it)
      date: null,           // 'YYYY-MM-DD' or null (unknown)
      time: null,           // 'HH:MM' (24h) or null (not recorded)
      approx: false,        // time is approximate
      sender: 'Me',         // 'Me', 'System', or the other person's label
      service: null,        // platform: iMessage/SMS/MMS/RCS or any app name ("WhatsApp"); null = conversation default
      ai: false,            // WasAITranscribed
      edited: false,
      unsent: false,        // taken back by the sender (the text is kept if it was archived before)
      deleted: false,       // deleted after it was archived (kept, shown faded)
      scheduled: false,     // 2.12.1: scheduled and not sent yet (with deleted: deleted before it was sent)
      scheduledFor: '',     // 2.12.1: 'YYYY-MM-DD HH:MM' it was (or is) scheduled to be sent at
      history: [],          // earlier versions of an edited message, oldest first: [{ when, text }]
      editedAt: '',         // 2.33: when an edited message got its current text: 'HH:MM' that day, else 'YYYY-MM-DD HH:MM'
      failed: false,        // "Not Delivered"
      tags: [],             // unknown header tags (preserved)
      replyTo: null,        // uid of the message being replied to
      replyRaw: null,       // unresolved "Reply to:" value (preserved verbatim)
      reactions: [],        // [{emoji, by}]
      attachments: [],      // [{kind, desc, file}]
      text: '',
      effect: '',
      status: '',
      note: '',
      comments: [],         // 2.18: [{ by, at, text[, on] }]: mine and Claude's, never sent (on: which words or messages, 2.84: parseAbout)
      summary: null,        // 2.18, calls: { source, edited, text }: what was talked about
      extra: []             // unknown metadata lines [key, value] (preserved)
    }, fields || {});
  }

  function senderKey(sender, myName) {
    const s = String(sender || '').trim();
    const low = s.toLowerCase();
    if (low === 'me' || low === 'you' || low === 'myself' || (myName && low === String(myName).trim().toLowerCase())) return 'Me';
    if (low === 'system') return 'System';
    return s;
  }
  /**
   * 2.35.1: the owner's name as it can be read as "Me" in this conversation: '' when someone else in it goes by the same
   * name (your own contact card, for messages to yourself; another the owner). Their messages used to turn into yours whenever
   * the file was read, and each start's first sync then added them again.
   */
  function ownName(meta, myName) {
    const me = String(myName || '').trim(), low = me.toLowerCase();
    if (!me || !meta) return me;
    const others = convType(meta) === 'group' ? participants(meta) : [contactLabel(meta)];
    return others.some((n) => n.toLowerCase() === low) ? '' : me;
  }

  /* -------------------------------------------------------------- parse */

  const HEADER_RE = /^\*\*(.+?)\*\*:?(?:\s+(.*))?$/;
  const META_RE = /^(reply to|replying to|in reply to|reactions?|tapbacks?|attachments?|transcript|description|effect|status|scheduled|note|notes|comment|summary|edited|before edit)\s*:\s*(.*)$/i;

  function parseHeader(line, myName) {
    const m = HEADER_RE.exec(line.trim());
    if (!m) return null;
    const msg = newMessage({ sender: senderKey(m[1].replace(/:$/, ''), myName) });
    let rest = (m[2] || '').trim().replace(/^\(([^)]*)\)/, '$1').trim();
    rest = rest.replace(/^[·•|]\s*/, '');
    const tm = /^(~|≈|approx\.?\s*)?(\d{1,2})[:.](\d{2})(?:\s*([AaPp])\.?\s*[Mm]\.?)?(?=\s|·|•|\||,|$)/.exec(rest);
    if (tm) {
      let h = +tm[2];
      const mi = +tm[3];
      if (tm[4]) {
        const pm = /p/i.test(tm[4]);
        if (h === 12) h = pm ? 12 : 0; else if (pm) h += 12;
      }
      if (h < 24 && mi < 60) {
        msg.time = pad(h) + ':' + pad(mi);
        msg.approx = !!tm[1];
        rest = rest.slice(tm[0].length);
      }
    } else {
      const u = /^~?\s*(--:--|\?\?:\?\?)/.exec(rest);
      if (u) rest = rest.slice(u[0].length);
    }
    const tokens = rest.split(/\s*[·•|,]\s*/).map((s) => s.trim()).filter(Boolean);
    for (const tok of tokens) {
      const low = tok.toLowerCase();
      let mm;
      let via;
      if (canonService(tok) && low !== 'text') msg.service = canonService(tok);
      else if ((via = /^(?:sent\s+)?(?:via|on|through)\s+(.+)$/i.exec(tok))) msg.service = canonPlatform(via[1]);
      else if (knownPlatform(tok)) msg.service = knownPlatform(tok);
      else if ((mm = /^#(\d+)$/.exec(tok))) msg.id = +mm[1];
      else if (low === 'ai' || low === 'ai-transcribed' || low === 'ai transcribed' || low === 'transcribed') msg.ai = true;
      else if (low === 'edited') msg.edited = true;
      else if (low === 'unsent') msg.unsent = true;
      else if (low === 'deleted') msg.deleted = true;
      else if (low === 'scheduled') msg.scheduled = true;
      else if (low === 'not delivered' || low === 'failed' || low === 'undelivered') msg.failed = true;
      else msg.tags.push(tok);
    }
    return msg;
  }

  function parseDateHeading(s) {
    const t = s.trim();
    let m = /^(\d{4})-(\d{1,2})-(\d{1,2})\b/.exec(t);
    if (m) {
      const iso = m[1] + '-' + pad(+m[2]) + '-' + pad(+m[3]);
      return isValidDate(iso) ? iso : undefined;
    }
    if (/^(unknown date|undated|date unknown|no date)\b/i.test(t)) return null;
    // Lenient: "Sunday, 1 November 2026", "1 Nov 2026", "November 1, 2026"
    const cleaned = t.replace(/^(mon|tue|wed|thu|fri|sat|sun)[a-z]*,?\s*/i, '').replace(/\(.*\)$/, '').trim();
    if (/\d{4}/.test(cleaned) && /[a-z]/i.test(cleaned)) {
      const ms = Date.parse(cleaned + ' 12:00 UTC');
      if (!isNaN(ms)) {
        const d = new Date(ms);
        return d.getUTCFullYear() + '-' + pad(d.getUTCMonth() + 1) + '-' + pad(d.getUTCDate());
      }
    }
    return undefined;
  }

  function parseReactions(value, msg) {
    const out = [];
    for (const part of value.split(/\s*[·,;]\s*/)) {
      const p = part.trim();
      if (!p) continue;
      let emoji, by = '';
      const m = /^(\S+)\s+(?:by\s+|from\s+)?(.+)$/i.exec(p);
      if (m) { emoji = m[1]; by = m[2].trim(); } else { emoji = p; }
      // "Jane loved" / "Loved by Jane" style
      if (TAPBACK_WORDS[by.toLowerCase()]) { const tmp = emoji; emoji = by; by = tmp; }
      out.push({ emoji: canonEmoji(emoji), by: by });
    }
    return out;
  }

  function parseAttachment(value) {
    let v = value.trim();
    let kind = '', desc = '', file = '', from = '';
    const br = /^\[([^\]]+)\]\s*(.*)$/.exec(v);
    if (br) { kind = br[1].trim().toLowerCase(); v = br[2]; }
    const parts = v.split(/\s+·\s+/).map((s) => s.trim()).filter((s) => s !== '');
    const rest = [];
    for (const p of parts) {
      const fm = /^file:\s*(.+)$/i.exec(p) || /^\(file:\s*(.+)\)$/i.exec(p);
      if (fm) { file = fm[1].trim(); continue; }
      const fr = /^from:\s*(https?:\/\/\S+|recording)$/i.exec(p);   // saved from a link (2.8: Google Photos), or a call's own recording (2.18)
      if (fr) { from = fr[1]; continue; }
      if (!kind && ATTACHMENT_KINDS.includes(p.toLowerCase())) { kind = p.toLowerCase(); continue; }
      rest.push(p);
    }
    desc = rest.join(' · ');
    const inline = /\s*\(file:\s*([^)]+)\)\s*$/i.exec(desc);
    if (inline) { file = inline[1].trim(); desc = desc.slice(0, inline.index).trim(); }
    if (!kind) kind = 'attachment';
    return from ? { kind, desc, file, from } : { kind, desc, file };
  }

  /**
   * "Transcript: gemini-flash-latest · edited" → { source, edited, lines } (text follows on "~" lines).
   * "Transcript: none · no sound" (2.8.1): nothing to transcribe → { source: 'none', reason } ('no sound', 'no speech'
   * or 'not suitable'; the attachment's description says what's in it). Never transcribed automatically.
   */
  function parseTranscriptHead(value) {
    const parts = String(value || '').split(/\s+·\s+/).map((s) => s.trim()).filter(Boolean);
    const edited = parts.some((p) => p.toLowerCase() === 'edited');
    const rest = parts.filter((p) => p.toLowerCase() !== 'edited');
    if (rest.length && rest[0].toLowerCase() === 'none') return { source: 'none', reason: rest.slice(1).join(' · '), edited, text: '', lines: [] };
    return { source: rest.join(' · '), edited, text: '', lines: [] };
  }

  function parseReply(value) {
    const idm = /#(\d+)/.exec(value);
    const sm = /"(.*)"/.exec(value) || /“(.*)”/.exec(value);
    let snippet = sm ? sm[1] : value.replace(/#\d+/, '').replace(/^[\s·:-]+|[\s·:-]+$/g, '');
    return { id: idm ? +idm[1] : null, snippet: snippet.replace(/…$|\.\.\.$/, '').trim() };
  }

  function stripQuotes(v) {
    const m = /^"(.*)"$/.exec(v) || /^'(.*)'$/.exec(v);
    return m ? m[1] : v;
  }

  /* --------------------------------------------------------------- notes */
  // "## Notes: <group>" (lenient: "## Notes — x", "## Notes" alone)
  const NOTES_RE = /^##\s+notes?\b\s*(?:[:·•—–|-]\s*(.*?))?\s*$/i;

  function newNoteGroup(name) { return { name: cleanNoteName(name) || 'Notes', desc: '', entries: [] }; }
  function newNote(fields) { return Object.assign({ date: null, time: null, approx: false, title: '', text: '' }, fields || {}); }
  function cleanNoteName(s) { return String(s || '').replace(/[\r\n]+/g, ' ').replace(/\s+/g, ' ').trim(); }

  /** "2026-08-12 ~09:00 · At breakfast" → { date, time, approx, title }. No date: the whole heading is the title. */
  function parseNoteHead(s) {
    const h = newNote();
    let r = String(s || '').trim();
    const dm = /^(\d{4})-(\d{1,2})-(\d{1,2})(?=[\s·•|,]|$)/.exec(r);
    if (dm) {
      const iso = dm[1] + '-' + pad(+dm[2]) + '-' + pad(+dm[3]);
      if (isValidDate(iso)) {
        h.date = iso;
        r = r.slice(dm[0].length).trim().replace(/^\((mon|tues|wednes|thurs|fri|satur|sun)day\)\s*/i, '');
        const tm = /^(~|≈)?(\d{1,2})[:.](\d{2})(?:\s*([AaPp])\.?\s*[Mm]\.?)?(?=[\s·•|,]|$)/.exec(r);
        if (tm) {
          let hh = +tm[2];
          if (tm[4]) { const pm = /p/i.test(tm[4]); if (hh === 12) hh = pm ? 12 : 0; else if (pm) hh += 12; }
          if (hh < 24 && +tm[3] < 60) { h.time = pad(hh) + ':' + tm[3]; h.approx = !!tm[1]; r = r.slice(tm[0].length).trim(); }
        }
        r = r.replace(/^[·•|,:—–-]\s*/, '');
      }
    }
    if (!h.date && /^\(?(undated|no date|untitled)\)?$/i.test(r)) r = '';
    h.title = cleanNoteName(r);
    return h;
  }

  function noteHeading(e) {
    const parts = [];
    if (e.date) parts.push(e.date + (e.time ? ' ' + (e.approx ? '~' : '') + e.time : ''));
    const t = cleanNoteName(e.title);
    if (t) parts.push(t);
    return '### ' + (parts.join(' · ') || '(undated)');
  }

  /** Lines of a note's text (or a group's description), blank lines at either end dropped. */
  function noteText(lines) {
    const a = lines.slice();
    while (a.length && !a[0].trim()) a.shift();
    while (a.length && !a[a.length - 1].trim()) a.pop();
    return a.join('\n');
  }
  /** A line starting with "#" would end the note: it's written "\#" (and a "\#" line "\\#"). */
  const escNoteLine = (l) => l.replace(/^(\\*#)/, '\\$1');
  const unescNoteLine = (l) => l.replace(/^\\(\\*#)/, '$1');

  function notesBlocks(notes) {
    const out = [];
    const body = (text) => noteText(String(text || '').replace(/\r/g, '').split('\n')).split('\n').map(escNoteLine);
    for (const g of notes || []) {
      out.push('## Notes: ' + (cleanNoteName(g.name) || 'Notes'), '');
      if (String(g.desc || '').trim()) out.push(...body(g.desc), '');
      for (const e of g.entries || []) {
        out.push(noteHeading(e));
        if (String(e.text || '').trim()) out.push(...body(e.text));
        out.push('');
      }
    }
    return out;
  }

  /**
   * Parse a conversation file (or a snippet of message blocks).
   * opts: { myName, defaultDate }
   */
  function parse(text, opts) {
    opts = opts || {};
    let myName = opts.myName || '';
    text = String(text || '').replace(/^﻿/, '').replace(/\r\n?/g, '\n');
    const lines = text.split('\n');
    const meta = {};
    const extraKeys = [];
    const warnings = [];
    let i = 0;
    let hasFrontMatter = false;

    const setMeta = (key, val) => {
      if (!(key in meta) && !CONTACT_KEYS.includes(key) && !GROUP_KEYS.includes(key) && !extraKeys.includes(key)) extraKeys.push(key);
      meta[key] = val;
    };

    // skip leading blank lines
    while (i < lines.length && lines[i].trim() === '') i++;
    if (i < lines.length && lines[i].trim() === '---') {
      hasFrontMatter = true;
      i++;
      while (i < lines.length && lines[i].trim() !== '---') {
        const line = lines[i];
        const m = /^([A-Za-z_][\w -]*?)\s*:(?:\s(.*)|\s*)$/.exec(line);
        if (m) {
          const key = m[1].trim().toLowerCase().replace(/[\s-]+/g, '_');
          const val = (m[2] || '').trim();
          if (/^[|>][-+]?$/.test(val)) {
            const block = [];
            i++;
            while (i < lines.length && lines[i].trim() !== '---' && (/^\s/.test(lines[i]) || lines[i].trim() === '')) { block.push(lines[i]); i++; }
            while (block.length && block[block.length - 1].trim() === '') block.pop();
            const indent = Math.min(...block.filter((l) => l.trim()).map((l) => /^\s*/.exec(l)[0].length), 99);
            setMeta(key, block.map((l) => l.slice(Math.min(indent, l.length))).join('\n'));
            continue;
          }
          setMeta(key, stripQuotes(val));
        } else if (line.trim() && !line.trim().startsWith('#')) {
          warnings.push({ line: i + 1, text: line, msg: 'Unrecognised front-matter line' });
        }
        i++;
      }
      i++; // closing ---
      myName = ownName(meta, myName);
    }

    const messages = [];
    const notes = [];
    let curDate = opts.defaultDate || null;
    let cur = null;       // message whose block we're in
    let last = null;      // last message seen
    let started = false;  // past the preamble?
    let blankSinceLast = false;
    let ng = null, ne = null;   // the notes group (and note) whose lines we're in

    for (; i < lines.length; i++) {
      const line = lines[i];
      const t = line.trim();
      let m;

      // notes: "## Notes: <group>" sections (written before the messages; read anywhere), "### …" = one note
      if ((m = NOTES_RE.exec(line))) {
        ng = { name: cleanNoteName(m[1]) || 'Notes', desc: '', entries: [], _lines: [] };
        notes.push(ng); ne = null; cur = null;
        continue;
      }
      if (ng) {
        if (/^#{1,2}\s/.test(line)) { ng = ne = null; }   // the next section: handled below
        else if ((m = /^###\s+(.*)$/.exec(line))) { ne = parseNoteHead(m[1]); ne._lines = []; ng.entries.push(ne); continue; }
        else { (ne || ng)._lines.push(unescNoteLine(line)); continue; }
      }

      if ((m = /^#{2,4}\s+(.*)$/.exec(t))) {
        const d = parseDateHeading(m[1]);
        if (d !== undefined) { curDate = d; cur = null; started = true; continue; }
        if (started) warnings.push({ line: i + 1, text: line, msg: 'Heading is not a date (expected ## YYYY-MM-DD)' });
        cur = null;
        continue;
      }
      if (/^#\s/.test(t)) { cur = null; continue; } // title
      if (/^(```|~~~)[\w-]*$/.test(t)) { cur = null; continue; } // code fences around pasted blocks

      const hdr = t.startsWith('**') ? parseHeader(t, myName) : null;
      if (hdr) {
        hdr.date = curDate;
        hdr._line = i + 1;
        hdr._lines = [];
        messages.push(hdr);
        cur = last = hdr;
        started = true;
        blankSinceLast = false;
        continue;
      }

      if (t === '') { if (cur) blankSinceLast = true; cur = null; continue; }

      if (!cur) {
        if (started && last && line.startsWith('>') && blankSinceLast) {
          // ">" text after a blank line inside a message: rejoin it
          last._lines.push('');
          last._lines.push(line.replace(/^> ?/, ''));
          cur = last;
          warnings.push({ line: i + 1, text: line, msg: 'Blank line inside a message (use a lone ">" for blank lines)' });
          continue;
        }
        if (started) warnings.push({ line: i + 1, text: line, msg: 'Text outside any message (ignored)' });
        continue;
      }

      // ">>" lines are an earlier version of an edited message (after a "Before edit:" line)
      if (line.startsWith('>>') && cur._hist) { cur._hist.lines.push(line.replace(/^>> ?/, '')); continue; }
      // "|" lines are a comment's words (after a "Comment:" line)
      if (line.startsWith('|') && cur._com) { cur._com.lines.push(line.replace(/^\| ?/, '')); continue; }
      // "~" lines are the transcript (or description) of the attachment above (after a "Transcript:" / "Description:" line)
      if (line.startsWith('~') && cur._tr) { cur._tr.lines.push(line.replace(/^~ ?/, '')); continue; }
      if (line.startsWith('>')) { cur._lines.push(line.replace(/^> ?/, '')); continue; }

      if ((m = META_RE.exec(t))) {
        const key = m[1].toLowerCase();
        const val = m[2].trim();
        cur._com = null;
        if (key.startsWith('reply') || key.startsWith('in reply')) cur._reply = parseReply(val), cur._replyRawText = val;
        else if (key.startsWith('reaction') || key.startsWith('tapback')) cur.reactions.push(...parseReactions(val, cur));
        else if (key.startsWith('attachment')) cur.attachments.push(parseAttachment(val));
        else if (key === 'effect') cur.effect = val;
        else if (key === 'status') cur.status = val;
        else if (key === 'scheduled') cur.scheduledFor = val;
        else if (key === 'edited') cur.editedAt = val;
        else if (key === 'note' || key === 'notes') cur.note = cur.note ? cur.note + ' ' + val : val;
        else if (key === 'comment') { cur._com = parseCommentHead(val); cur.comments.push(cur._com); cur._hist = null; cur._tr = null; continue; }
        else if (key === 'summary') {
          const h = parseTranscriptHead(val);
          cur.summary = { source: h.source === 'none' ? 'unknown' : h.source, edited: h.edited, text: '', lines: [] };
          cur._tr = cur.summary;
          cur._hist = null;
          continue;
        }
        else if (key === 'before edit') { cur._hist = { when: val, lines: [] }; cur.history.push(cur._hist); cur._tr = null; continue; }
        else if (key === 'transcript') {
          const att = cur.attachments[cur.attachments.length - 1];
          if (!att) { warnings.push({ line: i + 1, text: line, msg: 'Transcript: with no attachment before it (ignored)' }); cur._tr = null; continue; }
          att.transcript = parseTranscriptHead(val);
          cur._tr = att.transcript;
          cur._hist = null;
          continue;
        }
        else if (key === 'description') {
          // 2.10: what a picture shows, in words: "Description: qwen3.5-9b (local) | Claude | … [· edited]", then "~" lines
          const att = cur.attachments[cur.attachments.length - 1];
          if (!att) { warnings.push({ line: i + 1, text: line, msg: 'Description: with no attachment before it (ignored)' }); cur._tr = null; continue; }
          const h = parseTranscriptHead(val);
          att.description = { source: h.source === 'none' ? 'unknown' : h.source, edited: h.edited, text: '', lines: [] };
          cur._tr = att.description;
          cur._hist = null;
          continue;
        }
        cur._hist = null;
        cur._tr = null;
        continue;
      }

      // Lenient: text line missing its ">"
      cur._lines.push(line);
      warnings.push({ line: i + 1, text: line, msg: 'Message text without ">" (kept as text)' });
    }

    // finalise text, resolve replies
    const byId = new Map();
    for (const msg of messages) {
      msg.text = (msg._lines || []).join('\n').replace(/\s+$/, '');
      delete msg._lines;
      msg.history = msg.history.map((h) => ({ when: h.when || '', text: (h.lines || []).join('\n').replace(/\s+$/, '') }));
      delete msg._hist;
      msg.comments = msg.comments.map((c) => ({ by: c.by, at: c.at, text: [c.inline].concat(c.lines).filter((l, k) => k || l).join('\n').replace(/\s+$/, ''), ...(c.on ? { on: c.on } : {}) })).filter((c) => c.text.trim());
      delete msg._com;
      if (msg.summary) {
        msg.summary.text = msg.summary.lines.join('\n').replace(/\s+$/, '');
        delete msg.summary.lines;
        if (!msg.summary.text) msg.summary = null;
      }
      for (const a of msg.attachments) {
        if (a.description) {
          a.description.text = (a.description.lines || []).join('\n').replace(/\s+$/, '');
          delete a.description.lines;
          if (!a.description.text) delete a.description;
        }
        if (!a.transcript) continue;
        a.transcript.text = (a.transcript.lines || []).join('\n').replace(/\s+$/, '');
        delete a.transcript.lines;
        if (!a.transcript.text && a.transcript.source !== 'none') delete a.transcript;
      }
      delete msg._tr;
      if (msg.id != null) {
        if (byId.has(msg.id)) { warnings.push({ line: msg._line, text: '#' + msg.id, msg: 'Duplicate id #' + msg.id }); }
        else byId.set(msg.id, msg);
      }
    }
    messages.forEach((msg, idx) => {
      if (!msg._reply) return;
      const r = msg._reply;
      let target = null;
      if (r.id != null && byId.has(r.id)) target = byId.get(r.id);
      if (!target && r.snippet) target = findBySnippet(messages, idx, r.snippet);
      if (target && target !== msg) msg.replyTo = target.uid;
      else { msg.replyRaw = msg._replyRawText; warnings.push({ line: msg._line, text: msg._replyRawText, msg: 'Reply target not found' }); }
      delete msg._reply; delete msg._replyRawText;
    });
    messages.forEach((m) => { delete m._line; });
    for (const g of notes) {
      g.desc = noteText(g._lines); delete g._lines;
      for (const e of g.entries) { e.text = noteText(e._lines); delete e._lines; }
    }

    // 2.18: pinning became "online only" (a file from before says pinned)
    if ('pinned' in meta) {
      if (!('online_only' in meta)) meta.online_only = String(meta.pinned).trim().toLowerCase() === 'true';
      delete meta.pinned;
      const k = extraKeys.indexOf('pinned');
      if (k >= 0) extraKeys.splice(k, 1);
    }
    return { meta, extraKeys, messages, warnings, hasFrontMatter, notes };
  }

  /** "the owner · 2026-12-22 14:05" (the time and date optional; words after them count as the comment's first line). */
  function parseCommentHead(val) {
    const parts = val.split(/\s+·\s+/);
    const c = { by: (parts.shift() || '').trim() || 'Me', at: '', inline: '', lines: [] };
    if (parts.length && /^\d{4}-\d\d-\d\d(?: \d\d:\d\d)?$/.test(parts[0].trim())) c.at = parts.shift().trim();
    c.inline = parts.join(' · ').trim();
    c.on = parseAbout(c.inline); if (c.on) c.inline = '';
    return c;
  }
  /*
   * What a comment is about, when that isn't simply the message it's under (2.84), after its date:
   *   on "these words"                                                  some words of this message
   *   on 2027-01-02 21:15 Jane, starting "Did you find…"; this message  several messages (the comment is under the last)
   *   on "the last words" in 2027-01-02 21:15 Jane; "and these"         words in several
   * → [{ q (words, or how it starts), part (only those words), here (this message) | date, time, by }], or null if it isn't that.
   */
  const ABOUT_WHO = '(\\d{4}-\\d\\d-\\d\\d|undated)(?: ~?(\\d\\d:\\d\\d))? ([^;",]+?)';
  const ABOUT_RES = [/^this message$/, /^"([^"]+)"$/, new RegExp('^"([^"]+)" in ' + ABOUT_WHO + '$'), new RegExp('^' + ABOUT_WHO + '(?:, starting "([^"]*)")?$')];
  function parseAbout(s) {
    if (!/^on /.test(s || '')) return null;
    const items = s.slice(3).match(/(?:"[^"]*"|[^;"])+/g) || [], out = [];
    for (const it of items.map((x) => x.trim())) {
      let m; const where = (k) => ({ date: m[k] === 'undated' ? '' : m[k], time: m[k + 1] || '', by: m[k + 2].trim() });
      if (ABOUT_RES[0].test(it)) out.push({ here: true });
      else if ((m = ABOUT_RES[1].exec(it))) out.push({ here: true, q: m[1], part: true });
      else if ((m = ABOUT_RES[2].exec(it))) out.push({ ...where(2), q: m[1], part: true });
      else if ((m = ABOUT_RES[3].exec(it))) out.push({ ...where(1), q: m[4] || '' });
      else return null;
    }
    return out.length ? out : null;
  }
  const aboutWords = (s) => String(s || '').replace(/\s+/g, ' ').trim().replace(/"/g, '”');
  function formatAbout(on) {
    const who = (x) => (x.date || 'undated') + (x.time ? ' ' + x.time : '') + ' ' + String(x.by || '').replace(/[;",·]/g, ' ').replace(/\s+/g, ' ').trim();
    return !on || !on.length ? '' : 'on ' + on.map((x) => (x.part ? '"' + aboutWords(x.q) + '"' + (x.here ? '' : ' in ' + who(x)) : x.here ? 'this message' : who(x) + (x.q ? ', starting "' + aboutWords(x.q) + '"' : ''))).join('; ');
  }
  const aboutNorm = (s) => String(s || '').replace(/<a?:(\w+):\d+>/g, ':$1:').replace(/[\u2018\u2019]/g, "'").replace(/[\u201c\u201d]/g, '"').replace(/…$/, '').replace(/\s+/g, ' ').trim().toLowerCase();
  /** Where each thing a comment on message i is about is now: [{ i (-1: gone), q, part }]. textOf(m): its words without formatting. */
  function findAbout(messages, i, on, textOf) {
    const used = new Set();
    return (on || []).map((x) => {
      if (x.here) return { i, q: x.q || '', part: !!x.part };
      const want = aboutNorm(x.q), fits = (m, j) => m.sender !== undefined && (m.date || '') === x.date && (m.time || '') === x.time && (m.sender === 'Me') === (x.by === 'Me') && (x.part || !used.has(j));
      let at = -1, spare = -1;      // the nearest one before it with those words; if they've been edited since, the nearest at that time
      const look = (j) => { const m = messages[j]; if (!fits(m, j)) return false; if (spare < 0) spare = j; const t = aboutNorm(textOf ? textOf(m) : m.text); if (!want || (x.part ? t.includes(want) : t.startsWith(want))) { at = j; return true; } return false; };
      for (let j = i - 1; j >= 0 && !(messages[j].date && x.date && messages[j].date < x.date); j--) if (look(j)) break;
      if (at < 0) for (let j = i + 1; j < messages.length && !(messages[j].date && x.date && messages[j].date > x.date); j++) if (look(j)) break;
      if (at < 0) at = spare;
      if (at >= 0 && !x.part) used.add(at);
      return { i: at, q: x.q || '', part: !!x.part };
    });
  }

  function findBySnippet(messages, beforeIdx, snippet) {
    const s = normText(snippet);
    if (!s) return null;
    for (let j = beforeIdx - 1; j >= 0; j--) {
      const t = normText(messages[j].text);
      if (t && (t.startsWith(s) || t.includes(s) || s.startsWith(t))) return messages[j];
    }
    for (let j = beforeIdx + 1; j < messages.length; j++) {
      const t = normText(messages[j].text);
      if (t && (t.startsWith(s) || t.includes(s))) return messages[j];
    }
    return null;
  }

  /* ---------------------------------------------------------- helpers */

  function convType(meta) {
    return String(meta.type || '').toLowerCase() === 'group' ? 'group' : 'contact';
  }

  function defaultService(meta) {
    return canonPlatform(meta.default_service) || 'iMessage';
  }

  /** The header tag for a platform: Apple services are bare ("SMS"), everything else is "via Name". */
  function platformTag(name) {
    return isApple(name) ? name : 'via ' + name;
  }

  /** Label used for the other person in a 1:1 file ("**Jane**"). */
  function contactLabel(meta) {
    return (meta.first_name || meta.nickname || meta.surname || '').trim() || 'Them';
  }

  function participants(meta) {
    return String(meta.participants || '').split(/\s*,\s*/).map((s) => s.trim()).filter(Boolean);
  }

  function displayName(meta, fallback) {
    if (convType(meta) === 'group') {
      return (meta.name || '').trim() || participants(meta).join(', ') || fallback || 'Group';
    }
    const full = [meta.first_name, meta.surname].map((s) => (s || '').trim()).filter(Boolean).join(' ');
    return full || (meta.nickname || '').trim() || (meta.phone || '').trim() || fallback || 'Unnamed';
  }

  function snippetOf(msg, max) {
    max = max || 60;
    let t = (msg.text || '').split('\n').find((l) => l.trim()) || '';
    if (!t && msg.attachments.length) t = '[' + msg.attachments[0].kind + ']';
    t = t.replace(/"/g, "'").trim();
    return t.length > max ? t.slice(0, max - 1).trimEnd() + '…' : t;
  }

  /** Stable sort by date (unknown first); order within a day is preserved. */
  function sortByDate(messages) {
    return messages
      .map((m, i) => [m, i])
      .sort((a, b) => {
        const da = a[0].date || '', db = b[0].date || '';
        return da < db ? -1 : da > db ? 1 : a[1] - b[1];
      })
      .map((p) => p[0]);
  }

  /** Give ids to every message that something replies to; drop unused ids. */
  function assignIds(messages) {
    const targets = new Set(messages.filter((m) => m.replyTo != null).map((m) => m.replyTo));
    let max = 0;
    for (const m of messages) if (targets.has(m.uid) && m.id != null) max = Math.max(max, m.id);
    for (const m of messages) if (m.replyRaw) { const r = /#(\d+)/.exec(m.replyRaw); if (r) max = Math.max(max, +r[1]); }
    const used = new Set();
    for (const m of messages) {
      if (!targets.has(m.uid)) { m.id = null; continue; }
      if (m.id != null && !used.has(m.id)) { used.add(m.id); continue; }
      m.id = null;
    }
    for (const m of messages) {
      if (targets.has(m.uid) && m.id == null) { m.id = ++max; used.add(m.id); }
    }
  }

  /* ---------------------------------------------------------- serialize */

  /** Someone I know online only (2.18): extra care with every message, and a reply is due within a time I set. */
  function onlineOnly(meta) { return !!meta && (meta.online_only === true || String(meta.online_only).trim().toLowerCase() === 'true'); }
  /**
   * 2.61: what used to be part of that, each on its own: close (at the top of the list) and a response time (the outline that goes
   * from green to red, and its reminders). Someone online only has both unless their details say false; anyone else only if they say true.
   */
  const ownMark = (meta, k) => { const v = String(meta && meta[k] != null ? meta[k] : '').trim().toLowerCase(); return v === 'true' ? true : v === 'false' ? false : null; };
  function isClose(meta) { const v = ownMark(meta, 'close'); return v === null ? onlineOnly(meta) : v; }
  function responseTime(meta) { const v = ownMark(meta, 'response_time'); return v === null ? onlineOnly(meta) : v; }
  /** k: close | response_time. Written only where it isn't what online only (as it is now) brings by itself. */
  function setMark(meta, k, on) { if (!!on === onlineOnly(meta)) delete meta[k]; else meta[k] = !!on; }
  /** "24h", "2 days", "90m", "36" (hours) → hours (24 if it says nothing). */
  function replyWithin(meta) {
    const x = /^(\d+(?:\.\d+)?)\s*(m|min|minutes?|h|hrs?|hours?|d|days?)?$/i.exec(String((meta && meta.reply_within) || '').trim());
    if (!x || !(+x[1] > 0)) return 24;
    const u = (x[2] || 'h')[0].toLowerCase();
    return +x[1] * (u === 'm' ? 1 / 60 : u === 'd' ? 24 : 1);
  }
  /**
   * What time it is for them (2.46; `time_zone` in their details, e.g. Europe/Stockholm): { hm, off: minutes ahead of here, day: -1, 0 or 1
   * from today }. null when it isn't known, or is the same as here.
   */
  function theirTime(meta, at) {
    const z = String((meta && meta.time_zone) || '').trim(), n = at || new Date(), pad = (x) => String(x).padStart(2, '0'); let p;
    if (!z) return null;
    try { p = new Intl.DateTimeFormat('en-US', { timeZone: z, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric' }).formatToParts(n); } catch (_) { return null; }
    const g = (k) => +(p.find((x) => x.type === k) || {}).value, day = Date.UTC(g('year'), g('month') - 1, g('day')), today = Date.UTC(n.getFullYear(), n.getMonth(), n.getDate()), h = g('hour') % 24;
    const off = Math.round((day - today) / 60000) + (h - n.getHours()) * 60 + g('minute') - n.getMinutes();
    return off ? { hm: pad(h) + ':' + pad(g('minute')), off, day: Math.round((day - today) / 86400000) } : null;
  }
  /** "11 h behind", "1.5 h ahead" */
  function offWords(off) { const h = Math.abs(off) / 60; return (h % 1 ? String(Math.round(h * 100) / 100) : h) + ' h ' + (off > 0 ? 'ahead' : 'behind'); }
  /** What they read messages on (2.26): 'iPhone', 'Android' or 'Windows'; '' if it doesn't say. */
  function viewsOn(meta) {
    const s = String((meta && meta.views_on) || '').trim();
    return /^(iphone|ipad|ios|ipados|mac(book|os)?|apple)\b/i.test(s) ? 'iPhone' : /^(android|google|pixel|samsung)\b/i.test(s) ? 'Android' : /^(windows|pc)\b/i.test(s) ? 'Windows' : '';
  }
  /** Before sending to them: the wait, in seconds per word (2.20.5). 0 = none; 0.2 if it says nothing. */
  function sendWait(meta) {
    const s = String(meta && meta.send_wait != null ? meta.send_wait : '').trim();
    return /^\d+(\.\d+)?$/.test(s) ? Math.min(5, +s) : 0.2;
  }

  function fmValue(key, v) {
    if (v === true) return key + ': true';
    if (v === false) return key + ': false';
    const s = v == null ? '' : String(v);
    if (s.includes('\n')) return key + ': |\n' + s.split('\n').map((l) => '  ' + l).join('\n');
    return s === '' ? key + ':' : key + ': ' + s;
  }

  function legend(meta, opts) {
    const me = opts.myName ? '**Me** (' + opts.myName + ')' : '**Me** (the owner of these messages)';
    const def = defaultService(meta);
    let who;
    if (convType(meta) === 'group') {
      const ps = participants(meta);
      who = 'Group chat' + (meta.name ? ' "' + meta.name + '"' : '') + ' between ' + me + (ps.length ? ', ' + ps.map((p) => '**' + p + '**').join(', ') : '') + '.';
    } else {
      who = 'Messages between ' + me + ' and **' + contactLabel(meta) + '**.';
    }
    return '*' + who + ' Oldest first, grouped under `## YYYY-MM-DD` day headings. ' +
      'Each message starts with `**Sender** HH:MM` (24-hour; `~` = approximate; no time = not recorded) and its text follows on lines starting with `>`. ' +
      'Tags after the time: where it was sent when that isn\'t ' + def + ' (' + SERVICES.filter((x) => x !== def).join(' / ') + ', or `via <app>` for other apps, e.g. `via WhatsApp`, `via Discord`), `#n` = id that replies point to, ' +
      '`AI` = transcribed from a screenshot by AI (may contain small errors, e.g. emoji or line breaks), `edited`, `unsent` (taken back; its text is kept if it was saved before), `scheduled` (scheduled and not sent yet; with `deleted`, deleted before it was ever sent), `deleted` (deleted after it was saved; kept here), `not delivered`. ' +
      '`Reply to:`, `Attachment:`, `Reactions:`, `Effect:`, `Scheduled:` (when it was scheduled to be sent), `Status:` and `Note:` lines belong to the message they appear in; `Before edit:` followed by `>>` lines is an earlier version of an edited message; `Transcript:` followed by `~` lines is what is said in the voice message or audio above it (`[ ]` = tone and sounds, `{ }` = um, uh…); `Description:` followed by `~` lines is what the picture above it shows (written by the named model, Claude, or the owner if `edited`). ' +
      (opts.hasEditedAt ? '`Edited:` is when an edited message got the text it has now, and the time after `Before edit:` when that version was written. ' : '') +
      (opts.hasNotes ? 'Before the messages, each `## Notes: <group>` section holds notes written by Me about ' + (convType(meta) === 'group' ? 'this group' : 'this person') + ' (context, not messages): every `###` heading starts one note, with its date (and time) first when it has one. ' : '') +
      (opts.hasComments ? '`Comment:` followed by `|` lines is a comment on that message by Me or Claude, for thinking and context: it was **never sent**. After its date, `on "…"` says which words of the message it\'s about, or which earlier messages as well. ' : '') +
      (opts.hasSummary ? '`Summary:` followed by `~` lines under a call says what was talked about; a recording or transcript of it is its attachment. ' : '') +
      'Full format rules: README.md in the Data folder.*';
  }

  function messageBlock(m, ctx) {
    const out = [];
    let h = '**' + m.sender + '**';
    if (m.time) h += ' ' + (m.approx ? '~' : '') + m.time;
    const tags = [];
    if (m.service && !samePlatform(m.service, ctx.defService) && m.sender !== 'System') tags.push(platformTag(m.service));
    if (m.id != null) tags.push('#' + m.id);
    if (m.ai) tags.push('AI');
    if (m.edited) tags.push('edited');
    if (m.unsent) tags.push('unsent');
    if (m.scheduled) tags.push('scheduled');
    if (m.deleted) tags.push('deleted');
    if (m.failed) tags.push('not delivered');
    for (const t of m.tags || []) tags.push(t);
    if (tags.length) h += ' · ' + tags.join(' · ');
    out.push(h);
    if (m.replyTo != null && ctx.byUid.has(m.replyTo)) {
      const t = ctx.byUid.get(m.replyTo);
      out.push('Reply to: ' + (t.id != null ? '#' + t.id + ' · ' : '') + '"' + snippetOf(t) + '"');
    } else if (m.replyRaw) {
      out.push('Reply to: ' + m.replyRaw);
    }
    for (const a of m.attachments || []) {
      const parts = [a.kind || 'attachment'];
      if (a.desc) parts.push(a.desc);
      if (a.from) parts.push('from: ' + a.from);
      if (a.file) parts.push('file: ' + a.file);
      out.push('Attachment: ' + parts.join(' · '));
      const tr = a.transcript;
      if (tr && tr.source === 'none') out.push('Transcript: none' + (tr.reason ? ' · ' + tr.reason : ''));
      else if (tr && String(tr.text || '').trim()) {
        out.push('Transcript: ' + ([tr.source || 'unknown'].concat(tr.edited ? ['edited'] : [])).join(' · '));
        for (const l of String(tr.text).replace(/\s+$/, '').split('\n')) out.push(l === '' ? '~' : '~ ' + l);
      }
      const ds = a.description;
      if (ds && String(ds.text || '').trim()) {
        out.push('Description: ' + ([ds.source || 'unknown'].concat(ds.edited ? ['edited'] : [])).join(' · '));
        for (const l of String(ds.text).replace(/\s+$/, '').split('\n')) out.push(l === '' ? '~' : '~ ' + l);
      }
    }
    if (m.text !== '') for (const l of m.text.split('\n')) out.push(l === '' ? '>' : '> ' + l);
    if (m.summary && String(m.summary.text || '').trim()) {
      out.push('Summary: ' + ([m.summary.source || 'unknown'].concat(m.summary.edited ? ['edited'] : [])).join(' · '));
      for (const l of String(m.summary.text).replace(/\s+$/, '').split('\n')) out.push(l === '' ? '~' : '~ ' + l);
    }
    if (m.editedAt && (m.edited || (m.history || []).length)) out.push('Edited: ' + m.editedAt);
    for (const h of m.history || []) {
      out.push('Before edit:' + (h.when ? ' ' + h.when : ''));
      for (const l of String(h.text || '').split('\n')) out.push(l === '' ? '>>' : '>> ' + l);
    }
    if (m.effect) out.push('Effect: ' + m.effect);
    if (m.reactions && m.reactions.length) out.push('Reactions: ' + m.reactions.map((r) => (r.emoji + ' ' + (r.by || '')).trim()).join(' · '));
    if (m.scheduledFor) out.push('Scheduled: ' + m.scheduledFor);
    if (m.status) out.push('Status: ' + m.status);
    if (m.note) out.push('Note: ' + m.note.replace(/\n/g, ' '));
    for (const c of m.comments || []) {
      if (!String(c.text || '').trim()) continue;
      out.push('Comment: ' + [String(c.by || 'Me').replace(/\s*·\s*/g, ' ')].concat(c.at ? [c.at] : [], c.on && c.on.length ? [formatAbout(c.on)] : []).join(' · '));
      for (const l of String(c.text).replace(/\s+$/, '').split('\n')) out.push(l === '' ? '|' : '| ' + l);
    }
    for (const [k, v] of m.extra || []) out.push(k + ': ' + v);
    return out.join('\n');
  }

  function dayHeading(date) {
    return date ? '## ' + date + ' (' + weekday(date) + ')' : '## Unknown date';
  }

  function blocks(messages, ctx) {
    const out = [];
    let curDate;
    for (const m of messages) {
      if (m.date !== curDate) {
        curDate = m.date;
        out.push(dayHeading(curDate));
        out.push('');
      }
      out.push(messageBlock(m, ctx));
      out.push('');
    }
    return out;
  }

  /**
   * conv: { meta, extraKeys, messages }   opts: { myName }
   * Mutates conv.messages order (date sort) and ids (assignIds).
   */
  function serialize(conv, opts) {
    opts = opts || {};
    const meta = Object.assign({}, conv.meta);
    meta.format = FORMAT_ID;
    meta.type = convType(meta);
    const keys = meta.type === 'group' ? GROUP_KEYS : CONTACT_KEYS;
    const lines = ['---'];
    for (const k of keys) {
      let v = meta[k];
      if (k === 'online_only') v = onlineOnly(meta);
      if ((k === 'close' || k === 'response_time' || k === 'reply_within' || k === 'send_wait' || k === 'views_on' || k === 'time_zone' || k === 'added_from' || k === 'enough_details' || k === 'created' || k === 'owner' || k === 'admins' || k === 'member_log' || k === 'photo_preset') && (v == null || String(v).trim() === '')) continue;   // only when it's been set
      if (k === 'default_service') v = defaultService(meta);
      lines.push(fmValue(k, v == null ? '' : v));
    }
    for (const k of conv.extraKeys || []) if (!keys.includes(k) && meta[k] != null) lines.push(fmValue(k, meta[k]));
    lines.push('---', '');

    let title = '# ' + displayName(meta, opts.fallbackName);
    if (meta.type !== 'group' && meta.nickname && meta.nickname !== displayName(meta)) title += ' ("' + meta.nickname + '")';
    const notes = conv.notes || [];
    lines.push(title, '', legend(meta, Object.assign({}, opts, { hasNotes: notes.length > 0, hasEditedAt: conv.messages.some((m) => m.editedAt), hasComments: conv.messages.some((m) => m.comments && m.comments.length), hasSummary: conv.messages.some((m) => m.summary) })), '');
    lines.push(...notesBlocks(notes));

    conv.messages = sortByDate(conv.messages);
    assignIds(conv.messages);
    const ctx = { defService: defaultService(meta), byUid: new Map(conv.messages.map((m) => [m.uid, m])) };
    lines.push(...blocks(conv.messages, ctx));
    while (lines.length && lines[lines.length - 1] === '') lines.pop();
    return lines.join('\n') + '\n';
  }

  /** Text for a selection of messages (for copying into a Claude chat). */
  function serializeSelection(conv, msgs, opts) {
    const meta = conv.meta || {};
    const byUid = new Map(conv.messages.map((m) => [m.uid, m]));
    const ctx = { defService: defaultService(meta), byUid };
    const def = defaultService(meta);
    const head = '# ' + displayName(meta, opts && opts.fallbackName) + ' — ' + msgs.length + ' message' + (msgs.length === 1 ? '' : 's') +
      (def !== 'iMessage' ? ' (sent via ' + def + ' unless tagged otherwise)' : '');
    return [head, '', ...blocks(msgs, ctx)].join('\n').trim() + '\n';
  }

  /**
   * Accounts on other platforms, one per line in the `accounts:` key: "Discord: alice_99 · 123456789012345678".
   * Returns [{ platform, handle, id }].
   */
  function accounts(meta) {
    return String((meta && meta.accounts) || '').split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
      const m = /^([^:]+):\s*(.*)$/.exec(l);
      if (!m) return { platform: 'Other', handle: l, id: '' };
      const parts = m[2].split(/(?:^|\s+)·\s+/);   // (^: only an id, "Discord:  · 1234")
      return { platform: canonPlatform(m[1].trim()) || m[1].trim(), handle: (parts[0] || '').trim(), id: (parts[1] || '').trim() };
    });
  }
  function accountsText(list) {
    return list.filter((a) => a && (a.handle || a.id)).map((a) => a.platform + ': ' + (a.handle || '') + (a.id ? ' · ' + a.id : '')).join('\n');
  }
  /** Every profile picture kept for a person (newest last); `photo:` is the one in use (or, with `photo_preset:`, a part of one: presets.js). */
  function photoList(meta) {
    const list = String((meta && meta.photos) || '').split('\n').map((l) => l.trim()).filter(Boolean);
    if (meta && meta.photo && !list.includes(meta.photo) && !/\/Presets\/p[0-9a-z]+-\d+\.jpg$/.test(meta.photo)) list.unshift(meta.photo);
    return list;
  }

  function emptyConversation(type, fields) {
    const meta = { format: FORMAT_ID, type: type === 'group' ? 'group' : 'contact', default_service: 'iMessage', online_only: false };
    Object.assign(meta, fields || {});
    return { meta, extraKeys: [], messages: [], warnings: [], notes: [] };
  }

  return {
    parseAbout, formatAbout, findAbout,
    FORMAT_ID, SERVICES, PLATFORMS, ATTACHMENT_KINDS, WEEKDAYS,
    canonPlatform, knownPlatform, sanitizePlatformName, isApple, samePlatform, platformTag,
    parse, serialize, serializeSelection, messageBlock, emptyConversation,
    newNoteGroup, newNote, parseNoteHead, noteHeading, notesBlocks, cleanNoteName,
    newMessage, nextUid, senderKey, ownName, canonService, canonEmoji, normText,
    contactLabel, displayName, participants, convType, defaultService, snippetOf, accounts, accountsText, photoList, onlineOnly, isClose, responseTime, setMark, replyWithin, sendWait, viewsOn, theirTime, offWords,
    sortByDate, assignIds, weekday, isValidDate, parseDateHeading
  };
});
