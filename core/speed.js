/* How long the core takes on Apple's engine as apps get it (no JIT): jsc speed.js -- <core folder> <folder made by mock/big.js>. Or node core/speed.js <core> <folder>. */
var inNode = typeof process !== 'undefined', A = inNode ? process.argv.slice(2) : typeof scriptArgs !== 'undefined' ? scriptArgs : arguments, here = A[0], root = A[1];
var say = inNode ? console.log : print, text = inNode ? (p) => require('fs').readFileSync(p, 'utf8') : (p) => readFile(p);
var clock = () => (inNode ? performance.now() : preciseTime() * 1000);
var t0 = clock(), src = ['shim', 'lib/format', 'lib/richtext', 'lib/markup', 'lib/drafts', 'lib/talk', 'lib/reads', 'lib/mute', 'lib/bring', 'lib/lookback', 'lib/savepage', 'lib/draw', 'shim2', 'lib/online', 'core'].map((f) => text(here + '/' + f + '.js'));
var out = {}, time = (n, f) => { var t = clock(), r = f(); out[n] = Math.round((clock() - t) * 10) / 10; return r; };
var Core = time('scripts', () => (0, eval)('(function () {' + src.join('\n') + '\nreturn Core; }).call(this)'));
var files = JSON.parse(text(root + '/files.json')), texts = files.map((f) => text(root + '/data/Conversations/' + f)), order = files.map((_, i) => i).sort((a, b) => texts[b].length - texts[a].length);
Core.setPrefs(text(root + '/prefs.json'));
var each = []; time('load all', () => { for (var i of order) { var t = clock(); Core.load(files[i], texts[i]); each.push(Math.round(clock() - t)); } });
time('ready', () => Core.ready()); time('list', () => Core.call('list', '[]')); time('list again', () => Core.call('list', '[]'));
var top = files[order[0]], o = time('open biggest', () => JSON.parse(Core.call('open', JSON.stringify([top, null]))));
time('60 rows', () => Core.call('rows', JSON.stringify([top, o.count - 60, o.count, -1]))); time('60 more', () => Core.call('rows', JSON.stringify([top, o.count - 120, o.count - 60, -1])));
time('one new message (reload)', () => { Core.load(top, texts[order[0]] + '\n'); Core.ready(); Core.call('list', '[]'); });
time('search first', () => Core.call('search', '["garden"]')); time('search again', () => Core.call('search', '["window"]')); time('find', () => Core.call('find', JSON.stringify([top, 'umbrella', '', '']))); time('details', () => Core.call('details', JSON.stringify([top]))); time('activity', () => Core.call('activity', JSON.stringify([top]))); time('info', () => Core.call('info', JSON.stringify([top, o.count - 1]))); time('days', () => Core.call('days', JSON.stringify([top]))); time('widget', () => Core.call('widget', '[]'));
say(JSON.stringify(out)); say('biggest: ' + each.slice(0, 6).join(' ') + ' ms, messages ' + o.count);
