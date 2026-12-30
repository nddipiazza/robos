'use strict';
// Gherkin with a closed step vocabulary. There are no step definitions to write: a step either means exactly one thing
// or the contract does not build.
const STEPS = [
  ['call', /^I (?:call|have called) "([\w.]+)"$/, ['operation'], 'I call "orders.place"   (+ table | field | value |)'],
  ['ok', /^it succeeds$/, [], 'it succeeds'],
  ['fails', /^it fails with "([a-z0-9-]+)"$/, ['error'], 'it fails with "not-found"'],
  ['value', /^the result "([\w.]+)" is "(.*)"$/, ['path', 'value'], 'the result "status" is "pending"'],
  ['empty', /^the result "([\w.]+)" is empty$/, ['path'], 'the result "adoptedAt" is empty'],
  ['count', /^the result has (\d+) items?$/, ['count'], 'the result has 3 items'],
  ['has', /^the result includes an item whose "([\w.]+)" is "(.*)"$/, ['path', 'value'], 'the result includes an item whose "name" is "Biscuit"'],
  ['lacks', /^the result has no item whose "([\w.]+)" is "(.*)"$/, ['path', 'value'], 'the result has no item whose "name" is "Biscuit"'],
  ['keep', /^I remember the result "([\w.]+)" as "(\w+)"$/, ['path', 'name'], 'I remember the result "id" as "pet"   (then use {pet})'],
  ['open', /^I (?:open|am on) "(\/[^"]*)"$/, ['path'], 'I open "/pets"', 'ui'],
  ['press', /^I press "([^"]+)"$/, ['label'], 'I press "Adopt Biscuit"', 'ui'],
  ['confirm', /^I confirm$/, [], 'I confirm', 'ui'],
  ['fill', /^I fill in "([^"]+)" with "([^"]*)"$/, ['label', 'value'], 'I fill in "Your name" with "Ada"', 'ui'],
  ['choose', /^I choose "([^"]+)" from "([^"]+)"$/, ['value', 'label'], 'I choose "Cat" from "Species"', 'ui'],
  ['see', /^I see "([^"]+)"$/, ['text'], 'I see "Pending"', 'ui'],
  ['unseen', /^I do not see "([^"]+)"$/, ['text'], 'I do not see "Adopt"', 'ui'],
  ['at', /^I (?:land|end up) on "(\/[^"]*)"$/, ['path'], 'I land on "/orders/{order}"', 'ui'],
];
const VOCABULARY = STEPS.map(s => s[3]);
class GherkinError extends Error { constructor(m) { super(m); this.name = 'GherkinError'; } }

const cells = line => line.trim().replace(/^\||\|$/g, '').split('|').map(c => c.trim());

function readSteps(lines) {
  const steps = [];
  for (const raw of lines) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    if (line.startsWith('|')) {
      const step = steps.at(-1);
      if (!step) throw new GherkinError('a table must follow a step');
      const [k, v, extra] = cells(line);
      if (extra !== undefined || v === undefined) throw new GherkinError(`tables have two columns, field and value: ${line}`);
      (step.table ||= []).push([k, v]);
      continue;
    }
    const m = line.match(/^(Given|When|Then|And|But)\s+(.+)$/);
    if (!m) throw new GherkinError(`cannot read "${line}"`);
    const hit = STEPS.find(([, re]) => re.test(m[2]));
    if (!hit) throw new GherkinError(`no such step: "${m[2]}"\n    Steps you can use:\n${VOCABULARY.map(v => `      ${v}`).join('\n')}`);
    const values = m[2].match(hit[1]).slice(1);
    steps.push({ do: hit[0], ui: hit[4] === 'ui', text: line, ...Object.fromEntries(hit[2].map((n, i) => [n, values[i]])) });
  }
  return steps;
}

/** @returns {{name, id, title, about, background:[], scenarios:[{id, title, steps}]}} */
function readFeature(doc) {
  const [head, ...rest] = doc.clauses;
  const at = (id, fn) => { try { return fn(); } catch (e) { e.clause = e.clause || id; throw e; } };
  const feature = at(head.id, () => {
    const lines = head.body.text.split('\n');
    const f = lines.findIndex(l => /^\s*Feature:/.test(l)), b = lines.findIndex(l => /^\s*Background:/.test(l));
    return {
      name: head.id.slice(5), id: head.id, title: lines[f].replace(/^\s*Feature:\s*/, ''),
      about: lines.slice(f + 1, b < 0 ? undefined : b).map(l => l.trim()).filter(Boolean).join(' '),
      background: b < 0 ? [] : readSteps(lines.slice(b + 1)),
    };
  });
  feature.scenarios = rest.flatMap(({ id, body }) => at(id, () => {
    const lines = body.text.split('\n'), s = lines.findIndex(l => /^\s*Scenario/.test(l));
    const title = lines[s].replace(/^\s*Scenario( Outline)?:\s*/, '');
    if (!/Outline/.test(lines[s])) return [{ id, title, steps: readSteps(lines.slice(s + 1)) }];
    const e = lines.findIndex(l => /^\s*Examples:/.test(l));
    if (e < 0) throw new GherkinError('a Scenario Outline needs Examples');
    const [names, ...rows] = lines.slice(e + 1).filter(l => l.trim().startsWith('|')).map(cells);
    if (!rows?.length) throw new GherkinError('Examples needs a heading row and at least one example');
    return rows.map(row => {
      const fill = t => names.reduce((acc, n, i) => acc.replaceAll(`<${n}>`, row[i]), t);
      return { id, title: `${title} (${row.join(', ')})`, steps: readSteps(lines.slice(s + 1, e).map(fill)) };
    });
  }));
  if (!feature.scenarios.length) throw Object.assign(new GherkinError('a feature needs at least one Scenario'), { clause: head.id });
  return feature;
}

module.exports = { readFeature, VOCABULARY, GherkinError };
