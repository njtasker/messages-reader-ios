'use strict';
/* After draw.js, before online.js: what online.js expects from the PC app. */
var F = MsgFormat;
var S = { settings: {}, convs: [] };
var isGroup = (c) => F.convType(c.meta) === 'group';
var convName = (c) => F.displayName(c.meta, c.file.replace(/\.md$/i, ''));
var lastMsg = (c) => c.messages[c.messages.length - 1] || null;
var plainTextOf = (c, m) => Draw.plain(c, m);
var callInfo = (m) => Draw.call(m);
var esc = Draw.esc;
var sortKey = (c) => c.key;
var convAvatar = () => '';
var saveSettings = () => {};
var renderSidebar = () => {};
var toast = () => {};
var dtSnippet = (s, n) => (s.length > n ? s.slice(0, n).trimEnd() + '…' : s);
