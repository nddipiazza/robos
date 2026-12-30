'use strict';
// Small helpers shared by the command-line tools.
const color = process.stdout.isTTY && !process.env.NO_COLOR;
const paint = n => s => (color ? `\x1b[${n}m${s}\x1b[0m` : String(s));
const c = { red: paint(31), green: paint(32), yellow: paint(33), cyan: paint(36), dim: paint(2), bold: paint(1) };

/** parse(['-m','x','--all','a'], {values:['m'], flags:['all']}) -> {_:['a'], m:'x', all:true}. An option in `lists` may be repeated. Unknown options are errors. */
function parse(argv, { values = [], flags = [], lists = [], alias = {} } = {}) {
  const out = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--') { out.rest = argv.slice(i + 1); break; }
    if (!/^--?[a-zA-Z]/.test(a)) { out._.push(a); continue; }
    let [, name, value] = a.match(/^--?([^=]+)(?:=(.*))?$/s);
    name = alias[name] || name;
    if (flags.includes(name) && value === undefined) out[name] = true;
    else if (values.includes(name) || lists.includes(name)) {
      if (value === undefined) value = argv[++i];
      if (value === undefined) fail(`${a} needs a value`);
      if (lists.includes(name)) (out[name] ||= []).push(value); else out[name] = value;
    } else fail(`Unknown option ${a}`);
  }
  return out;
}
class CliError extends Error { constructor(m) { super(m); this.name = 'CliError'; } }
const fail = m => { throw new CliError(m); };
const EXPECTED = new Set(['CliError', 'UserError', 'DocumentError', 'RemoteError', 'ReviewError']);
function main(run) {
  process.stdout.on('error', e => { if (e.code === 'EPIPE') process.exit(0); });
  Promise.resolve().then(run).then(code => { process.exitCode = code || 0; }, e => {
    console.error(EXPECTED.has(e.name) && !process.env.KGRAPHIT_DEBUG ? `${c.red('error:')} ${e.message}` : e.stack);
    process.exitCode = 1;
  });
}
function printIssues(issues) {
  for (const i of issues) console.error(`${i.level === 'error' ? c.red('error') : c.yellow('warning')}  ${c.bold(i.clause)}\n    ${i.message}`);
}
module.exports = { c, parse, fail, main, printIssues };
