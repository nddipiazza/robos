'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { extractSources } = require('../../../robos-graph/lib/source-extractor');
const { scriptImports, pythonImports, goImports, composeServices } = require('../../../robos-graph/lib/source-code');
const { traverseDependencies } = require('../../../robos-graph/lib/relationships');
const { SHACLValidator } = require('../../../robos-graph/lib/shacl-validator');

function scan(t, files) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'source-code-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  for (const [file, text] of Object.entries(files)) { fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true }); fs.writeFileSync(path.join(root, file), text); }
  execFileSync('git', ['-C', root, 'init', '-q']);
  execFileSync('git', ['-C', root, '-c', 'core.autocrlf=false', 'add', '--all'], { stdio: 'ignore' });
  const result = extractSources({ namespace: 'demo', title: 'Demo', sources: [{ id: 'app' }] }, { app: root });
  const nodes = result.document['robos:nodes'], byId = new Map(nodes.map(n => [n['@id'], n]));
  assert.equal(new SHACLValidator().validate(nodes).conforms, true);
  const find = title => nodes.find(n => n['dcterms:title'] === title);
  return {
    result, find, count: result.coverage[0],
    links: (title, predicate = 'robos:imports') => [].concat(find(title)[predicate] || []).map(r => byId.get(r['@id'])['dcterms:title']).sort(),
    impact: title => traverseDependencies(nodes, find(title)['@id'], 9).map(d => d.node['dcterms:title']).sort(),
    warned: code => result.warnings.filter(w => w.code === code),
  };
}

test('changing a shared file reports every file that reaches it', t => {
  const g = scan(t, {
    'src/money.ts': 'export const cents = 1;\n',
    'src/cart.ts': 'import { cents } from "./money.js";\nexport const cart = cents;\n',
    'src/page.tsx': 'import type { X } from "react";\n\nexport * from "./cart";\n',
    'src/index.ts': 'const load = () => import(\'./page\');\n',
    'src/other.ts': 'export const other = 1;\n',
    'test/cart.test.ts': 'import { cart } from "../src/cart";\n',
  });
  assert.deepEqual(g.impact('src/money.ts'), ['src/cart.ts', 'src/index.ts', 'src/page.tsx', 'test/cart.test.ts']);
  assert.deepEqual(g.impact('src/other.ts'), []);
  const [link] = g.find('src/page.tsx')['robos:relationshipEvidence'].filter(r => r.predicate === 'robos:imports');
  assert.equal(link.evidence[0].line, 3);
  assert.equal(g.count.unlinkedImports, 1, 'react is counted, not guessed at');
});

test('imports inside comments, strings, patterns and templates are not imports', () => {
  const names = text => scriptImports(text).map(i => `${i.name}:${i.line}`);
  assert.deepEqual(names([
    '// import a from "./comment"', '/* require("./block") */', 'const s = "import b from \'./string\'";',
    'const t = `import c from "./template"`;', 'const r = /["\'`]/; const d = require("./after-pattern");',
    'const u = `${require("./in-template")} ${`nested ${require(\'./deeper\')}`} require("./not")`;',
    'obj.require("./method"); f(...require("./spread"));', 'import {\n  a,\n} from "./many-lines";', 'export const x = 1\nimport "./bare"',
  ].join('\n')), ['./after-pattern:5', './in-template:6', './deeper:6', './spread:7', './many-lines:10', './bare:12']);
});

test('workspace packages are linked by name and broken paths are reported', t => {
  const g = scan(t, {
    'lib/package.json': '{"name":"@demo/lib","main":"index.js"}', 'lib/index.js': 'module.exports = {};\n',
    'web/app.js': 'require("@demo/lib/part");\nrequire("./gone");\nrequire("../build/out");\n', 'build/out.js': 'x\n',
  });
  assert.deepEqual(g.links('web/app.js'), ['@demo/lib']);
  assert.deepEqual(g.warned('unresolved-source-import').map(w => [w.imported, w.line]), [['./gone', 2]]);
  assert.deepEqual(g.warned('source-import-not-read').map(w => w.target), ['build/out.js'], 'a file the scan skips is named, not silently dropped');
});

test('Python modules resolve through packages, src folders and relative imports', t => {
  const g = scan(t, {
    'src/shop/__init__.py': '', 'src/shop/money.py': 'X = 1\n', 'src/shop/logging.py': 'Y = 1\n',
    'src/shop/cart.py': 'import logging\nfrom .money import X\nfrom . import (\n  logging as log,\n)\n',
    'src/shop/api/__init__.py': '', 'src/shop/api/http.py': '"""\nimport shop.fake\n"""\nfrom ..cart import total  # from .nope import x\nfrom .missing import y\n',
    'tests/test_cart.py': 'import pytest\nfrom shop import cart\n', 'tests/helper.py': 'import shop.money as m, os\n',
  });
  assert.deepEqual(g.links('src/shop/cart.py'), ['src/shop/logging.py', 'src/shop/money.py']);
  const evidence = g.find('src/shop/cart.py')['robos:relationshipEvidence'].find(r => r.predicate === 'robos:imports' && /logging/.test(r.target['@id'])).evidence;
  assert.equal(evidence[0].line, 3, '`import logging` on line 1 is the standard library; `from . import logging` is the sibling');
  assert.deepEqual(g.links('src/shop/api/http.py'), ['src/shop/cart.py']);
  assert.deepEqual(g.warned('unresolved-source-import').map(w => w.imported), ['.missing']);
  assert.deepEqual(g.links('tests/helper.py'), ['src/shop/money.py']);
  assert.deepEqual(g.impact('src/shop/money.py'), ['src/shop/api/http.py', 'src/shop/cart.py', 'tests/helper.py', 'tests/test_cart.py']);
  assert.equal(pythonImports('def f():\n    import a.b\n')[0].line, 2);
});

test('compose services depend on each other and on what they are built from', t => {
  const g = scan(t, {
    'compose.yaml': 'services:\n  api:\n    build: ./api\n    depends_on: [db]\n  worker: # background\n    build:\n      context: worker\n      dockerfile: Dockerfile.prod\n    depends_on:\n      api:\n        condition: service_healthy\n      ghost:\n        condition: service_started\n  web:\n    depends_on:\n    - "api"\n  db:\n    image: postgres\nvolumes:\n  data:\n',
    'api/go.mod': 'module example.test/api\n', 'api/Dockerfile': 'FROM scratch\n', 'worker/Dockerfile.prod': 'FROM scratch\n',
  });
  assert.deepEqual(g.impact('db'), ['api', 'web', 'worker']);
  assert.deepEqual(g.links('api', 'robos:buildDependsOn'), ['api/Dockerfile', 'example.test/api']);
  assert.deepEqual(g.links('worker', 'robos:buildDependsOn'), ['worker/Dockerfile.prod']);
  assert.deepEqual(g.warned('unresolved-compose-dependency').map(w => [w.dependsOn, w.line]), [['ghost', 12]]);
  const link = g.find('worker')['robos:relationshipEvidence'].find(r => r.predicate === 'robos:dependsOn');
  assert.equal(link.evidence[0].line, 10);
  assert.deepEqual(composeServices('services:\n    deep:\n        depends_on:\n            - a\n    a: {}\n').map(s => s.name), ['deep', 'a']);
});

test('Go packages link across folders, modules and generated contracts', t => {
  const g = scan(t, {
    'api/go.mod': 'module example.test/api\n\ngo 1.22\n',
    'api/orders/v1/orders.proto': 'syntax = "proto3";\npackage orders.v1;\noption go_package = "example.test/api/gen/orders;orderspb";\nmessage Order {}\n',
    'api/money/cents.go': '// Package money\npackage money\n\nconst Cents = 1\n', 'api/money/cents_test.go': 'package money\n',
    'api/cart/cart.go': 'package cart\n\nimport (\n\t"fmt"\n\t// "example.test/api/fake"\n\tm "example.test/api/money"\n)\n\nvar s = `import "example.test/api/fake"`\n',
    'api/main.go': 'package main\n\nimport "example.test/api/cart"\nimport pb "example.test/api/gen/orders"\nimport "example.test/api/gone"\n',
    'tool/go.mod': 'module example.test/tool\n', 'tool/main.go': 'package main\n\nimport "example.test/api/money"\n',
    'compose.yaml': 'services:\n  api:\n    build: ./api\n',
  });
  assert.deepEqual(g.links('api/cart/cart.go'), ['example.test/api/money']);
  const reached = g.impact('api/money/cents.go');
  for (const title of ['example.test/api/money', 'api/cart/cart.go', 'api/main.go', 'tool/main.go', 'api']) assert.ok(reached.includes(title), `${title} in ${reached}`);
  assert.ok(!reached.includes('api/money/cents_test.go') && !reached.includes('api/orders/v1/orders.proto'));
  assert.ok(g.impact('api/orders/v1/orders.proto').includes('api/main.go'), 'the contract reaches the code that uses it');
  assert.deepEqual(g.warned('unresolved-source-import'), []);
  assert.deepEqual(goImports('/* import "x" */\r\npackage a\r\n\r\nimport `b/c`\r\nfunc f() { s := "import \\"d\\"" }\r\n'), { packageLine: 2, imports: [{ name: 'b/c', line: 4 }] });
});

test('code that uses a generated client depends on its contract, in every language', t => {
  const g = scan(t, {
    'proto/shop/orders.proto': 'syntax = "proto3";\nmessage Order {}\n', 'proto/shop/user-events.proto': 'syntax = "proto3";\nmessage Event {}\n', 'proto/a/same.proto': 'syntax = "proto3";\n', 'proto/b/same.proto': 'syntax = "proto3";\n',
    'web/gen/shop/orders_pb.ts': 'export {};\n', 'web/client.ts': 'import { Order } from "./gen/shop/orders_pb";\nimport "./gen/b/same_pb.js";\nimport "./gen/same_pb.js";\n',
    'py/worker.py': 'from shop import orders_pb2, user_events_pb2_grpc\nimport b.same_pb2\n',
    'py/orders_pb2.py': '# generated\n', 'py/reader.py': 'import orders_pb2\n',
  });
  assert.deepEqual(g.links('web/client.ts', 'robos:consumesContract'), ['proto/b/same.proto', 'proto/shop/orders.proto'], 'two contracts share a name, so only the one in a matching folder is linked');
  assert.deepEqual(g.warned('unresolved-source-import').map(w => w.imported), ['./gen/same_pb.js']);
  assert.deepEqual(g.links('py/worker.py', 'robos:consumesContract'), ['proto/b/same.proto', 'proto/shop/orders.proto', 'proto/shop/user-events.proto']);
  assert.deepEqual(g.links('py/orders_pb2.py', 'robos:generatedBy'), ['proto/shop/orders.proto']);
  assert.deepEqual(g.links('py/reader.py'), ['py/orders_pb2.py']);
});

test('path aliases follow the nearest tsconfig, what it extends and what it references', t => {
  const g = scan(t, {
    'web/tsconfig.json': '{\n  // solution\n  "files": [], "references": [{ "path": "./tsconfig.app.json" }],\n}\n',
    'web/tsconfig.app.json': '{ "extends": "../tsconfig.base", "compilerOptions": { "paths": { "@/*": ["./gone/*", "./src/*"], "@/ui/*": ["./kit/*"], "exact": ["./src/one.ts"] } } }',
    'tsconfig.base.json': '{ "compilerOptions": { "strict": true } }', 'web/src/one.ts': 'x\n', 'web/src/ui/b.ts': 'x\n', 'web/kit/b.ts': 'x\n',
    'web/src/page.ts': 'import "@/one";\nimport "@/ui/b";\nimport "exact";\nimport "@/missing";\nimport "@scope/library";\n',
    'api/tsconfig.json': '{ "extends": "./base.json", "compilerOptions": {} }', 'api/tsconfig.base.json': '{}', 'api/src/db.ts': 'x\n',
    'lib/jsconfig.json': '{ "compilerOptions": { "baseUrl": "src" } }', 'lib/src/util/a.js': 'x\n', 'lib/src/b.js': 'import "util/a";\nimport "react";\n',
    'plain/c.js': 'import "@/one";\n',
  });
  assert.deepEqual(g.links('web/src/page.ts'), ['web/kit/b.ts', 'web/src/one.ts']);
  assert.deepEqual(g.warned('unresolved-source-import').map(w => [w.path, w.imported, w.line]), [['web/src/page.ts', '@/missing', 4]]);
  assert.deepEqual(g.links('lib/src/b.js'), ['lib/src/util/a.js']);
  assert.deepEqual(g.links('plain/c.js'), [], 'an alias means nothing outside its config');
});

test('a file reaches everything built from its package or its service folder', t => {
  const g = scan(t, {
    'lib/package.json': '{"name":"@demo/lib","main":"index.js"}', 'lib/inner.js': 'x\n', 'lib/inner.test.js': 'x\n', 'web/app.js': 'require("@demo/lib");\n',
    'worker/Dockerfile': 'FROM scratch\n', 'worker/main.py': 'x = 1\n', 'worker/test_main.py': 'x = 1\n', 'Dockerfile': 'FROM scratch\n',
    'compose.yaml': 'services:\n  worker:\n    build: ./worker\n  web:\n    build: ./lib\n    depends_on: [worker]\n  all:\n    build: .\n',
  });
  assert.deepEqual(g.impact('lib/inner.js'), ['@demo/lib', 'web', 'web/app.js']);
  assert.deepEqual(g.impact('lib/inner.test.js'), []);
  assert.deepEqual(g.impact('worker/main.py'), ['web', 'worker']);
  assert.deepEqual(g.warned('compose-build-is-whole-repository').map(w => w.service), ['all']);
});
