'use strict';
// Does a signed receipt show that exactly this contract passed every spec it contains? The forge asks this on a push, and
// `kgraphit git verify` asks it for a Git host. Neither runs anything: a receipt is what a trusted person claims.
const path = require('node:path');
const { graphDigest } = require('./store');
const { verify } = require('./keys');

/** @param {(key:string)=>string|null} nameOf who a public key belongs to, or null when nobody here trusts it */
function checkReceipt(files, receipt, nameOf, how = 'Run kgbuild test, then push again') {
  const graph = graphDigest(files), no = reason => ({ ok: false, graph, reason });
  if (!receipt) return no(`No receipt for this contract. ${how}`);
  const by = verify(receipt) ? nameOf(receipt.key) : null;
  if (!by) return no('The receipt is not signed by a current member');
  const { body } = receipt, lock = files.get('kgraph.lock')?.clauses[0].body;
  if (body.graph !== graph) return no('The receipt is for another contract');
  if (body.mode !== 'js' || !lock || body.toolchain !== lock.toolchain?.js) return no('The receipt was made with a different toolchain than kgraph.lock pins');
  const want = [...files].filter(([, d]) => d.kind === 'feature').map(([f]) => `//specs:${path.posix.basename(f, '.feature')}`).sort();
  const got = (Array.isArray(body.specs) ? body.specs : []).filter(s => s.passed === true && s.scenarios > 0).map(s => s.label).sort();
  if (!want.length) return no('The contract has no specs, so nothing is proven');
  if (want.join() !== got.join()) return no(`The receipt does not cover every spec (${got.length} of ${want.length})`);
  return { ok: true, graph, by, at: body.at, specs: body.specs, scenarios: body.specs.reduce((n, s) => n + s.scenarios, 0) };
}

module.exports = { checkReceipt };
