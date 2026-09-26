// Run from any directory with Node.js: node Tests/SelectionTests.cjs
// Uses synthetic selection objects, never a browser session or clipboard.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../Resources/copy-response.js'), 'utf8');
let checks = 0;
function run(host, options = {}) {
  const anchor = {};
  const selection = options.missing ? null : {
    isCollapsed: options.collapsed || false,
    anchorNode: options.noAnchor ? null : anchor,
    toString: () => options.text ?? '  Yalnızca seçilen metin  '
  };
  const document = {
    documentElement: {contains: node => !options.detached && node === anchor},
    querySelectorAll: () => {throw new Error('Selection copy must not inspect the page');}
  };
  return vm.runInNewContext(source, {location:{hostname:host}, document, window:{getSelection:()=>selection}});
}
function expect(actual, wanted, description) {
  assert.equal(actual, wanted, description);
  checks++;
}
for (const host of ['github.com', 'duck.ai', 'duckduckgo.com', 'mail.google.com']) {
  expect(run(host), 'Yalnızca seçilen metin', host + ': selection copied without page scanning');
  expect(run(host, {collapsed:true}), '', host + ': collapsed selection does not copy inbox/page');
  expect(run(host, {missing:true}), '', host + ': no selection is empty');
  expect(run(host + '.attacker.test'), '', host + ': suffix spoof denied');
  expect(run('not' + host), '', host + ': prefix spoof denied');
}
expect(run('mail.google.com', {detached:true}), '', 'Detached mail selection is not copied');
expect(run('mail.google.com', {noAnchor:true}), '', 'No anchor means no selected content');
expect(run('mail.google.com', {text:'\n  '}), '', 'Whitespace selection is empty');
expect(run('mail.google.com', {text:'Satır 1\nSatır 2 🌍'}), 'Satır 1\nSatır 2 🌍', 'Selection preserves newlines and Unicode');
expect(run('accounts.google.com'), '', 'Google login host is not mail content');
expect(run('example.com'), '', 'Unrelated pages do not expose selection');
console.log(`PASS: ${checks} selection-copy checks`);
