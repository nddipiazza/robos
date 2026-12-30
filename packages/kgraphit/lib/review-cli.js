'use strict';
// kgraphit review: read and write the review of the change you are on.
const fs = require('node:fs');
const path = require('node:path');
const { readJson, writeJson, writeFile } = require('./core/repo');
const documents = require('./core/documents');
const { graphDigest } = require('./core/store');
const review = require('./core/review');
const { c, parse, fail } = require('./cli-kit');

const { short, nameOf, count } = review;
const HELP = `kgraphit review: what was checked in this change, what was found, and what is left

  review [--into main] [--json]         read it. Do this before you look for anything
  review start                          begin a pass. An agent adds:
         --agent <model> --prompt <what it was asked> [--prompt-file <file>] [--extra <more>]...
  review verify "<claim>" --on <clauses> --how "<how you know>"
         without --how it is a point that somebody still has to check
  review issue "<title>" --on <clauses> --when "<input or state, and what goes wrong>"
         [--point <point>] [--minor] [--unlike <issues>]
  review confirm <issue>                you found it too
  review decide <issue> --fixed [--spec <scenario>] --because "<why>"
  review decide <issue> --declined --because "<why>"
  review reopen <issue> --because "<what the decision missed>"
  review finish [--summary "<text>"]    end the pass and commit the review

<clauses> is a list like petstore:Pet,petstore:pets/find`;

const ids = v => (v || []).flatMap(x => x.split(',')).map(x => x.trim()).filter(Boolean);

/** The revision this change started from: where it last met `into`, here or on the forge. */
function baseOf(repo, into) {
  const tips = [repo.ref(`heads/${into}`), repo.ref(`remotes/origin/${into}`)].filter(Boolean);
  if (!tips.length) fail(`There is no branch ${into} to compare with. Name another: --into <branch>`);
  const bases = tips.map(t => repo.head && repo.store.mergeBase(t, repo.head)).filter(Boolean).map(h => [repo.store.revision(h).generation, h]);
  return bases.sort((a, b) => b[0] - a[0])[0]?.[1] || null;
}
function open(repo, into = 'main') {
  const branch = repo.branch || fail('Switch to a branch first');
  if (branch === into) fail(`You are on ${into}. A review belongs to a change, so switch to its branch: kgraphit switch <branch>`);
  return { files: repo.work(), base: repo.files(baseOf(repo, into)), change: review.changeOf(branch), branch, into };
}

const SIGN = { holds: c.green('✓'), settled: c.green('✓'), fixed: c.green('✓'), declined: c.dim('–'), planned: c.yellow('?'), again: c.yellow('?'), issue: c.red('!'), open: c.red('!') };
const pad = (t, by) => String(t).replace(/\n/g, `\n${' '.repeat(by)}`);
const when = at => at.slice(0, 16).replace('T', ' ');
function print(ctx, r) {
  const say = (...x) => console.log(...x), head = t => say(`\n${c.bold(t)}`);
  say(`${c.bold(`Review of ${ctx.branch} into ${ctx.into}`)}\n${r.done ? c.green(review.headline(r)) : review.headline(r)}`);
  if (r.passes.length) head('Passes so far');
  for (const p of r.passes) {
    say(`  ${short(p['@id'])}  ${nameOf(p.by)}, ${when(p.at)}${p.finished ? '' : c.yellow(', not finished')}`);
    if (p.prompt) say(`      asked: ${pad(p.prompt, 13)}`);
    for (const x of p.extra || []) say(`      also:  ${pad(x, 13)}`);
    if (p.finished?.summary) say(`      said:  ${pad(p.finished.summary, 13)}`);
  }
  if (r.points.length) head('Verified, or to be verified');
  for (const { id, node, status, moved, issues } of r.points) {
    say(`  ${SIGN[status]} ${short(id)}\n      ${pad(node.verify, 6)}`);
    if (node.how) say(`      how: ${pad(node.how, 11)}  ${c.dim(`(${nameOf(node.by)})`)}`);
    if (Object.keys(node.on).length) say(`      on:  ${c.dim(Object.keys(node.on).join(', '))}`);
    if (status === 'planned') say(c.yellow('      nobody has checked this yet'));
    if (status === 'again') say(c.yellow(`      look again${moved.length ? `, these changed since: ${moved.join(', ')}` : ': its issue was fixed'}`));
    if (status === 'issue') say(c.red(`      does not hold: ${issues.map(short).join(', ')}`));
  }
  const show = i => {
    const n = i.node, d = n.decision;
    say(`  ${SIGN[i.status]} ${i.id.startsWith(`review:${ctx.change}/`) ? short(i.id) : i.id}${n.minor ? c.dim('  minor') : ''}\n      ${pad(n.title, 6)}\n      when: ${pad(n.when, 12)}\n      on:   ${c.dim(Object.keys(n.on).join(', '))}`);
    say(c.dim(`      raised by ${nameOf(n.by)}${i.also?.length ? `, found again by ${i.also.map(nameOf).join(', ')}` : ''}`));
    for (const e of n.earlier || []) say(`      was ${e.state} by ${nameOf(e.by)}: ${pad(e.because, 6)}\n      reopened by ${nameOf(e.reopened.by)}: ${pad(e.reopened.because, 6)}`);
    if (d) say(`      ${d.state} by ${nameOf(d.by)}: ${pad(d.because, 6)}${d.spec ? c.dim(` (${d.spec})`) : ''}`);
    if (i.status === 'again') say(c.yellow(`      check that this is still right, changed since: ${i.moved.join(', ')}`));
    if (i.status === 'open' && i.moved.length) say(c.yellow(`      may be fixed already, changed since: ${i.moved.join(', ')}`));
    if (i.status === 'open' && !i.inside) say(c.dim('      not part of this change, so it does not hold it up'));
  };
  const group = (title, list) => { if (list.length) { head(title); list.forEach(show); } };
  group('Issues to decide', r.issues.filter(i => ['open', 'again'].includes(i.status)));
  group('Issues that are settled. Do not raise these again', r.issues.filter(i => ['fixed', 'declined'].includes(i.status)));
  group('Turned down before, in other changes to these clauses', r.earlier);
  if (r.left.unseen.length) { head('Changed, and nobody has looked at it'); r.left.unseen.forEach(id => say(`  ${id}`)); }
}
/** What to do next, in the order that gets the review done. */
function next(r, pass) {
  const lines = [];
  if (r.done) { if (r.clauses.length) lines.push('Nothing is left to look at. Only add a point nobody thought of.'); if (pass) lines.push('Then: kgraphit review finish'); return lines; }
  if (r.left.issues.length) lines.push(`Decide ${r.left.issues.map(short).join(', ')}: kgraphit review decide <issue> --fixed | --declined --because "..."`);
  if (r.left.points.length) lines.push(`Check ${r.left.points.map(short).join(', ')}: kgraphit review verify <point> --on <clauses> --how "..."`);
  if (r.left.unseen.length) lines.push('Look at the changed clauses nobody has looked at: kgraphit show <clause>');
  if (!pass && (r.left.points.length || r.left.unseen.length)) lines.unshift('Begin a pass first: kgraphit review start');
  return lines;
}

function run(argv, repository) {
  const verbs = ['start', 'verify', 'issue', 'confirm', 'decide', 'reopen', 'finish', 'help'], verb = verbs.includes(argv[0]) ? argv.shift() : null;
  if (verb === 'help' || argv.some(a => ['--help', '-h'].includes(a))) return console.log(HELP);
  const repo = repository();
  const args = parse(argv, {
    values: { null: ['into'], start: ['agent', 'prompt', 'prompt-file'], verify: ['how'], issue: ['when', 'point'], decide: ['because', 'spec'], reopen: ['because'], finish: ['summary'] }[verb]?.concat('into') || ['into'],
    lists: { start: ['extra'], verify: ['on'], issue: ['on', 'unlike'] }[verb] || [], flags: { null: ['json'], issue: ['minor'], decide: ['fixed', 'declined'] }[verb] || [],
  });
  const mine = path.join(repo.db, 'review.json'), passes = readJson(mine, {}), ctx = open(repo, args.into);
  if (!verb) {
    if (args._.length) fail(`Unknown review command "${args._[0]}". Try: kgraphit review help`);
    const r = review.read(ctx);
    if (args.json) return console.log(JSON.stringify(r, null, 2));
    print(ctx, r);
    const todo = next(r, passes[ctx.change]);
    if (todo.length) console.log(`\n${c.bold('Next')}\n${todo.map(t => `  ${t}`).join('\n')}`);
    return undefined;
  }
  const what = args._[0], active = passes[ctx.change], needs = t => what || fail(`Use: kgraphit review ${verb} ${t}`);
  if (args._.length > 1) fail(`Put the text in quotes: kgraphit review ${verb} "${args._.join(' ')}"`);
  if (['verify', 'issue', 'confirm', 'finish'].includes(verb) && !active) fail('Begin a pass first, so the next reviewer knows who looked and what for: kgraphit review start');
  Object.assign(ctx, { by: active || { name: repo.author.name }, at: process.env.KGRAPHIT_DATE || new Date().toISOString() });
  let id, said;
  if (verb === 'start') {
    if (active) fail(`You are in a pass already (${short(active.pass)}). End it first: kgraphit review finish`);
    if (args.prompt && args['prompt-file']) fail('Use --prompt or --prompt-file, not both');
    ctx.by = { name: repo.author.name, ...(args.agent ? { agent: args.agent } : {}) };
    id = review.start(ctx, { prompt: args['prompt-file'] ? documentText(args['prompt-file']) : args.prompt, extra: args.extra, graph: graphDigest(ctx.files) });
    said = `Pass ${short(id)} has begun`;
  } else if (verb === 'verify') { id = review.verify(ctx, { verify: needs('"<claim>" --on <clauses> --how "<how you know>"'), on: ids(args.on), how: args.how }); said = args.how === undefined ? `To be checked: ${short(id)}` : `Holds: ${short(id)}`; }
  else if (verb === 'issue') { id = review.raise(ctx, { title: needs('"<title>" --on <clauses> --when "<what goes wrong>"'), when: args.when, on: ids(args.on), point: args.point, minor: args.minor, unlike: ids(args.unlike) }); said = `Raised: ${short(id)}`; }
  else if (verb === 'confirm') { id = review.confirm(ctx, needs('<issue>')); said = `Found again: ${short(id)}`; }
  else if (verb === 'decide') {
    if (Boolean(args.fixed) === Boolean(args.declined)) fail('Use --fixed or --declined');
    id = review.decide(ctx, needs('<issue> --fixed | --declined --because "<why>"'), { state: args.fixed ? 'fixed' : 'declined', because: args.because, spec: args.spec }); said = `${args.fixed ? 'Fixed' : 'Declined'}: ${short(id)}`;
  } else if (verb === 'reopen') { id = review.reopen(ctx, needs('<issue> --because "<what it missed>"'), { because: args.because }); said = `Open again: ${short(id)}`; }
  else { id = review.finish(ctx, { summary: args.summary }); said = `Pass ${short(id)} is finished`; }

  const name = review.fileOf(ctx.change), at = path.join(repo.contract, ...name.split('/')), data = documents.render(ctx.files.get(name));
  documents.parse(name, data); // the same check everyone else will make
  writeFile(at, data);
  if (verb === 'start') writeJson(mine, { ...passes, [ctx.change]: { ...ctx.by, pass: id } });
  if (verb === 'finish') { delete passes[ctx.change]; writeJson(mine, passes); }
  console.log(said);
  const r = review.read(ctx);
  if (verb === 'start') return console.log(`\nRead what is known so far, then add to it: kgraphit review`);
  if (verb !== 'finish') return console.log(c.dim(review.headline(r)));
  console.log(review.headline(r));
  const { staged } = repo.status();
  if (repo.merge || staged.some(x => x.file !== name)) return console.log(`Other clauses are staged, so commit it yourself: kgraphit add .kgraph/${name}`);
  repo.add([at]);
  if (repo.status().staged.length) console.log(`Committed as ${repo.commit(`Review ${ctx.branch}: ${count(r.points.length, 'point')}, ${count(r.issues.length, 'issue')}`).slice(0, 10)}. Share it with: kgraphit push`);
  return undefined;
}
function documentText(file) { try { return fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n').trim(); } catch (e) { return fail(`Cannot read ${file} (${e.code})`); } }

module.exports = { run };
