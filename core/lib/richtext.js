'use strict';
/*
 * Message formatting by app (2.7): Discord's markdown, and Instagram's mentions. Pure (tested in Node:
 * App/dev/test-richtext.js). render.js gives it `leaf(text)`, which draws plain text (links, emoji, search marks,
 * mentions), and gets back HTML. The text in the files is never changed: this is only how it's drawn.
 *
 * Discord (as the Discord app draws it):
 *   blocks:  ```code blocks``` (with a language), > quotes and >>> (quotes the rest), # / ## / ### headers,
 *            -# subtext, lists (- or * and 1.), nested by indenting
 *   inline:  **bold**, *italic* / _italic_, __underline__, ~~strikethrough~~, ||spoiler|| (click to show),
 *            `code`, ***bold italic***, [masked](https://links), <https://no-embed links>, \escapes, @mentions
 * Instagram: *bold*, _italic_, ~strikethrough~ (one at a time, no nesting); @username mentions link to the profile.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.RichText = api;
})(typeof self !== 'undefined' ? self : this, function () {
  const escH = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  /* ------------------------------------------------------------ Discord: inline */
  const URL_AT = /^https?:\/\/[^\s<]+[^\s<.,:;"')\]!?*_~|]/;
  function inline(s, o, depth) {
    depth = depth || 0;
    let out = '', buf = '', i = 0;
    const flush = () => { if (buf) { out += o.leaf(buf); buf = ''; } };
    const wrap = (tag, cls, inner) => { flush(); out += '<' + tag + (cls ? ' class="' + cls + '"' : '') + '>' + (depth > 12 ? o.leaf(inner) : inline(inner, o, depth + 1)) + '</' + tag + '>'; };
    while (i < s.length) {
      const c = s[i];
      const rest = s.slice(i);
      const prev = i ? s[i - 1] : ' ';
      let m;
      if (c === '\\' && i + 1 < s.length && /[^A-Za-z0-9\s]/.test(s[i + 1])) { buf += s[i + 1]; i += 2; continue; }
      if (c === 'h' && !/[\w]/.test(prev) && (m = URL_AT.exec(rest))) { flush(); out += o.leaf(m[0]); i += m[0].length; continue; }
      if (c === '<' && (m = /^<(https?:\/\/[^\s>]+)>/.exec(rest))) { flush(); out += o.leaf(m[1]); i += m[0].length; continue; }   // a link without its preview
      if (c === '`' && (m = /^(`+)([\s\S]*?[^`])\1(?!`)/.exec(rest))) {
        flush();
        let code = m[2];
        if (m[1].length > 1 && /^ [\s\S]* $/.test(code)) code = code.slice(1, -1);
        out += '<code class="md-code">' + escH(code) + '</code>';
        i += m[0].length; continue;
      }
      if (c === '[' && (m = /^\[([^\[\]\n]+)\]\(\s*<?(https?:\/\/[^\s)<>]+)>?(?:\s+"[^"]*")?\s*\)/.exec(rest))) {
        flush();
        out += o.link(m[2], depth > 12 ? o.leaf(m[1]) : inline(m[1], o, depth + 1));
        i += m[0].length; continue;
      }
      if (c === '|' && (m = /^\|\|([\s\S]+?)\|\|/.exec(rest))) { wrap('span', 'md-spoiler', m[1]); i += m[0].length; continue; }
      if (c === '*') {
        if ((m = /^\*\*\*(?=\S)([\s\S]*?\S)\*\*\*(?!\*)/.exec(rest))) { flush(); out += '<strong><em>' + inline(m[1], o, depth + 1) + '</em></strong>'; i += m[0].length; continue; }
        if ((m = /^\*\*([\s\S]+?)\*\*(?!\*)/.exec(rest)) && m[1].trim()) { wrap('strong', '', m[1]); i += m[0].length; continue; }
        if ((m = /^\*(?=\S)((?:\*\*|\\[\s\S]|[^\\*])+?)\*(?!\*)/.exec(rest)) && !/\s$/.test(m[1])) { wrap('em', '', m[1]); i += m[0].length; continue; }
      }
      if (c === '_') {
        if ((m = /^___(?=\S)([\s\S]*?\S)___(?!_)/.exec(rest))) { flush(); out += '<u><em>' + inline(m[1], o, depth + 1) + '</em></u>'; i += m[0].length; continue; }
        if ((m = /^__([\s\S]+?)__(?!_)/.exec(rest)) && m[1].trim()) { wrap('u', '', m[1]); i += m[0].length; continue; }
        // _italic_ only between words, so snake_case_names stay as they are
        if (!/[A-Za-z0-9]/.test(prev) && (m = /^_((?:__|\\[\s\S]|[^\\_])+?)_(?![A-Za-z0-9_])/.exec(rest)) && m[1].trim()) { wrap('em', '', m[1]); i += m[0].length; continue; }
      }
      if (c === '~' && (m = /^~~([\s\S]+?)~~(?!~)/.exec(rest)) && m[1].trim()) { wrap('s', '', m[1]); i += m[0].length; continue; }
      buf += c; i++;
    }
    flush();
    return out;
  }

  /* ------------------------------------------------------------ Discord: blocks */
  const LIST_RE = /^( *)([-*]|\d{1,9}\.) +(\S.*)$/;
  function lists(items, o) {
    // items: [{ indent, ordered, start, text }] → nested <ul>/<ol>
    let html = '';
    const stack = [];   // { indent, tag }
    for (const it of items) {
      while (stack.length && it.indent < stack[stack.length - 1].indent) html += '</li></' + stack.pop().tag + '>';
      let top = stack[stack.length - 1];
      // the same level switching between bullets and numbers: a new list
      if (top && it.indent === top.indent && top.tag !== (it.ordered ? 'ol' : 'ul')) { html += '</li></' + stack.pop().tag + '>'; top = stack[stack.length - 1]; }
      if (!top || it.indent > top.indent) {
        const tag = it.ordered ? 'ol' : 'ul';
        html += '<' + tag + ' class="md-list"' + (it.ordered && it.start !== 1 ? ' start="' + it.start + '"' : '') + '><li>';
        stack.push({ indent: it.indent, tag });
      } else html += '</li><li>';
      html += inline(it.text, o);
    }
    while (stack.length) html += '</li></' + stack.pop().tag + '>';
    return html;
  }

  function blocks(seg, o, inQuote) {
    const lines = seg.split('\n');
    const parts = [];   // { block: html } | { line: html }
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      let m;
      if (!inQuote && (m = /^>>> ?([\s\S]*)$/.exec(line)) && (line.startsWith('>>> ') || line === '>>>')) {
        parts.push({ block: '<div class="md-quote">' + blocks([m[1]].concat(lines.slice(i + 1)).join('\n'), o, true) + '</div>' });
        break;
      }
      if (!inQuote && (line.startsWith('> ') || line === '>')) {
        const q = [];
        while (i < lines.length && (lines[i].startsWith('> ') || lines[i] === '>')) { q.push(lines[i].replace(/^> ?/, '')); i++; }
        i--;
        parts.push({ block: '<div class="md-quote">' + blocks(q.join('\n'), o, true) + '</div>' });
        continue;
      }
      if ((m = /^(#{1,3}) +(\S.*)$/.exec(line))) { parts.push({ block: '<div class="md-h' + m[1].length + '">' + inline(m[2], o) + '</div>' }); continue; }
      if ((m = /^-# +(\S.*)$/.exec(line))) { parts.push({ block: '<div class="md-sub">' + inline(m[1], o) + '</div>' }); continue; }
      if (LIST_RE.test(line)) {
        const items = [];
        while (i < lines.length && (m = LIST_RE.exec(lines[i]))) {
          items.push({ indent: m[1].length, ordered: /\d/.test(m[2]), start: parseInt(m[2], 10) || 1, text: m[3] });
          i++;
        }
        i--;
        parts.push({ block: lists(items, o) });
        continue;
      }
      parts.push({ line: inline(line, o) });
    }
    // plain lines joined by line breaks; blocks stand on their own (a blank line next to one is kept as space)
    let html = '';
    for (let k = 0; k < parts.length; k++) {
      const p = parts[k];
      if (p.block != null) { html += p.block; continue; }
      html += p.line;
      const next = parts[k + 1];
      if (next && next.line != null) html += '<br>';
    }
    return html;
  }

  /** Discord markdown → HTML. o: { leaf(text) → html, link(url, labelHtml) → html } */
  function discord(text, o) {
    text = String(text || '');
    const re = /```(?:([A-Za-z0-9_+#.-]{1,24})\n)?\n?([\s\S]*?)\n?```/g;
    let out = '', last = 0, m;
    const plain = (seg) => {
      if (!seg) return '';
      seg = seg.replace(/^\n/, '').replace(/\n$/, '');   // the line breaks around a code block are the block itself
      return seg ? '<span class="md-p">' + blocks(seg, o, false) + '</span>' : '';
    };
    while ((m = re.exec(text))) {
      if (!m[2].trim() && !m[1]) continue;
      out += plain(text.slice(last, m.index));
      out += '<pre class="md-pre"' + (m[1] ? ' data-lang="' + escH(m[1].toLowerCase()) + '"' : '') + '><code>' + escH(m[2]) + '</code></pre>';
      last = re.lastIndex;
    }
    out += plain(text.slice(last));
    return out;
  }

  /**
   * Discord markdown → HTML for a quoted message on one line (a reply's preview): every inline style as in the
   * message, and no blocks: headers come out bold, quotes, lists and small text as their words, code blocks as inline
   * code. Lines are kept as line breaks (the preview's CSS joins or clamps them). most: enough source text, after
   * which no more lines are added; a line is never cut, as that would leave half a mark or emoji.
   */
  function discordLine(text, o, most) {
    text = String(text || '');
    const re = /```(?:([A-Za-z0-9_+#.-]{1,24})\n)?\n?([\s\S]*?)\n?```/g;
    const out = [];
    let last = 0, n = 0, m;
    const full = () => n > (most || Infinity);
    const plain = (seg) => {
      for (const l of seg.split('\n')) {
        if (full()) return;
        let line = l.replace(/^(?:>>>|>)(?: |$)/, '').replace(/^-# +(?=\S)/, '');
        const h = /^#{1,3} +(\S.*)$/.exec(line);
        const li = !h && LIST_RE.exec(line);
        if (h) line = h[1];
        if (!line.trim()) continue;
        n += line.length;
        out.push(h ? '<strong>' + inline(line, o) + '</strong>' : li ? (/\d/.test(li[2]) ? li[2] : '•') + ' ' + inline(li[3], o) : inline(line, o));
      }
    };
    while (!full() && (m = re.exec(text))) {
      if (!m[2].trim()) continue;
      plain(text.slice(last, m.index));
      out.push('<code class="md-code">' + escH(m[2].trim()) + '</code>');
      n += m[2].length;
      last = re.lastIndex;
    }
    plain(text.slice(last));
    return out.join('\n');
  }

  /** Discord text as plain text (list and preview lines): markers off, spoilers hidden, masked links as their words. */
  function discordPlain(text) {
    return String(text || '')
      .replace(/```(?:[A-Za-z0-9_+#.-]{1,24}\n)?([\s\S]*?)```/g, '$1')
      .replace(/\|\|[\s\S]+?\|\|/g, '(spoiler)')
      .replace(/\[([^\[\]\n]+)\]\(\s*<?https?:\/\/[^\s)]+>?\s*\)/g, '$1')
      .replace(/<(https?:\/\/[^\s>]+)>/g, '$1')
      .replace(/^(>>>|>) ?/gm, '').replace(/^(#{1,3}|-#) +/gm, '')
      .replace(/(\*\*\*|\*\*|__|~~)(?=\S)([\s\S]*?\S)\1/g, '$2')
      .replace(/(^|[^\w*])\*(?=\S)([^*\n]*?\S)\*(?!\*)/g, '$1$2')
      .replace(/(^|\W)_(?=\S)([^_\n]*?\S)_(?!\w)/g, '$1$2')
      .replace(/`+([^`]+)`+/g, '$1')
      .replace(/\\([^A-Za-z0-9\s])/g, '$1');
  }

  /** The links Discord makes previews for: not ones in <angle brackets> or in code. */
  function discordEmbedText(text) {
    return String(text || '').replace(/```[\s\S]*?```/g, ' ').replace(/`[^`\n]*`/g, ' ').replace(/<https?:\/\/[^\s>]+>/g, ' ');
  }

  /* ------------------------------------------------------------ mentions */
  /**
   * Splits plain text at mentions. names: the names a mention can be (longest first), for Discord's "@Name"
   * (the sync writes mentions as @ and the person's name, which can have spaces); handles: true for Instagram's
   * @username. → [{ text } | { mention, name, handle? }]
   */
  function splitMentions(text, names, handles) {
    const alts = (names || []).filter(Boolean).map((n) => n.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).sort((a, b) => b.length - a.length);
    const parts = [];
    const re = new RegExp('(^|[\\s(\\[{"\'“‘])@(' + (alts.length ? alts.join('|') + (handles ? '|' : '') : '') + (handles ? '[A-Za-z0-9._]{1,30}' : (alts.length ? '' : '(?!)')) + ')(?![\\w@])', 'gi');
    let last = 0, m;
    while ((m = re.exec(text))) {
      const at = m.index + m[1].length;
      let name = m[2];
      if (handles && !alts.some((a) => a.toLowerCase() === name.toLowerCase())) name = name.replace(/\.+$/, '');   // a sentence's full stop
      if (!name) continue;
      if (at > last) parts.push({ text: text.slice(last, at) });
      parts.push({ mention: '@' + name, name, handle: handles && /^[A-Za-z0-9._]+$/.test(name) && !alts.some((a) => a.toLowerCase() === name.toLowerCase()) ? name : '' });
      last = at + 1 + name.length;
      re.lastIndex = last;
    }
    if (last < text.length) parts.push({ text: text.slice(last) });
    return parts;
  }

  /* ------------------------------------------------------------ Instagram */
  /*
   * Instagram DMs (since mid-2025): *bold*, _italic_, ~strikethrough~ (typed, or from the select-text menu; checked
   * by the owner in the app, 17 Dec 2026). One style at a time: they don't combine or nest. Like WhatsApp's: the marks
   * must hug the words (*this* yes, * this * no) and stand apart from other words (2*3*4 and snake_case stay as
   * typed); within one line. Links and @usernames are never formatted inside.
   */
  const IG_MARK = { '*': 'strong', '_': 'em', '~': 's' };
  function instagram(text, o) {
    const s = String(text || '');
    let out = '', buf = '', i = 0;
    const flush = () => { if (buf) { out += o.leaf(buf); buf = ''; } };
    while (i < s.length) {
      const c = s[i], rest = s.slice(i), prev = i ? s[i - 1] : ' ';
      let m;
      if (c === 'h' && !/\w/.test(prev) && (m = URL_AT.exec(rest))) { buf += m[0]; i += m[0].length; continue; }
      if (c === '@' && !/[\w.]/.test(prev) && (m = /^@[A-Za-z0-9._]{1,30}/.exec(rest))) { buf += m[0]; i += m[0].length; continue; }
      if (IG_MARK[c] && !/[A-Za-z0-9]/.test(prev) && prev !== c) {
        const e = c.replace(/[*~]/, '\\$&');
        const re = new RegExp('^' + e + '(?=[^\\s' + e + '])([^\\n]*?[^\\s' + e + '])' + e + '(?![A-Za-z0-9' + e + '])');
        if ((m = re.exec(rest))) {
          flush();
          out += '<' + IG_MARK[c] + '>' + o.leaf(m[1]) + '</' + IG_MARK[c] + '>';
          i += m[0].length;
          continue;
        }
      }
      buf += c; i++;
    }
    flush();
    return out;
  }
  function instagramPlain(text) {
    return instagram(text, { leaf: (x) => x }).replace(/<\/?(strong|em|s)>/g, '');
  }

  return { discord, discordLine, discordPlain, discordEmbedText, instagram, instagramPlain, splitMentions, _inline: inline };
});
