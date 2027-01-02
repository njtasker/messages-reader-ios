'use strict';
/* Made-up people and conversations, for trying the app and testing it. Nobody here is real. */
const fs = require('fs'), path = require('path'), zlib = require('zlib');
const F = require('../core/lib/format.js');

/* ------------------------------------------------------------ pictures, drawn here */
const crcT = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
const crc = (b) => { let c = 0xffffffff; for (const x of b) c = crcT[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
function png(w, h, at) {
  const raw = Buffer.alloc((w * 3 + 1) * h); let o = 0;
  for (let y = 0; y < h; y++) { raw[o++] = 0; for (let x = 0; x < w; x++) { const [r, g, b] = at(x / w, y / h, x, y); raw[o++] = Math.max(0, Math.min(255, r)); raw[o++] = Math.max(0, Math.min(255, g)); raw[o++] = Math.max(0, Math.min(255, b)); } }
  const chunk = (t, d) => { const b = Buffer.concat([Buffer.from(t), d]), l = Buffer.alloc(4), c = Buffer.alloc(4); l.writeUInt32BE(d.length); c.writeUInt32BE(crc(b)); return Buffer.concat([l, b, c]); };
  const head = Buffer.alloc(13); head.writeUInt32BE(w, 0); head.writeUInt32BE(h, 4); head[8] = 8; head[9] = 2;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(raw, { level: 7 })), chunk('IEND', Buffer.alloc(0))]);
}
const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
/** A landscape: sky, a sun, hills. */
const scene = (sky1, sky2, hill, sun) => (x, y) => {
  let c = mix(sky1, sky2, y * 1.3); const d = Math.hypot(x - sun[0], (y - sun[1]) * sun[2]);
  if (d < 0.07) c = [255, 246, 214]; else if (d < 0.25) c = mix(c, [255, 236, 190], (0.25 - d) * 2.4);
  for (let k = 0; k < 3; k++) { const top = 0.55 + k * 0.13 + 0.07 * Math.sin(x * (5 + k * 2) + k * 2.1) + 0.03 * Math.sin(x * 17 + k); if (y > top) c = mix(hill, [12, 22, 30], 0.62 - k * 0.24 + (y - top) * 0.3); }
  return c;
};
const face = (bg, skin, hair) => (x, y) => { const d = Math.hypot(x - 0.5, (y - 0.47) * 0.92); if (d < 0.23 && y > 0.36 + 0.05 * Math.sin(x * 9)) return skin; if (Math.hypot(x - 0.5, (y - 0.43) * 0.9) < 0.28) return hair; if (Math.hypot((x - 0.5) * 0.8, y - 1.05) < 0.36) return mix(bg, [255, 255, 255], 0.55); return mix(bg, [20, 20, 40], y * 0.35); };
const emojiPic = (x, y) => { const d = Math.hypot(x - 0.5, y - 0.5); if (d > 0.47) return [255, 255, 255]; if (Math.hypot(x - 0.35, (y - 0.4) * 0.7) < 0.05 || Math.hypot(x - 0.65, (y - 0.4) * 0.7) < 0.05) return [40, 30, 60]; if (d > 0.27 && d < 0.32 && y > 0.58) return [40, 30, 60]; return [170, 140, 255]; };

/* ------------------------------------------------------------ writing the files */
const pad = (n) => String(n).padStart(2, '0');
const iso = (d) => d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
/** Somewhere it's about 3 (or 4) in the morning now, for "It's 3:12 am for them". */
const night = (() => { const h = new Date().getUTCHours(); let o = (3 - h + 36) % 24 - 12; if (!o) o = 1; return 'Etc/GMT' + (o > 0 ? '-' + o : '+' + -o); })();
/** o.stars: some messages are starred (the computer's own tests count them from none). */
function make(root, o) {
  const D = (p) => path.join(root, 'data', p), put = (p, b) => { fs.mkdirSync(path.dirname(D(p)), { recursive: true }); fs.writeFileSync(D(p), b); };
  const media = path.join(__dirname, 'media');
  const now = Date.now(), H = 3600000;
  const at = (hoursAgo) => new Date(now - hoursAgo * H);
  const ago = (years, h, m) => { const d = new Date(now); return new Date(d.getFullYear() - years, d.getMonth(), d.getDate(), h, m); };
  const conv = (file, meta, msgs, notes) => {
    const c = F.emptyConversation(meta.type || 'contact', meta), ids = new Map(); if (notes) c.notes = notes;
    for (const x of msgs) {
      const d = x.d || at(x.h), m = F.newMessage(Object.assign({ date: iso(d), time: pad(d.getHours()) + ':' + pad(d.getMinutes()), sender: x.s, text: x.t || '' }, x.o || {})); if (o && o.stars && x.star) m.tags = ['starred'];
      m._ms = d.getTime(); if (x.id) ids.set(x.id, m); if (x.re) m._re = x.re; c.messages.push(m);
    }
    c.messages.sort((a, b) => a._ms - b._ms);
    for (const m of c.messages) { if (m._re && ids.get(m._re)) m.replyTo = ids.get(m._re).uid; delete m._re; delete m._ms; }
    put('Conversations/' + file + '.md', F.serialize(c, { myName: 'Sam' }));
  };
  const pic = (f, desc, ds) => ({ kind: 'photo', desc: desc || '', file: 'Attachments/' + f, description: ds ? { source: 'Claude', edited: false, text: ds } : undefined });

  /* people */
  const faces = { 'Maya Lindqvist': [[90, 120, 230], [244, 204, 176], [80, 48, 36]], 'Theo Okafor': [[20, 150, 120], [128, 84, 60], [24, 18, 18]], 'Priya Raman': [[220, 110, 90], [196, 142, 106], [30, 20, 26]], 'Jonas Weber': [[120, 100, 200], [246, 214, 190], [206, 160, 90]], 'Aroha Ngata': [[230, 160, 50], [176, 122, 88], [34, 24, 24]] };
  for (const [n, [a, b, c]] of Object.entries(faces)) put('Avatars/' + n + '/2026-01-01 Manual.png', png(256, 256, face(a, b, c)));
  put('Avatars/Me/_me.png', png(256, 256, face([60, 130, 240], [236, 190, 160], [110, 70, 40])));
  const photo = (n) => 'Avatars/' + n + '/2026-01-01 Manual.png';
  put('Attachments/Maya Lindqvist/harbour.png', Buffer.concat([png(900, 675, scene([70, 110, 190], [255, 190, 140], [40, 90, 110], [0.7, 0.35, 0.75])), Buffer.alloc(400000)]));      // (as big as a real photo: what's after a PNG's end isn't looked at)
  put('Attachments/Maya Lindqvist/hills.png', png(675, 900, scene([120, 180, 230], [230, 240, 240], [60, 130, 70], [0.25, 0.2, 1.33])));
  put('Attachments/Tramping Crew/lake.png', png(1000, 560, scene([40, 60, 120], [240, 150, 130], [50, 60, 100], [0.5, 0.45, 0.56])));
  put('Attachments/Tramping Crew/ridge.png', png(800, 800, scene([150, 200, 240], [250, 250, 250], [90, 110, 80], [0.8, 0.2, 1])));
  // an animated sticker: a circle that grows and shrinks
  const ease = { i: { x: [0.6], y: [1] }, o: { x: [0.4], y: [0] } };
  put('Emoji/Discord/stickers/222222222222222222.json', JSON.stringify({ v: '5.5.7', fr: 30, ip: 0, op: 60, w: 160, h: 160, nm: 'wobble', ddd: 0, assets: [], layers: [{ ddd: 0, ind: 1, ty: 4, nm: 'c', sr: 1, ks: { o: { a: 0, k: 100 }, r: { a: 0, k: 0 }, p: { a: 0, k: [80, 80, 0] }, a: { a: 0, k: [0, 0, 0] }, s: { a: 1, k: [Object.assign({ t: 0, s: [60, 60, 100] }, ease), Object.assign({ t: 30, s: [100, 100, 100] }, ease), { t: 60, s: [60, 60, 100] }] } }, ao: 0, shapes: [{ ty: 'gr', nm: 'g', it: [{ ty: 'el', d: 1, s: { a: 0, k: [130, 130] }, p: { a: 0, k: [0, 0] }, nm: 'e' }, { ty: 'fl', c: { a: 0, k: [0.35, 0.8, 0.55, 1] }, o: { a: 0, k: 100 }, r: 1, nm: 'f' }, { ty: 'tr', p: { a: 0, k: [0, 0] }, a: { a: 0, k: [0, 0] }, s: { a: 0, k: [100, 100] }, r: { a: 0, k: 0 }, o: { a: 0, k: 100 }, sk: { a: 0, k: 0 }, sa: { a: 0, k: 0 }, nm: 't' }] }], ip: 0, op: 60, st: 0, bm: 0 }] }));
  for (let n = 0; n < 7; n++) put('Attachments/Aroha Ngata/walk-' + (n + 1) + '.png', n % 2 ? png(360, 480, scene([90 + n * 15, 150, 230 - n * 12], [250, 220 - n * 9, 190], [60, 90 + n * 14, 80], [0.2 + n * 0.1, 0.3, 1.33])) : png(480, 360, scene([70, 110 + n * 14, 200], [255, 200, 150 + n * 12], [40 + n * 16, 100, 90], [0.8 - n * 0.1, 0.3, 0.75])));
  put('Emoji/Discord/111111111111111111.png', png(96, 96, emojiPic));
  const box = (n) => { const b = Buffer.alloc(n); b.writeUInt32BE(n, 0); b.write('free', 4); return b; };      // (nothing: it only makes the video too big to come by itself on mobile data)
  for (const [f, to] of [['voice.caf', 'Attachments/Maya Lindqvist/voice.caf'], ['voice.ogg', 'Attachments/Jonas Weber/voice.ogg'], ['clip.mp4', 'Attachments/Priya Raman/clip.mp4']]) if (fs.existsSync(path.join(media, f))) put(to, /mp4$/.test(f) ? Buffer.concat([fs.readFileSync(path.join(media, f)), box(400000)]) : fs.readFileSync(path.join(media, f)));

  /* a long history, so scrolling and searching have something to do */
  const chat = ['How was your day?', 'pretty good! long though', 'Same here 😅', 'did you end up finishing that book?', 'Almost! two chapters left', 'no spoilers please', 'I would never', 'okay you definitely would', 'The coffee place on the corner reopened', 'WAIT really', 'yes and they kept the cinnamon buns', 'best news all week', 'I might go tomorrow morning', 'send photos of the buns', 'haha deal', 'Also my sister says hi', 'hi to your sister!!', 'It rained the whole way home and I had no umbrella', 'oh no 😭 are you dry now', 'Dry and under three blankets', 'good. stay there.', 'I keep thinking about what you said about slowing down', 'I meant it. You do a lot for everyone.', 'That means more than you know', 'Anyway! What are you cooking tonight?', 'soup. the lazy one.', 'The lazy one is the best one', 'obviously'];
  const old = []; for (let k = 0; k < 1400; k++) { const h = 24 * 9 + (1400 - k) * 5.2 + (k % 3) * 0.1; old.push({ s: k % 2 ? 'Me' : 'Maya', t: chat[k % chat.length], h, o: k % 37 === 5 ? { reactions: [{ emoji: '❤️', by: k % 2 ? 'Maya' : 'Me' }] } : {} }); }
  conv('Maya Lindqvist', { first_name: 'Maya', surname: 'Lindqvist', nickname: '', accounts: 'Discord: mayalind · 222222222222222222', birthday: '1999-03-21', photo: photo('Maya Lindqvist'), photos: photo('Maya Lindqvist'), default_service: 'Discord', views_on: 'iPhone', time_zone: 'Europe/Stockholm', online_only: true, reply_within: '24h', notes: 'Met through a book server. Lives in Gothenburg, works at a plant nursery.\nLoves: rain, cinnamon buns, terrible puns.' }, old.concat([
    { h: 50, s: 'Maya', t: 'Okay **big** news', id: 'news', star: 1 }, { h: 49.95, s: 'Maya', t: 'I got the job at the botanical garden!!! <:hooray:111111111111111111>' },
    { h: 49.6, s: 'Me', t: 'MAYA!!! That’s amazing 🎉🎉', o: { reactions: [{ emoji: '❤️', by: 'Maya' }, { emoji: '<:hooray:111111111111111111>', by: 'Maya' }] } }, { h: 49.58, s: 'Me', t: 'You worked so hard for this. When do you start?', re: 'news' },
    { h: 49.2, s: 'Maya', t: 'Second week of January, so I get a proper break first. I’m going to do *absolutely nothing* and it will be glorious' },
    { h: 30.2, s: 'Maya', t: '', o: { attachments: [pic('Maya Lindqvist/harbour.png', 'The harbour at sunset', 'A harbour at sunset with low hills across the water. The sky goes from blue to orange.')] } }, { h: 30.19, s: 'Maya', t: 'Walked home the long way. Look at this!!' },
    { h: 29.5, s: 'Me', t: 'That’s unreal. I’m making it my wallpaper' },
    { h: 27, s: 'Maya', t: '', o: { attachments: [{ kind: 'voice memo', desc: '0:06', file: 'Attachments/Maya Lindqvist/voice.caf', transcript: { source: 'example', edited: false, text: 'okay so [laughs] I tried to say it with a straight face and {um} it did not work at all' } }] } },
    { h: 26.4, s: 'System', t: '📞 Maya started a call (23 min)', o: { summary: { source: 'Claude', edited: false, text: 'The new job, and her move to a bigger flat. Sam said he’d send the soup recipe.' } } },
    { h: 21, s: 'Maya', t: 'Thank you for listening last night, by the way. I feel much better about the move now', id: 'thanks', star: 1 },
    { h: 20.9, s: 'Maya', t: 'Did you find that soup recipe? No rush at all! And tell me how your exam went, I’ve been thinking about it', o: { comments: [{ by: 'Claude', at: iso(at(18)) + ' 09:00', on: [{ here: true, q: 'tell me how your exam went', part: true }], text: 'She’s asked about the exam twice now: worth answering that first.' }] } }
  ]), [{ name: 'My thoughts', desc: '', entries: [F.newNote({ date: iso(at(24 * 20)), title: 'Our calls', text: 'Calls with her always run long, in a good way. She asks real questions and remembers the answers.' })] }, { name: 'Things to remember', desc: '', entries: [F.newNote({ date: iso(at(49)), title: 'New job', text: 'Starts at the botanical garden in the second week of January.' }), F.newNote({ date: iso(at(26)), title: 'Soup recipe', text: 'I said I’d send it.' })] }]);
  conv('Theo Okafor', { first_name: 'Theo', surname: 'Okafor', accounts: 'Instagram: theo.makes · 333333', birthday: '1998-' + iso(at(-24)).slice(5), photo: photo('Theo Okafor'), photos: photo('Theo Okafor'), default_service: 'Instagram', online_only: true, reply_within: '2 days', notes: 'Makes stop-motion films.' }, [
    { h: 80, s: 'Theo', t: 'finished the *whole* rabbit scene. 412 photos.' }, { h: 79, s: 'Me', t: 'four hundred and twelve??', star: 1 }, { h: 78.9, s: 'Theo', t: 'and he blinks ONCE', o: { reactions: [{ emoji: '😂', by: 'Me' }] } }, { h: 7.2, s: 'Me', t: 'Showed my cousin the rabbit film. She made me play it four times' }, { h: 7.1, s: 'Me', t: 'You have a fan' }]);
  conv('Jonas Weber', { time_zone: night, first_name: 'Jonas', surname: 'Weber', accounts: 'Discord: jonasw · 444444444444444444', photo: photo('Jonas Weber'), photos: photo('Jonas Weber'), default_service: 'Discord', online_only: true, reply_within: '12h' }, [
    { h: 31, s: 'Jonas', t: '# Patch notes\n- fixed the boat\n- the boat is now **too fast**\n- ||the boat is sentient||\n\n> please do not race the boat\nwill update tomorrow' }, { h: 30.5, s: 'Me', t: 'I raced the boat' }, { h: 30.45, s: 'Jonas', t: '', o: { attachments: [{ kind: 'sticker', desc: 'Wobble', file: 'Emoji/Discord/stickers/222222222222222222.json' }] } }, { h: 30.4, s: 'Jonas', t: '```js\nboat.speed = Math.min(boat.speed, 9000);\n```\nthis is what you’ve made me do' }, { h: 14.6, s: 'Jonas', t: '', o: { attachments: [{ kind: 'voice memo', desc: '0:04', file: 'Attachments/Jonas Weber/voice.ogg' }] } }, { h: 14.5, s: 'Jonas', t: 'Can you test the new build when you’re home? `v0.4.2`, link: https://example.com/boat-game' }]);
  conv('Priya Raman', { first_name: 'Priya', surname: 'Raman', phone: '+64 21 555 0142', email: 'priya@example.com', birthday: '1998-08-02', photo: photo('Priya Raman'), photos: photo('Priya Raman'), default_service: 'iMessage', views_on: 'iPhone' }, [
    { h: 76, s: 'Priya', t: 'Movie on Friday?' }, { h: 75.8, s: 'Me', t: 'Yes! The 7:30 one?', o: { reactions: [{ emoji: '👍', by: 'Priya' }] } }, { h: 28, s: 'Me', t: 'Running five minutes late sorry', o: { service: 'SMS' } }, { h: 27.9, s: 'Priya', t: 'all good, got us seats', o: { service: 'SMS' } },
    { h: 3.2, s: 'Priya', t: '', o: { attachments: [{ kind: 'video', desc: 'The dog and the sprinkler', file: 'Attachments/Priya Raman/clip.mp4' }] } }, { h: 3.1, s: 'Priya', t: 'He’s been doing this for an HOUR', o: { reactions: [{ emoji: '😂', by: 'Me' }] } }, { h: 3, s: 'Me', t: 'Give him a medal', o: { status: 'Read ' + pad(at(2.9).getHours()) + ':' + pad(at(2.9).getMinutes()) } }]);
  conv('Aroha Ngata', { first_name: 'Aroha', surname: 'Ngata', phone: '+64 21 555 0177', photo: photo('Aroha Ngata'), photos: photo('Aroha Ngata'), default_service: 'iMessage' }, [
    { h: 99, s: 'Aroha', t: 'All of them from the walk', o: { attachments: [0, 1, 2, 3, 4, 5, 6].map((n) => pic('Aroha Ngata/walk-' + (n + 1) + '.png', 'The walk, ' + (n + 1))) } }, { h: 98.9, s: 'Me', t: 'the fourth one!!' },
    { h: 100, s: 'Me', t: 'Do you still have my tent?' }, { h: 99, s: 'Aroha', t: 'maybe' }, { h: 98.9, s: 'Aroha', t: 'yes', o: { edited: true, history: [{ when: '', text: 'define “have”' }] } }, { h: 1.2, s: 'Aroha', t: 'Dropping your tent back tonight, promise. Is after 6 okay?' }, { h: 1.15, s: 'Aroha', t: 'I also washed it 😇' }]);
  conv('Dad', { first_name: 'Dad', phone: '+64 21 555 0100', default_service: 'SMS' }, [{ d: ago(3, 11, 20), s: 'Dad', t: 'Found your old skateboard in the garage. Keep or donate?' }, { d: ago(3, 11, 31), s: 'Me', t: 'KEEP' }, { h: 52, s: 'Dad', t: 'Mum says bring a jacket' }, { h: 51, s: 'Me', t: 'Will do. See you Sunday!' }, { h: 50.5, s: 'Dad', t: '👍' }]);
  conv('Lena Fischer', { first_name: 'Lena', surname: 'Fischer', accounts: 'Instagram: lena.f · 555555', default_service: 'Instagram' }, [{ d: ago(1, 14, 5), s: 'Lena', t: 'are you still in town?' }, { d: ago(1, 14, 9), s: 'Me', t: 'Until Tuesday! Do you want to see the museum before I go? They’ve hung the whale' }, { d: ago(1, 16, 40), s: 'Me', t: '', o: { attachments: [pic('Maya Lindqvist/hills.png', 'The hills behind the museum')] } }, { h: 24 * 6, s: 'Lena', t: 'loved your photos from the coast @everyone' },
    { h: 24 * 5.9, s: 'Me', t: 'Thank you! Taupō next, I think' }, { h: 24 * 5.8, s: 'Lena', t: 'https://example.com/' }, { h: 24 * 5.79, s: 'Lena', t: 'and this is the bird I meant https://en.wikipedia.org/wiki/Kea' }, { h: 24 * 5.78, s: 'Me', t: 'I can’t open https://example.com/account/reset?token=abc but the other one’s great' }, { h: 24 * 6 - 1, s: 'Me', t: 'thank you!! _finally_ got good light' }]);
  conv('Tramping Crew', { type: 'group', name: 'Tramping Crew', participants: 'Aroha, Priya, Ben', members: 'Aroha: Aroha Ngata\nPriya: Priya Raman\nBen: -', accounts: 'Discord: group · 666666666666666666', default_service: 'Discord', created: '2026-03-02 18:20', owner: 'Aroha', member_log: '2026-03-02 18:20 · Aroha made the group\n2026-04-11 09:12 · Aroha added Ben' }, [
    { h: 58, s: 'Aroha', t: 'Forecast looks good for the long weekend' }, { h: 57.8, s: 'Ben', t: 'I’m in. Who’s driving?', id: 'drive' }, { h: 57.6, s: 'Me', t: 'I can take three', re: 'drive', o: { reactions: [{ emoji: '🔥', by: 'Ben' }, { emoji: '🔥', by: 'Aroha' }, { emoji: '❤️', by: 'Priya' }] } }, { h: 57.5, s: 'Priya', t: 'I’ll bring snacks. **Good** snacks.' }, { h: 5, s: 'Ben', t: '', o: { attachments: [pic('Tramping Crew/lake.png', 'The lake'), pic('Tramping Crew/ridge.png', 'The ridge')] } }, { h: 4.9, s: 'Ben', t: 'Scouted the first hut. @Aroha you were right about the lake' }, { h: 4.5, s: 'Aroha', t: 'I am always right about lakes' }]);
  conv('Old Flatmates', { type: 'group', name: 'Old Flatmates', participants: 'Kit, Noor', default_service: 'Messenger' }, [{ h: 24 * 160, s: 'Kit', t: 'Whose casserole dish is this', o: { ai: true } }, { h: 24 * 160 - 1, s: 'Noor', t: 'it’s been two years kit', o: { ai: true } }]);

  put('Drafts/Files/madeup1harbour.png', fs.readFileSync(path.join(root, 'data', 'Attachments/Tramping Crew/lake.png')));      // (nothing uses it until a test's draft does)
  const T = iso(at(18)) + ' 21:05';
  put('Drafts/Maya Lindqvist.md', ['---', 'format: messages-draft/1', 'conversation: Maya Lindqvist', 'platform: Discord', 'markup: messages', '---', '', '# Draft to Maya Lindqvist', '', '## Ideas', '', '### Idea 1 · ' + T + ' · Claude', '> want to call this weekend so you can show me the flat?', '', '### Idea 2 · ' + T + ' · Claude', 'Instead of: version 2, message 2', '> the recipe is *all* in her handwriting, wish me luck', '', '## Comments', '', '### Comment 1 · ' + T + ' · Claude', 'I put the exam first, since she asked twice. Is it right that it went well?', '', '### Comment 2 · ' + T + ' · Claude', 'On: version 2, message 2', 'Is it really tonight? Otherwise leave out when.', '', '## Version 1 · ' + T + ' · Claude', '*First go.*', '', '> exam went well i think!! thank you for asking', '', '## Version 2 · ' + T + ' · You', '*Warmer start.*', '', '> aw i’m so glad 💛 and the exam went *way* better than i thought!!', '', '> recipe is coming tonight, i have to decode my grandma’s handwriting first', ''].join('\n'));
  put('Me.md', '---\nformat: messages/1\ntype: me\nname: Sam\nfull_name: Sam Tane\nbirthday: 1999-03-14\nlocation: Wellington, New Zealand\nwork: Studying geology\nnotes: |\n  Second year at uni. I live with two friends near the harbour, and Dad and Priya are the people I talk to most.\nwriting: |\n  Short messages, mostly lower case. Exclamation marks when I mean them, never “haha”.\n---\n\n# Me (Sam)\n\n## Notes: Things to remember\n\n### 2026-12-20 · Exam results\nOut on the 14th. Don’t bring it up with everyone.\n\n### Allergic to cats\nSo no sleepovers at Jonas’s.\n');
  const soon = 24 * 30;
  fs.writeFileSync(path.join(root, 'prefs.json'), JSON.stringify({ myName: 'Sam', myPhoto: 'Avatars/Me/_me.png', myPhotoV: 1766800000000, layout: 'transcript', messageGap: 105, msgLines: true, msgLineOpacity: 8, dateLineExtra: 20, theme: 'system', emojiStyle: 'match', nameColors: 'plain', clock: '12', autoHideDays: 90, avoidSms: true, voiceRate: 1.25, nudges: true, unread: { 'Maya Lindqvist.md': { n: 2 }, 'Aroha Ngata.md': { n: 2 }, 'Tramping Crew.md': { n: 3 } }, hiddenConvs: {}, replyMarks: {} }));
  return soon;
}
module.exports = { make, iso, pad, still: () => png(900, 506, scene([250, 180, 120], [120, 150, 210], [40, 90, 70], [0.7, 0.3, 0.6])) };
if (require.main === module) { const r = process.argv[2]; make(r); console.log('made', r); }
