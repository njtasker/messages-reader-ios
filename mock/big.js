'use strict';
/* A made-up archive the size of a real one, for measuring speed: about 60 conversations and 25,000 messages. node mock/big.js <folder> */
const fs = require('fs'), path = require('path');
const F = require('../core/lib/format.js'), { iso, pad } = require('./data.js');
const FIRST = 'Ada Bo Cleo Dev Esme Finn Gia Hugo Ines Jude Kai Lola Milo Nell Otis Pia Quin Remy Sol Tess Uma Vik Wren Xan Yara Zed'.split(' '), LAST = 'Alder Birch Cedar Dune Elm Fern Grove Heath Isle Juniper'.split(' ');
const WORDS = 'the a I you we that this it and but so because when really just maybe always never think know want need love hate found lost made broke fixed cooked walked slept dreamed laughed train garden window kettle bicycle umbrella mountain river library exam recipe weekend tomorrow yesterday tonight morning rain sunshine coffee noodles album chapter cat neighbour ticket jacket'.split(' ');
const TAILS = ['', '', '', '!', '?', '...', ' 😂', ' ❤️', ' haha', '!!'];
module.exports = function big(root) {
  let seed = 7; const rnd = () => ((seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff), pick = (l) => l[Math.floor(rnd() * l.length)];
  const say = () => { const n = rnd() < 0.08 ? 30 + rnd() * 60 : 2 + rnd() * 13, w = []; for (let i = 0; i < n; i++) w.push(pick(WORDS)); let t = w.join(' ') + pick(TAILS); if (rnd() < 0.04) t = t.replace(/ (\w+) /, ' **$1** '); if (rnd() < 0.02) t += ' https://example.com/' + w[0]; if (rnd() < 0.03) t += '\n\n' + pick(WORDS) + ' ' + pick(WORDS); return t; };
  const sizes = [5200, 4500, 4000, 2600, 900, 900, 800, 700, 600, 600, 500, 450]; while (sizes.length < 50) sizes.push(Math.round(6 + 220 * rnd() * rnd()));
  sizes.forEach((n, k) => {
    const first = FIRST[k % FIRST.length], name = first + ' ' + LAST[k % LAST.length] + (k >= 130 ? k : ''), disc = k % 3 !== 2, meta = { first_name: first, surname: LAST[k % LAST.length], default_service: disc ? 'Discord' : 'iMessage', online_only: k % 7 === 1, notes: 'Made up.' };
    if (disc) meta.accounts = 'Discord: ' + first.toLowerCase() + k + ' · ' + (700000000000000000n + BigInt(k)); else meta.phone = '+64 21 555 ' + String(1000 + k);
    const c = F.emptyConversation('contact', meta), end = Date.now() - (2 + k * 9) * 3600000; let last = null;
    const gaps = []; for (let i = 0; i < n; i++) gaps.push((rnd() < 0.7 ? rnd() * 600 : rnd() * 23000) * 1000); let t = end - gaps.reduce((a, b) => a + b, 0);      // (so the last one is recent)
    for (let i = 0; i < n; i++) {
      t += gaps[i]; const d = new Date(t), me = rnd() < 0.5;
      const m = F.newMessage({ date: iso(d), time: pad(d.getHours()) + ':' + pad(d.getMinutes()), sender: me ? 'Me' : first, text: say() });
      if (rnd() < 0.08) m.reactions = [{ emoji: pick(['❤️', '😂', '👍', '🔥']), by: me ? first : 'Me' }];
      if (last && rnd() < 0.06) m.replyTo = last.uid; if (rnd() < 0.02) m.edited = true;
      if (rnd() < 0.03) { m.attachments = [{ kind: 'photo', desc: 'IMG_' + i, file: 'Attachments/' + name + '/IMG_' + i + '.jpg', description: { source: 'Claude', edited: false, text: say() } }]; if (rnd() < 0.5) m.text = ''; }
      c.messages.push(m); last = m;
    }
    fs.writeFileSync(path.join(root, 'data', 'Conversations', name + '.md'), F.serialize(c, { myName: 'Sam' }));
  });
};
if (require.main === module) { const r = process.argv[2]; require('./data.js').make(r); module.exports(r); fs.writeFileSync(path.join(r, 'files.json'), JSON.stringify(fs.readdirSync(path.join(r, 'data', 'Conversations')))); console.log('made', r); }
