'use strict';
/*
 * Formatting that works everywhere (2.13). Quick message and the Draft panel write one formatting, Messages
 * markdown, and this turns it into what each app understands when it's sent:
 *
 *   Messages markdown = Discord's markdown (**bold**, *italic*, __underline__, ~~strike~~, ||spoiler||, `code`,
 *   ```blocks```, # headings, -# small text, > quotes, - lists, [links](https://…), <:emoji:id>), plus
 *   iMessage's text effects as {big}…{/big} (big, small, shake, nod, explode, ripple, bloom, jitter) and
 *   Discord stickers as <s:name:id>.
 *
 *   Discord    the markdown itself (effects become plain text; stickers go as stickers)
 *   iMessage   runs of text, each bold/italic/underline/strikethrough or one effect (sent through the add-on)
 *   Instagram  *bold*, _italic_, ~strike~ (one at a time)
 *   anything else (SMS, MMS, RCS, the OpenBubbles window): plain text
 *
 * Pure: tested in Node (App/dev/test-markup.js).
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.Markup = api;
})(typeof self !== 'undefined' ? self : this, function () {
  const EFFECTS = ['big', 'small', 'shake', 'nod', 'explode', 'ripple', 'bloom', 'jitter'];

  /* ------------------------------------------------------------ what each app can show */
  const ALL = ['bold', 'italic', 'underline', 'strike', 'spoiler', 'code', 'codeblock', 'heading', 'subtext', 'quote', 'list', 'link', 'emoji', 'sticker', 'effect'];
  const CAPS = {
    Discord: ['bold', 'italic', 'underline', 'strike', 'spoiler', 'code', 'codeblock', 'heading', 'subtext', 'quote', 'list', 'link', 'emoji', 'sticker'],
    iMessage: ['bold', 'italic', 'underline', 'strike', 'effect'],
    Instagram: ['bold', 'italic', 'strike'],
    WhatsApp: ['bold', 'italic', 'strike', 'code', 'codeblock', 'quote', 'list']
  };
  /** Apps with no formatting at all: they get plain text, and don't narrow what the others can do. */
  const PLAIN = new Set(['SMS', 'MMS', 'RCS']);
  /** Apps whose formatting is typed as characters (so the editor can show them, when writing for that app alone). */
  const TYPED = new Set(['Discord']);
  /** What every app Messages can send to (or soon will) shows: the "All apps" set. */
  const EVERYWHERE = ['iMessage', 'Discord', 'Instagram'];

  function capsOf(app) { return PLAIN.has(app) ? [] : (CAPS[app] || []); }
  /** What all of these apps show (texting apps aside). [] if they're all texting apps. */
  function capsFor(apps) {
    const rich = (apps || []).filter((a) => !PLAIN.has(a));
    if (!rich.length) return [];
    return ALL.filter((f) => rich.every((a) => capsOf(a).includes(f)));
  }
  const capsEverywhere = () => capsFor(EVERYWHERE);

  /* ------------------------------------------------------------ parsing */
  const URL_AT = /^https?:\/\/[^\s<]+[^\s<.,:;"')\]!?*_~|]/;
  const FX_RE = new RegExp('^\\{(' + EFFECTS.join('|') + ')\\}([\\s\\S]*?)\\{/\\1\\}');

  /** Inline formatting → nodes: { t: 'text', s } | { t: 'b'|'i'|'u'|'s'|'sp', c } | { t: 'fx', k, c } | { t: 'code', s } | { t: 'link', url, c } | { t: 'emoji', name, id, a } | { t: 'sticker', name, id } | { t: 'url', s } */
  function inline(s, depth) {
    depth = depth || 0;
    const out = [];
    let buf = '', i = 0;
    const flush = () => { if (buf) { out.push({ t: 'text', s: buf }); buf = ''; } };
    const wrap = (t, inner, extra) => { flush(); out.push(Object.assign({ t, c: depth > 12 ? [{ t: 'text', s: inner }] : inline(inner, depth + 1) }, extra || {})); };
    while (i < s.length) {
      const c = s[i];
      const rest = s.slice(i);
      const prev = i ? s[i - 1] : ' ';
      let m;
      if (c === '\\' && i + 1 < s.length && /[^A-Za-z0-9\s]/.test(s[i + 1])) { buf += s[i + 1]; i += 2; continue; }
      if (c === 'h' && !/\w/.test(prev) && (m = URL_AT.exec(rest))) { flush(); out.push({ t: 'url', s: m[0] }); i += m[0].length; continue; }
      if (c === '<' && (m = /^<(a?):(\w{2,32}):(\d{15,25})>/.exec(rest))) { flush(); out.push({ t: 'emoji', a: !!m[1], name: m[2], id: m[3] }); i += m[0].length; continue; }
      if (c === '<' && (m = /^<s:([^:>\n]{1,40}):(\d{15,25})>/.exec(rest))) { flush(); out.push({ t: 'sticker', name: m[1], id: m[2] }); i += m[0].length; continue; }
      if (c === '<' && (m = /^<(https?:\/\/[^\s>]+)>/.exec(rest))) { flush(); out.push({ t: 'url', s: m[1] }); i += m[0].length; continue; }
      if (c === '{' && (m = FX_RE.exec(rest))) { wrap('fx', m[2], { k: m[1] }); i += m[0].length; continue; }
      if (c === '`' && (m = /^(`+)([\s\S]*?[^`])\1(?!`)/.exec(rest))) {
        flush();
        let code = m[2];
        if (m[1].length > 1 && /^ [\s\S]* $/.test(code)) code = code.slice(1, -1);
        out.push({ t: 'code', s: code });
        i += m[0].length; continue;
      }
      if (c === '[' && (m = /^\[([^\[\]\n]+)\]\(\s*<?(https?:\/\/[^\s)<>]+)>?\s*\)/.exec(rest))) { wrap('link', m[1], { url: m[2] }); i += m[0].length; continue; }
      if (c === '|' && (m = /^\|\|([\s\S]+?)\|\|/.exec(rest))) { wrap('sp', m[1]); i += m[0].length; continue; }
      if (c === '*') {
        if ((m = /^\*\*\*(?=\S)([\s\S]*?\S)\*\*\*(?!\*)/.exec(rest))) { flush(); out.push({ t: 'b', c: [{ t: 'i', c: inline(m[1], depth + 1) }] }); i += m[0].length; continue; }
        if ((m = /^\*\*([\s\S]+?)\*\*(?!\*)/.exec(rest)) && m[1].trim()) { wrap('b', m[1]); i += m[0].length; continue; }
        if ((m = /^\*(?=\S)((?:\*\*|\\[\s\S]|[^\\*])+?)\*(?!\*)/.exec(rest)) && !/\s$/.test(m[1])) { wrap('i', m[1]); i += m[0].length; continue; }
      }
      if (c === '_') {
        if ((m = /^___(?=\S)([\s\S]*?\S)___(?!_)/.exec(rest))) { flush(); out.push({ t: 'u', c: [{ t: 'i', c: inline(m[1], depth + 1) }] }); i += m[0].length; continue; }
        if ((m = /^__([\s\S]+?)__(?!_)/.exec(rest)) && m[1].trim()) { wrap('u', m[1]); i += m[0].length; continue; }
        if (!/[A-Za-z0-9]/.test(prev) && (m = /^_((?:__|\\[\s\S]|[^\\_])+?)_(?![A-Za-z0-9_])/.exec(rest)) && m[1].trim()) { wrap('i', m[1]); i += m[0].length; continue; }
      }
      if (c === '~' && (m = /^~~([\s\S]+?)~~(?!~)/.exec(rest)) && m[1].trim()) { wrap('s', m[1]); i += m[0].length; continue; }
      buf += c; i++;
    }
    flush();
    return out;
  }

  const LIST_RE = /^( *)([-*]|\d{1,9}\.) +(\S.*)$/;
  /** Lines → blocks: { t: 'p'|'h'|'sub'|'quote'|'li'|'code'|'blank', level, ordered, n, indent, lang, text, c } */
  function blocks(md) {
    const lines = String(md || '').replace(/\r/g, '').split('\n');
    const out = [];
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      let m;
      if ((m = /^```(\w*)\s*$/.exec(line))) {
        const code = [];
        let j = i + 1;
        while (j < lines.length && !/^```\s*$/.test(lines[j])) code.push(lines[j++]);
        if (j < lines.length) { out.push({ t: 'code', lang: m[1], text: code.join('\n') }); i = j; continue; }
      }
      if ((m = /^```([\s\S]*?)```\s*$/.exec(line)) && m[1]) { out.push({ t: 'code', lang: '', text: m[1] }); continue; }
      if (line.trim() === '') { out.push({ t: 'blank' }); continue; }
      if ((m = /^(#{1,3}) +(\S.*)$/.exec(line))) { out.push({ t: 'h', level: m[1].length, c: inline(m[2]) }); continue; }
      if ((m = /^-# +(\S.*)$/.exec(line))) { out.push({ t: 'sub', c: inline(m[1]) }); continue; }
      if (line.startsWith('> ') || line === '>') { out.push({ t: 'quote', c: inline(line.replace(/^> ?/, '')) }); continue; }
      if ((m = LIST_RE.exec(line))) { out.push({ t: 'li', indent: m[1].length, ordered: /\d/.test(m[2]), n: parseInt(m[2], 10) || 0, c: inline(m[3]) }); continue; }
      out.push({ t: 'p', c: inline(line) });
    }
    return out;
  }

  /** Every feature a message uses (to say which apps won't show some of it). */
  function used(md) {
    const f = new Set();
    const walk = (nodes) => {
      for (const n of nodes || []) {
        const k = { b: 'bold', i: 'italic', u: 'underline', s: 'strike', sp: 'spoiler', code: 'code', link: 'link', emoji: 'emoji', sticker: 'sticker', fx: 'effect' }[n.t];
        if (k) f.add(k);
        if (n.c) walk(n.c);
      }
    };
    for (const b of blocks(md)) {
      const k = { h: 'heading', sub: 'subtext', quote: 'quote', li: 'list', code: 'codeblock' }[b.t];
      if (k) f.add(k);
      walk(b.c);
    }
    return f;
  }

  /* ------------------------------------------------------------ to each app */
  /** Plain words of inline nodes (links as "text (url)" unless they're the same, emoji as :name:). */
  function plainOf(nodes) {
    let s = '';
    for (const n of nodes || []) {
      if (n.t === 'text' || n.t === 'url' || n.t === 'code') s += n.s;
      else if (n.t === 'emoji') s += ':' + n.name + ':';
      else if (n.t === 'sticker') continue;
      else if (n.t === 'link') { const t = plainOf(n.c); s += t === n.url ? t : t + ' (' + n.url + ')'; }
      else s += plainOf(n.c);
    }
    return s;
  }
  /** One block's line in plain text: headings and small text lose their marks, quotes and lists keep theirs. */
  function lineOf(b, inner) {
    if (b.t === 'quote') return '> ' + inner;
    if (b.t === 'li') return ' '.repeat(b.indent) + (b.ordered ? b.n + '. ' : '• ') + inner;
    return inner;
  }
  const tidy = (s) => s.replace(/[ \t]+$/gm, '').replace(/^\n+|\n+$/g, '');

  /** Plain text: SMS, MMS, RCS, the OpenBubbles window, and checking what arrived. */
  function toPlain(md) {
    return tidy(blocks(md).map((b) => b.t === 'blank' ? '' : b.t === 'code' ? b.text : lineOf(b, plainOf(b.c))).join('\n'));
  }

  /** Discord: the markdown as written, with effects as plain text and stickers taken out (they go separately). */
  function toDiscord(md) {
    let s = String(md || '');
    for (let k = 0; k < 4; k++) s = s.replace(new RegExp('\\{(' + EFFECTS.join('|') + ')\\}([\\s\\S]*?)\\{/\\1\\}', 'g'), '$2');
    s = s.replace(/<s:[^:>\n]{1,40}:\d{15,25}>/g, '');
    return tidy(s);
  }
  function stickersOf(md) {
    const out = [];
    String(md || '').replace(/<s:([^:>\n]{1,40}):(\d{15,25})>/g, (_, name, id) => { out.push({ name, id }); return ''; });
    return out;
  }

  /** Instagram: *bold*, _italic_, ~strike~, one at a time (the outermost wins). */
  function toInstagram(md) {
    const mark = { b: '*', i: '_', s: '~' };
    const walk = (nodes, inStyle) => nodes.map((n) => {
      if (n.t === 'text' || n.t === 'url' || n.t === 'code') return n.s;
      if (n.t === 'emoji') return ':' + n.name + ':';
      if (n.t === 'sticker') return '';
      if (n.t === 'link') { const t = plainOf(n.c); return t === n.url ? t : t + ' (' + n.url + ')'; }
      if (mark[n.t] && !inStyle) { const inner = walk(n.c, true); return inner.trim() ? mark[n.t] + inner + mark[n.t] : inner; }
      return walk(n.c, inStyle);
    }).join('');
    return tidy(blocks(md).map((b) => b.t === 'blank' ? '' : b.t === 'code' ? b.text : lineOf(b, walk(b.c, false))).join('\n'));
  }

  /**
   * iMessage: runs of text for OpenBubbles' add-on, each { text, b, i, u, s } or { text, fx } (an effect can't be
   * combined with bold and so on there; the effect wins). Headings come out bold. Neighbours alike are joined.
   */
  function toRuns(md) {
    const runs = [];
    const push = (text, f) => {
      if (!text) return;
      const last = runs[runs.length - 1];
      const key = (x) => x.fx || [x.b, x.i, x.u, x.s].map(Number).join('');
      if (last && key(last) === key(f)) { last.text += text; return; }
      runs.push(Object.assign({ text }, f.fx ? { fx: f.fx } : { b: !!f.b, i: !!f.i, u: !!f.u, s: !!f.s }));
    };
    const walk = (nodes, f) => {
      for (const n of nodes) {
        if (n.t === 'text' || n.t === 'url' || n.t === 'code') push(n.s, f);
        else if (n.t === 'emoji') push(':' + n.name + ':', f);
        else if (n.t === 'sticker') continue;
        else if (n.t === 'link') { const t = plainOf(n.c); push(t === n.url ? t : t + ' (' + n.url + ')', f); }
        else if (n.t === 'fx') walk(n.c, { fx: n.k });
        else if (n.t === 'sp') walk(n.c, f);
        else walk(n.c, f.fx ? f : Object.assign({}, f, { [n.t]: true }));
      }
    };
    const bs = blocks(md);
    // leading and trailing blank lines go, like the other forms
    while (bs.length && bs[0].t === 'blank') bs.shift();
    while (bs.length && bs[bs.length - 1].t === 'blank') bs.pop();
    bs.forEach((b, k) => {
      if (k) push('\n', {});
      if (b.t === 'blank') return;
      if (b.t === 'code') { push(b.text, {}); return; }
      if (b.t === 'quote') push('> ', {});
      if (b.t === 'li') push(' '.repeat(b.indent) + (b.ordered ? b.n + '. ' : '• '), {});
      walk(b.c, b.t === 'h' ? { b: true } : {});
    });
    return runs;
  }

  /* ------------------------------------------------------------ emoticons Instagram would turn into emoji (2.18) */
  // A letter that has a twin in another alphabet becomes it (:O → :Ο, Greek); anything else gets an invisible
  // character (a zero-width non-joiner) after its first one, so :) still looks exactly like :) but isn't one to Instagram.
  const TWINS = { O: '\u039f', o: '\u03bf', P: '\u0420', p: '\u0440', S: '\u0405', s: '\u0455', X: '\u0425', x: '\u0445', C: '\u0421', c: '\u0441' };
  const UNTWIN = Object.fromEntries(Object.entries(TWINS).map(([a, b]) => [b, a]));
  const ZW = '\u200c';
  const FACE = new RegExp('(^|[^A-Za-z0-9])(?:' +
    '([>}|Oo03]?[:;=8B][\'\u2019]?[-^o]?)([)(\\]\\[}{]+|D+|P+|p+|O+|o+|S|s|X|x|C|c|3|0|v|V|L|\\$|@|#|\\*|[/\\\\|]+)(?![A-Za-z0-9/])' +   // eyes, mouth
    '|(<)(/?3+)(?![A-Za-z0-9])' +
    '|([-^oO0TuU>])([_.][-^oO0TuU<])(?![A-Za-z0-9._])' +
    '|(\\()([yYnN]\\))' +
    '|(<)(\\("\\))' +
    '|(:)((?:poop|putnam|\\|\\]))(?=[^A-Za-z0-9]|$)' +
    ')', 'g');
  // the same faces the other way round (2.18.1): (: (-: (; ): [: D: c: /: and so on
  const BACK = /([()[\]{}])(?=['\u2019]?[-^o]?[:;=])|(^|[^A-Za-z0-9])([DcCoO/\\|])(?=['\u2019]?-?[:;=](?![A-Za-z0-9/\\)(]))|(\()(?=\^\^\^\))|(^|[^A-Za-z0-9])([xX])(?=D+(?![A-Za-z0-9]))/g;
  const URLS = /https?:\/\/[^\s]+/g;
  function keepFaces(text) {
    const one = (s) => {
      for (let k = 0; k < 2; k++) s = s.replace(FACE, (all, pre, eyes, mouth, ...r) => {   // twice: faces next to each other share the space between
        if (eyes != null) return pre + eyes + (TWINS[mouth[0]] ? TWINS[mouth[0]] + mouth.slice(1) : ZW + mouth);
        const g = r.slice(0, 10);
        for (let i = 0; i < g.length; i += 2) if (g[i] != null) return pre + g[i] + ZW + g[i + 1];
        return all;
      });
      s = s.replace(/([A-Za-z0-9][:;=])(?=[)(])/g, '$1' + ZW);   // "hey:)"
      return s.replace(BACK, (all) => all + ZW);
    };
    let out = '', at = 0;
    for (const u of String(text || '').matchAll(URLS)) { out += one(text.slice(at, u.index)) + u[0]; at = u.index + u[0].length; }
    return out + one(String(text || '').slice(at));
  }
  /** What was typed, back from keepFaces: for comparing, searching and copying. */
  function plainFaces(text) {
    let s = String(text || '');
    if (!/[\u200c\u039f\u03bf\u0420\u0440\u0405\u0455\u0425\u0445\u0421\u0441]/.test(s)) return s;
    s = s.replace(/([:;=8B]['\u2019]?[-^o]?)([\u039f\u03bf\u0420\u0440\u0405\u0455\u0425\u0445\u0421\u0441])/g, (_, a, b) => a + UNTWIN[b]);
    return s.replace(/([\x20-\x7e])\u200c(?=[\x20-\x7e])/g, '$1');
  }
  const options = { keepFaces: true };   // Settings → Sending

  /** The message as an app gets it: { text, runs?, stickers? }. */
  function forApp(md, app) {
    if (app === 'Discord') return { text: toDiscord(md), stickers: stickersOf(md).map((x) => x.id) };
    if (app === 'iMessage') { const runs = toRuns(md); return { text: runs.map((r) => r.text).join(''), runs }; }
    if (app === 'Instagram') { const t = toInstagram(md); return { text: options.keepFaces ? keepFaces(t) : t }; }
    return { text: toPlain(md) };
  }

  /* ------------------------------------------------------------ writing it */
  /** Plain text (an old draft written for iMessage or SMS) → markdown that says exactly that. */
  function escape(text) {
    return String(text || '').split('\n').map((line) => {
      let s = line.replace(/([\\*_~|`<{])/g, (m, ch, at) => {
        // snake_case stays readable: an underscore between letters can't start or end italics
        if (ch === '_' && /[A-Za-z0-9]/.test(line[at - 1] || '') && /[A-Za-z0-9]/.test(line[at + 1] || '')) return ch;
        return '\\' + ch;
      });
      s = s.replace(/^(#{1,3} |-# |> |>$|[-*] |\d{1,9}\. )/, '\\$1');
      return s;
    }).join('\n');
  }

  /** A reply that can't be a real one on this app: re: “the start of theirs…” — mine. */
  function quotedReply(md, theirs, max) {
    max = max || 40;
    let t = String(theirs || '').replace(/<a?:(\w{1,40}):\d{5,25}>/g, ':$1:').replace(/\s+/g, ' ').trim();   // a Discord emoji: its name, before anything is cut
    if (t.length > max) t = t.slice(0, max).replace(/\s+\S*$/, '') + '…';
    return 're: “' + escape(t) + '” — ' + String(md || '');
  }

  return { EFFECTS, ALL, CAPS, PLAIN, TYPED, EVERYWHERE, capsOf, capsFor, capsEverywhere, inline, blocks, used, toPlain, toDiscord, toInstagram, toRuns, stickersOf, forApp, keepFaces, plainFaces, options, escape, quotedReply, plainOf };
});
