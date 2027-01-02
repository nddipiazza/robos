'use strict';

// Links between files and services that the source states literally: compose
// `depends_on` and `build`, and JavaScript, TypeScript, Python and Go imports. Nothing is
// evaluated, so computed imports, injected dependencies and network calls stay unseen.
const path = require('node:path').posix;
const { addRelationship } = require('./source-dependencies');

const SCRIPT = /\.[cm]?[jt]sx?$/, PYTHON = /\.py$/, GO = /\.go$/;
const isCode = file => SCRIPT.test(file) || PYTHON.test(file) || GO.test(file);
const CONFIG = /(^|\/)[jt]sconfig[^/]*\.json$/;
// The names protoc and its plugins give to generated code: orders_pb2.py, orders_pb.ts, orders.pb.go.
const GENERATED = /^(.+?)(?:_pb2(?:_grpc)?|_(?:grpc_)?(?:web_)?pb|_pb_service|_connect(?:web)?|\.pb|_grpc\.pb)$/;
const EXTENSIONS = ['.ts', '.tsx', '.mts', '.cts', '.js', '.jsx', '.mjs', '.cjs', '.d.ts', '.json'];
const lineAt = (text, index) => text.slice(0, index).split('\n').length;
const blank = s => s.replace(/[^\n]/g, ' ');

const CODE_TOKEN = /\/\*[\s\S]*?\*\/|\/\/[^\n]*|(?<=(?:^|[(=:,[!&|?{};>+\n]|\breturn|\btypeof)[ \t]*)\/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n[])+\/[a-z]*|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|[`{}]/g;
const TEMPLATE_TOKEN = /\\[\s\S]|`|\$\{/g;
// Keeps every offset. Comments, patterns and templates go blank and string contents become
// "_", so quoted text never looks like code. Expressions inside a template are still code.
function maskScript(text) {
  const outer = [];
  let out = '', at = 0, depth = 0, inTemplate = false;
  for (;;) {
    const pattern = inTemplate ? TEMPLATE_TOKEN : CODE_TOKEN;
    pattern.lastIndex = at;
    const m = pattern.exec(text), between = text.slice(at, m ? m.index : undefined);
    out += inTemplate ? blank(between) : between;
    if (!m) return out;
    const t = m[0];
    at = pattern.lastIndex;
    if (inTemplate) {
      if (t === '`') { inTemplate = false; depth = outer.pop(); } else if (t === '${') { inTemplate = false; depth = 0; }
      out += blank(t);
    } else if (t[0] === '"' || t[0] === "'") out += t[0] + '_'.repeat(t.length - 2) + t[0];
    else if (t === '{') { depth++; out += t; } else if (t === '`') { outer.push(depth); inTemplate = true; out += ' '; } else if (t === '}') {
      if (depth === 0 && outer.length) { inTemplate = true; out += ' '; } else { depth--; out += t; }
    } else out += blank(t);
  }
}
const SCRIPT_IMPORT = /(?<![\w$]|(?<!\.\.)\.)(?:(?:import|export)\b(?:[^'"`;()]*?\bfrom)?\s*|(?:import|require(?:\.resolve)?)\s*\(\s*)(?:"(_+)"|'(_+)')/dg;
function scriptImports(text) {
  const clean = maskScript(text);
  return [...clean.matchAll(SCRIPT_IMPORT)].map(m => {
    const [from, to] = m.indices[1] || m.indices[2];
    return { name: text.slice(from, to), line: lineAt(text, from) };
  });
}

function pythonImports(text) {
  const clean = text.replace(/"""[\s\S]*?"""|'''[\s\S]*?'''|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|#[^\n]*/g, blank).replace(/\\\r?\n/g, s => ' '.repeat(s.length));
  const found = [];
  for (const m of clean.matchAll(/^[ \t]*(?:import[ \t]+([^\n;]+)|from[ \t]+(\.*)[ \t]*([\w.]*)[ \t]+import[ \t]*(\([^)]*\)|[^\n;]+))/gm)) {
    const line = lineAt(text, m.index + m[0].search(/\S/));
    const names = s => s.replace(/[()]/g, ' ').split(',').map(n => n.trim().split(/\s+as\s+/)[0].trim()).filter(n => /^[\w.]+$|^\*$/.test(n));
    if (m[1]) for (const name of names(m[1])) found.push({ level: 0, module: name, names: [], line });
    else found.push({ level: m[2].length, module: m[3], names: names(m[4]), line });
  }
  return found;
}

function goImports(text) {
  const clean = text.replace(/"(?:\\.|[^"\\\n])*"|`[^`]*`|\/\*[\s\S]*?\*\/|\/\/[^\n]*/g, t => t[0] === '/' ? blank(t) : t);
  const clause = clean.match(/^[ \t]*package[ \t]+\w+/m), end = clean.search(/^(?:func|type|var|const)\b/m);
  const found = [];
  for (const m of (end < 0 ? clean : clean.slice(0, end)).matchAll(/^import\b(?:\s*\([^)]*\)|[^\n]*)/gm)) {
    for (const q of m[0].matchAll(/"([^"\n]+)"|`([^`\n]+)`/g)) found.push({ name: q[1] || q[2], line: lineAt(text, m.index + q.index) });
  }
  return { packageLine: clause ? lineAt(text, clause.index) : 1, imports: found };
}

const jsonc = text => JSON.parse(text.replace(/^\uFEFF/, '')
  .replace(/"(?:\\.|[^"\\])*"|\/\*[\s\S]*?\*\/|\/\/[^\n]*/g, t => t[0] === '"' ? t : ' ')
  .replace(/"(?:\\.|[^"\\])*"|,(?=\s*[}\]])/g, t => t === ',' ? '' : t));

/** Resolves names through `paths` and `baseUrl` of the nearest tsconfig or jsconfig, with relative `extends` and `references`. */
function aliasResolver(configs, tracked) {
  const cache = new Map();
  const read = file => {
    if (cache.has(file)) return cache.get(file);
    cache.set(file, null); // also ends a circular `extends`
    if (!configs.has(file)) return null;
    let data;
    try { data = jsonc(configs.get(file)); } catch { return null; }
    const dir = path.dirname(file), at = name => path.normalize(path.join(dir, name)).replace(/\/$/, '');
    const own = { base: null, paths: null, from: null, references: [] };
    for (const parent of [].concat(data?.extends || [])) {
      if (typeof parent !== 'string' || !/^\.\.?\//.test(parent)) continue;
      const up = read(at(parent)) || read(at(parent) + '.json');
      if (up) Object.assign(own, up.base !== null && { base: up.base }, up.paths && { paths: up.paths, from: up.from });
    }
    const options = data?.compilerOptions || {};
    if (typeof options.baseUrl === 'string') own.base = at(options.baseUrl);
    if (options.paths && typeof options.paths === 'object') { own.paths = options.paths; own.from = dir; }
    own.references = [].concat(data?.references || []).map(r => r?.path).filter(p => typeof p === 'string').map(at);
    cache.set(file, own);
    return own;
  };
  const configsFor = file => {
    for (let dir = path.dirname(file); ; dir = path.dirname(dir)) {
      const found = ['tsconfig.json', 'jsconfig.json'].map(n => path.join(dir, n)).find(f => configs.has(f));
      if (found) {
        const own = read(found);
        if (!own || own.paths || own.base !== null) return [own].filter(Boolean);
        return own.references.map(r => read(r) || read(path.join(r, 'tsconfig.json'))).filter(c => c && (c.paths || c.base !== null));
      }
      if (dir === '.') return [];
    }
  };
  return (file, name) => {
    let matched = false;
    for (const config of configsFor(file)) {
      const patterns = Object.entries(config.paths || {}).map(([pattern, targets]) => {
        const [head, tail] = pattern.split('*');
        if (tail === undefined) return name === pattern && { size: Infinity, star: '', targets };
        return name.length >= head.length + tail.length && name.startsWith(head) && name.endsWith(tail) && { size: head.length, star: name.slice(head.length, name.length - tail.length), targets };
      }).filter(Boolean).sort((a, b) => b.size - a.size);
      if (patterns.length) {
        for (const target of [].concat(patterns[0].targets)) {
          const found = typeof target === 'string' && scriptAt(path.join(config.base ?? config.from, target.replace('*', () => patterns[0].star)), tracked);
          if (found) return { target: found };
        }
        if (patterns[0].size) matched = true;
      } else if (config.base !== null) {
        const found = scriptAt(path.join(config.base, name), tracked);
        if (found) return { target: found };
      }
    }
    return { matched };
  };
}

/** The .proto file that a generated file's name points to, or null when none or several fit. */
function protoFor(generated, protos) {
  const stem = path.basename(generated).replace(/\.d\.ts$|\.(?:[cm]?[jt]sx?|pyi?|go)$/, '').match(GENERATED)?.[1];
  if (!stem) return null;
  const same = protos.filter(p => path.basename(p.file, '.proto').replace(/-/g, '_') === stem.replace(/-/g, '_'));
  const shared = p => { const a = path.dirname(p.file).split('/').reverse(), b = path.dirname(generated).split('/').reverse(); let n = 0; while (n < a.length && a[n] === b[n]) n++; return n; };
  const best = Math.max(...same.map(shared)), closest = same.filter(p => shared(p) === best);
  return closest.length === 1 ? closest[0] : null;
}

const resolveScript = (file, name, tracked) => scriptAt(path.join(path.dirname(file), name), tracked);
function scriptAt(location, tracked) {
  const base = path.normalize(location).replace(/\/$/, '');
  const typed = base.replace(/\.([cm]?)js(x?)$/, '.$1ts$2');
  return [base, ...(typed !== base ? [typed, typed + 'x'] : []), ...EXTENSIONS.map(e => base + e), ...EXTENSIONS.map(e => `${base}/index${e}`)].find(f => tracked.has(f));
}

function resolvePython(file, { level, module, names }, tracked) {
  const moduleAt = (root, dotted) => {
    const base = path.normalize(path.join(root, ...dotted.split('.').filter(Boolean)));
    return [`${base}.py`, path.join(base, '__init__.py')].find(f => tracked.has(f));
  };
  const at = root => {
    const own = names.map(n => n === '*' ? null : moduleAt(root, [module, n].filter(Boolean).join('.')));
    const parent = own.every(Boolean) && own.length ? null : moduleAt(root, module);
    return [...new Set([...own, parent].filter(Boolean))];
  };
  if (level) return { files: at(path.join(path.dirname(file), ...Array(level - 1).fill('..'))) };
  // A package's own folder is not on the import path, so a sibling named like a library is not that library.
  const roots = [];
  for (let dir = path.dirname(file); ; dir = path.dirname(dir)) {
    roots.push(dir, path.join(dir, 'src'));
    if (dir === '.') break;
  }
  const matches = [...new Set(roots)].filter(r => !tracked.has(path.join(r, '__init__.py'))).map(at).filter(f => f.length);
  const ambiguous = new Set(matches.map(m => m.join())).size > 1 && !roots.slice(0, 1).some(r => !tracked.has(path.join(r, '__init__.py')) && at(r).length);
  return ambiguous ? { files: [], ambiguous } : { files: matches[0] || [] };
}

/** Services in a compose file with their literal `depends_on` and `build` values. */
function composeServices(text) {
  const lines = text.split(/\r?\n/).map((raw, i) => ({ text: raw.replace(/\s+#.*$|^\s*#.*$/, '').trimEnd(), line: i + 1 })).filter(l => l.text.trim()).map(l => ({ ...l, indent: l.text.search(/\S/), text: l.text.trim() }));
  const block = at => { let end = at + 1; while (end < lines.length && (lines[end].indent > lines[at].indent || lines[end].indent === lines[at].indent && lines[end].text.startsWith('- '))) end++; return lines.slice(at + 1, end); };
  const children = rows => rows.filter(r => r.indent === rows[0].indent);
  const plain = s => s.trim().replace(/^(["'])(.*)\1$/, '$2');
  const keyOf = row => { const m = row.text.match(/^(["']?)([\w.-]+)\1:(?:\s+(.*))?$/); return m && { key: m[2], value: m[3] || '', line: row.line }; };
  const top = lines.findIndex(l => l.indent === 0 && /^services:$/.test(l.text));
  if (top < 0) return [];
  return children(block(top)).filter(keyOf).map(row => {
    const service = { name: keyOf(row).key, line: row.line, dependsOn: [], build: null };
    for (const field of children(block(lines.indexOf(row)))) {
      const entry = keyOf(field);
      if (!entry) continue;
      const rows = block(lines.indexOf(field));
      if (entry.key === 'depends_on') {
        if (/^\[.*\]$/.test(entry.value)) service.dependsOn.push(...entry.value.slice(1, -1).split(',').map(plain).filter(Boolean).map(name => ({ name, line: field.line })));
        else for (const r of children(rows)) { const name = r.text.startsWith('- ') ? plain(r.text.slice(2)) : keyOf(r)?.key; if (name) service.dependsOn.push({ name, line: r.line }); }
      } else if (entry.key === 'build') {
        if (entry.value) service.build = { context: plain(entry.value), line: field.line };
        else {
          const part = Object.fromEntries(children(rows).map(keyOf).filter(Boolean).map(e => [e.key, e]));
          if (part.context) service.build = { context: plain(part.context.value), dockerfile: part.dockerfile && plain(part.dockerfile.value), line: part.context.line };
        }
      }
    }
    return service;
  });
}

const isTest = file => /(?:\.(?:test|spec)\.[cm]?[jt]sx?|_test\.go|(?:^|\/)test_[^/]+\.py)$/.test(file);
const nearest = (file, folders) => folders.find(f => f === '.' || file.startsWith(f + '/'));

/**
 * Go imports name a folder, so each folder of Go files becomes one node. Repositories are
 * read together because a module may be required from another one.
 * @param {(source: object, item: object, folder: string, name: string, line: number) => object} addNode
 * @returns {Map<string, {nodes: string[], protos: object[], folder?: string, source?: object}>} by import path
 */
function goPackages(sources, addNode) {
  const byPath = new Map();
  const entry = name => { if (!byPath.has(name)) byPath.set(name, { nodes: [], protos: [] }); return byPath.get(name); };
  for (const source of sources) {
    for (const proto of source.protos) {
      const name = proto.text.match(/^\s*option\s+go_package\s*=\s*"([^";]+)/m)?.[1];
      if (name) entry(name).protos.push(proto);
    }
    const roots = new Map([...source.modules].filter(([f]) => path.basename(f) === 'go.mod').map(([f, node]) => [path.dirname(f), node]));
    const folders = [...roots.keys()].sort((a, b) => b.length - a.length);
    const nameOf = folder => { const root = folder === '.' ? roots.has('.') && '.' : nearest(folder + '/', folders); return root ? path.join(roots.get(root)['dcterms:title'], path.relative(root, folder)) : null; };
    for (const file of source.files.filter(f => f.endsWith('.go'))) {
      const name = nameOf(path.dirname(file));
      if (!name) continue;
      const found = entry(name);
      Object.assign(found, { folder: path.dirname(file), source });
      const proto = /\.pb\.go$/.test(file) && protoFor(file, source.protos);
      if (proto && !found.protos.includes(proto)) found.protos.push(proto);
    }
    const made = new Map();
    for (const item of source.code.filter(c => GO.test(c.file) && !isTest(c.file))) {
      const folder = path.dirname(item.file), name = nameOf(folder);
      if (!name) continue;
      const line = goImports(item.text).packageLine;
      if (!made.has(folder)) { made.set(folder, addNode(source, item, folder, name, line)); entry(name).nodes.push(made.get(folder)['@id']); }
      addRelationship(item.node, 'robos:builtInto', made.get(folder)['@id'], item.evidence(line));
    }
  }
  return byPath;
}

/**
 * @param {{repository: string, files: string[], code: object[], compose: object[], protos: object[], configs: Map<string, string>, artifacts: Map<string, object>, modules: Map<string, object>, packages: Map<string, string[]>, go: Map<string, object>, warnings: object[]}} source
 *   code: {file, text, node, evidence}; compose: {file, services, nodes, evidence}; protos: {file, text, contract}
 * @returns {{linkedImports: number, unlinkedImports: number}}
 */
function linkSourceCode({ repository, files, code, compose, protos, configs, artifacts, modules, packages, go, warnings }) {
  const tracked = new Set(files), count = { linkedImports: 0, unlinkedImports: 0 }, alias = aliasResolver(configs, tracked);
  const warn = (code, file, details) => warnings.push({ repository, path: file, code, ...details });
  const link = (item, target, line) => {
    if (!target) { count.unlinkedImports++; return; }
    count.linkedImports++;
    if (target !== item.node['@id']) addRelationship(item.node, 'robos:imports', target, item.evidence(line));
  };
  // Generated code is often excluded or not committed. Its name still says which contract it came from.
  const linkContract = (item, proto, line) => {
    if (!proto) return false;
    count.linkedImports++;
    addRelationship(item.node, 'robos:consumesContract', proto.contract['@id'], item.evidence(line));
    return true;
  };
  for (const { file, contract, evidence } of protos) if (artifacts.has(file)) addRelationship(artifacts.get(file), 'robos:builtInto', contract['@id'], evidence(1));
  const moduleFolders = [...new Set([...modules.keys()].map(path.dirname))].sort((a, b) => b.length - a.length);
  for (const item of code) {
    const origin = protoFor(item.file, protos);
    if (origin) addRelationship(item.node, 'robos:generatedBy', origin.contract['@id'], item.evidence(1));
    // A package is made of its files: whoever depends on it depends on them. Tests are not part of it.
    const folder = !isTest(item.file) && nearest(item.file, moduleFolders);
    if (folder) for (const manifest of GO.test(item.file) ? ['go.mod'] : SCRIPT.test(item.file) ? ['package.json'] : []) {
      const owner = modules.get(path.join(folder, manifest));
      if (owner) addRelationship(item.node, 'robos:builtInto', owner['@id'], item.evidence(1));
    }
    if (GO.test(item.file)) for (const { name, line } of goImports(item.text).imports) {
      const found = go.get(name);
      if (found?.nodes.length === 1) link(item, found.nodes[0], line);
      for (const proto of found?.protos || []) linkContract(item, proto, line);
      if (found?.nodes.length === 1 || found?.protos.length) continue;
      if (found) warn(found.nodes.length ? 'ambiguous-source-import' : 'source-import-not-read', item.file, { imported: name, ...(found.nodes.length ? {} : { target: found.folder }), line });
      link(item, null, line);
    } else if (PYTHON.test(item.file)) for (const found of pythonImports(item.text)) {
      const { files: targets, ambiguous } = resolvePython(item.file, found, tracked);
      const generated = targets.length ? [] : [...found.names.map(n => `${found.module}.${n}`), found.module].map(n => protoFor(n.split('.').filter(Boolean).join('/'), protos)).filter(Boolean);
      if (generated.length) { for (const proto of new Set(generated)) linkContract(item, proto, found.line); continue; }
      if (!targets.length && (ambiguous || found.level)) warn(ambiguous ? 'ambiguous-source-import' : 'unresolved-source-import', item.file, { imported: '.'.repeat(found.level) + found.module, line: found.line });
      for (const target of targets.length ? targets : [null]) link(item, artifacts.get(target)?.['@id'], found.line);
    } else for (const { name, line } of scriptImports(item.text)) {
      if (/^\.\.?(?:\/|$)/.test(name)) {
        const plain = name.replace(/[?#].*$/, ''), target = resolveScript(item.file, plain, tracked);
        if (!artifacts.has(target) && linkContract(item, protoFor(target || path.join(path.dirname(item.file), plain), protos), line)) continue;
        if (!target) warn('unresolved-source-import', item.file, { imported: name, line });
        else if (isCode(target) && !artifacts.has(target)) warn('source-import-not-read', item.file, { imported: name, target, line });
        link(item, artifacts.get(target)?.['@id'], line);
      } else {
        const { target, matched } = alias(item.file, name);
        if (!artifacts.has(target) && linkContract(item, protoFor(target || name, protos), line)) continue;
        if (target) {
          if (isCode(target) && !artifacts.has(target)) warn('source-import-not-read', item.file, { imported: name, target, line });
          link(item, artifacts.get(target)?.['@id'], line);
          continue;
        }
        const owners = packages.get('npm:' + name.split('/').slice(0, name.startsWith('@') ? 2 : 1).join('/')) || [];
        if (matched && !owners.length) warn('unresolved-source-import', item.file, { imported: name, line });
        link(item, owners.length === 1 ? owners[0] : null, line);
      }
    }
  }
  for (const { file, services, nodes, evidence } of compose) {
    const dir = path.dirname(file);
    for (const service of services) {
      const node = nodes.get(service.name);
      for (const { name, line } of service.dependsOn) {
        // An override file may name a service that only its base file declares.
        const siblings = compose.filter(c => c.file !== file && path.dirname(c.file) === dir && c.nodes.has(name));
        const target = nodes.get(name) || (siblings.length === 1 ? siblings[0].nodes.get(name) : null);
        if (target) { if (target !== node) addRelationship(node, 'robos:dependsOn', target['@id'], evidence(line)); } else warn('unresolved-compose-dependency', file, { service: service.name, dependsOn: name, line });
      }
      if (!service.build || /[$:]/.test(service.build.context)) continue;
      const context = path.normalize(path.join(dir, service.build.context)).replace(/\/$/, '');
      const built = [artifacts.get(path.join(context, service.build.dockerfile || 'Dockerfile')), modules.get(path.join(context, 'package.json')), modules.get(path.join(context, 'go.mod'))].filter(Boolean);
      for (const target of built) addRelationship(node, 'robos:buildDependsOn', target['@id'], evidence(service.build.line));
      // Without a package of its own, the service is made from the code in its folder. The whole
      // repository as a build context does not say which part, so that stays a warning.
      const made = [...modules.keys()].some(f => path.dirname(f) === context) ? [] : code.filter(c => !isTest(c.file) && (context === '.' || c.file.startsWith(context + '/')));
      if (context === '.' && made.length) warn('compose-build-is-whole-repository', file, { service: service.name, line: service.build.line });
      else for (const c of made) addRelationship(c.node, 'robos:builtInto', node['@id'], evidence(service.build.line));
      if (!built.length && !made.length) warn('unresolved-compose-build', file, { service: service.name, context, line: service.build.line });
    }
  }
  return count;
}

module.exports = { isCode, CONFIG, goImports, goPackages, scriptImports, pythonImports, composeServices, linkSourceCode };
