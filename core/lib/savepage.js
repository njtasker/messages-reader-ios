/* How a saved page looks: the same as the PC app’s (savepage.js there). */
var PAGE_CSS = `
:root { color-scheme: light; }
* { box-sizing: border-box; }
body { margin: 0; background: #fff; color: #18181b; font: 16px/1.5 -apple-system, "Segoe UI Variable Text", "Segoe UI", system-ui, sans-serif; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
main { max-width: 720px; margin: 0 auto; padding: 40px 24px 80px; }
h1 { font-size: 26px; margin: 0; } .range { color: #6b6b73; margin: 2px 0 0; }
h2 { font-size: 15px; margin: 34px 0 10px; padding-bottom: 5px; border-bottom: 1px solid #dcdce1; break-after: avoid; }
.g { margin: 14px 0; } .who { font-weight: 650; break-after: avoid; } .who span, .t { font-weight: 400; font-size: 12.5px; color: #77777f; margin-left: 6px; }
.g.me .who { color: #1f5fbf; }
.m { margin: 3px 0; break-inside: avoid; overflow-wrap: anywhere; } .x { white-space: pre-wrap; } .big { font-size: 34px; line-height: 1.25; }
.re { font-size: 13px; color: #6b6b73; border-left: 3px solid #dcdce1; padding-left: 8px; margin: 5px 0 1px; }
.p { display: block; max-width: min(100%, 420px); max-height: 480px; border-radius: 8px; margin: 4px 0; } .a, .s, .r { font-size: 13px; color: #6b6b73; }
.call { margin: 12px 0; font-size: 14px; color: #4a4a52; } .gone { opacity: .6; }
.e { display: inline-block; width: 1.25em; height: 1.25em; vertical-align: -.25em; object-fit: contain; }
a { color: #1f5fbf; } .mention { color: #1f5fbf; } .q-link { text-decoration: underline; }
.md-quote { border-left: 3px solid #dcdce1; padding-left: 9px; } .md-code, .md-pre { font-family: Consolas, monospace; font-size: .9em; background: #f3f3f5; border-radius: 4px; padding: 0 4px; }
.md-spoiler { background: #ececf0; border-radius: 4px; } .md-h1, .md-h2, .md-h3 { font-weight: 700; }
footer { margin-top: 40px; font-size: 12.5px; color: #8a8a92; }
@media print { main { padding: 0; max-width: none; } }
`;
