#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const { SDLCKnowledgeGraphStore } = require('../lib/graph-store');
const { SHACLValidator } = require('../lib/shacl-validator');

function parseArgs(args) {
  const parsed = { _: [], flags: {} };
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg.startsWith('--')) {
      const key = arg.slice(2);
      if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        parsed.flags[key] = args[++i];
      } else {
        parsed.flags[key] = true;
      }
    } else if (arg.startsWith('-') && arg.length === 2) {
      const key = arg.slice(1);
      if (i + 1 < args.length && !args[i + 1].startsWith('-')) {
        parsed.flags[key] = args[++i];
      } else {
        parsed.flags[key] = true;
      }
    } else {
      parsed._.push(arg);
    }
  }
  return parsed;
}

function printHelp() {
  console.log(`
RobOS Knowledge Graph CLI (kgraph)
Usage: kgraph <command> [arguments] [options]

Commands:
  init | inspect | context      Work with an external graph (requires --graph-root)
  propose --file <json>          Preview import or {edits: [...]} refinement
                                 Options: --mode import|refine|replace, --output <proposal>
  apply --file <proposal>        Validate and apply against the expected revision
  recover                       Complete an interrupted write
  sources [--file <json>]        Show or set where this machine keeps each cited repository
  verify                        Check every citation in the graph against those sources
  compact                       Shorten revisions that older versions saved as full copies

  Citations are compared with the cited files. --sources <json> names the checkouts for
  one command; --allow-unverified accepts ones this machine has no checkout for.

Global: --graph-root <workspace> (or ROBOS_GRAPH_ROOT), --require-evidence
  search <query>                 Full-text and semantic search across all packages
                                 Options: --type <type>, --package <pkg>, --team <team>, --engine <luxir|memory|semantic>, --json
                                 semantic needs API mode and semantic search on in RobOS Preferences

  index                          Index or re-index Knowledge Graph nodes into hybrid search engine
                                 Options: --engine <luxir|memory>, --json

  get <node-id>                  Inspect node details, incoming/outgoing reference counts
                                 Options: --json

  insert [json-string]           Propose a new node
                                 Options: --file <path>, or --id, --type, --title and --package
  update <node-id> [json-patch]  Propose new property values on a node
                                 Options: --file <path>, --set <key=value>
  delete <node-id>               Propose removing a node
                                 Options: --cascade (also removes references to it)

  These three write a proposal and show the change. The graph changes when you apply it.
  Options for all: --output <proposal>, --allow-uncited, --json

  query                          Query nodes by graph filters or path traversal
                                 Options: --type <type>, --package <pkg>, --depends-on <id>,
                                          --path-from <id> --path-to <id>, --json

  impact <node-id>               Trace upstream/downstream blast radius and dependent nodes
                                 Options: --depth <n> (default 3), --json

  validate [package-id]          Run W3C SHACL shape validation across packages
                                 Options: --strict, --json

  diff [branch]                  Compare the graph on a Git branch, or the files on disk, with main
                                 Options: --base <branch> (default main), --json

  export                         Export graph or package to standard semantic formats
                                 Options: --format <jsonld|ttl|nt> (default jsonld),
                                          --package <pkg>, --output <file>

  visualize [id-or-package]      Generate Mermaid diagram code or component dependency trees
                                 Options: --direction <TD|LR>, --max-nodes <n>, --output <file>

Examples:
  kgraph search "orders" --type robos:Microservice
  kgraph get "urn:robos:service:orders-api"
  kgraph impact "urn:robos:service:auth-service" --depth 2
  kgraph validate services
  kgraph visualize services --direction TD
`);
}

async function main() {
  const rawArgs = process.argv.slice(2);
  if (rawArgs.length === 0 || rawArgs.includes('--help') || rawArgs.includes('-h') || rawArgs[0] === 'help') {
    printHelp();
    process.exit(0);
  }

  const { _, flags } = parseArgs(rawArgs);
  const command = _[0];

  const { workspaceCommand, editCommand, branchDiffCommand, COMMANDS, EDITS } = require('../lib/workspace-commands');
  if (COMMANDS.has(command) || EDITS.has(command) || command === 'diff') {
    try {
      if (EDITS.has(command)) editCommand(command, _.slice(1), flags);
      else if (command === 'diff' && !flags.file) branchDiffCommand(_[1], flags);
      else workspaceCommand(command, flags);
    }
    catch (error) { console.error(JSON.stringify({ error: error.message })); process.exitCode = 1; }
    return;
  }

  const store = new SDLCKnowledgeGraphStore({ graphRoot: flags['graph-root'] });
  const isJson = flags.json === true;

  try {
    switch (command) {
      case 'search':
      case 'find':
      case 's': {
        const query = _[1] || flags.query || '';
        let results;
        if (flags.engine === 'semantic') {
          const res = await store.semanticSearchNodes(query, {
            type: flags.type,
            package: flags.package || flags.pkg,
            ownerTeam: flags['owner-team'] || flags.team,
          });
          if (res.note && !isJson) console.error(`ℹ ${res.note}`);
          results = res.results.map(r => (r.score === null ? r.node : { ...r.node, 'robos:score': r.score }));
        } else if (flags.engine === 'luxir') {
          results = await store.searchWithLuxir(query, {
            type: flags.type,
            package: flags.package || flags.pkg,
            ownerTeam: flags['owner-team'] || flags.team,
          });
        } else {
          results = store.searchNodes(query, {
            type: flags.type,
            package: flags.package || flags.pkg,
            ownerTeam: flags['owner-team'] || flags.team,
          });
        }

        if (isJson) {
          console.log(JSON.stringify(results, null, 2));
        } else {
          console.log(`\n🔍 Found ${results.length} Knowledge Graph node(s) matching "${query}":\n`);
          for (const node of results) {
            const types = Array.isArray(node['@type']) ? node['@type'].join(', ') : (node['@type'] || 'Node');
            const pkg = store.packageManager.nodeToPackage.get(node['@id']) || node['robos:package'] || 'core';
            console.log(`  • \x1b[36m${node['@id']}\x1b[0m`);
            console.log(`    Title:   ${node['dcterms:title'] || 'Untitled'}`);
            console.log(`    Type:    ${types}`);
            console.log(`    Package: ${pkg}`);
            if (node['dcterms:description']) {
              console.log(`    Desc:    ${node['dcterms:description']}`);
            }
            console.log('');
          }
        }
        break;
      }

      case 'index':
      case 'reindex': {
        const engine = flags.engine || 'luxir';
        if (engine === 'luxir') {
          console.log(`\n⚡ Indexing Knowledge Graph nodes into Luxir search engine...`);
          const res = await store.reindexToLuxir();
          if (isJson) {
            console.log(JSON.stringify(res, null, 2));
          } else if (res.ok) {
            console.log(`\x1b[32m✔ Successfully indexed ${res.totalDocs} nodes into Luxir index "${store.luxirIndexer.indexName}".\x1b[0m\n`);
          } else if (res.offline) {
            console.log(`\x1b[33mℹ Luxir server is offline or unreachable at ${store.luxirIndexer.endpoint}.\x1b[0m`);
            console.log(`  Formatted ${res.totalDocs} Knowledge Graph documents ready for indexing when Luxir is started.\n`);
          } else {
            console.error(`\x1b[31m✖ Failed to index nodes into Luxir: ${res.error}\x1b[0m\n`);
          }
        } else {
          console.log(`Reindexed ${store.parser.nodes.length} nodes using in-memory store.`);
        }
        break;
      }

      case 'get':
      case 'inspect':
      case 'show': {
        const id = _[1] || flags.id;
        if (!id) {
          console.error('Error: Node ID required. Usage: kgraph get <node-id>');
          process.exit(1);
        }
        const node = store.getNode(id);
        if (!node) {
          console.error(`Error: Node not found in Knowledge Graph: ${id}`);
          process.exit(1);
        }

        const outbound = Array.from(store.parser.outgoingRefs.get(id) || []);
        const inbound = Array.from(store.parser.incomingRefs.get(id) || []);
        const pkg = store.packageManager.nodeToPackage.get(id) || node['robos:package'] || 'core';

        if (isJson) {
          console.log(JSON.stringify({ ...node, _package: pkg, _inboundRefs: inbound, _outboundRefs: outbound }, null, 2));
        } else {
          console.log(`\n📄 Node: \x1b[36m${node['@id']}\x1b[0m`);
          console.log(`  Package:     ${pkg}`);
          console.log(`  Title:       ${node['dcterms:title'] || 'Untitled'}`);
          console.log(`  Type:        ${Array.isArray(node['@type']) ? node['@type'].join(', ') : node['@type']}`);
          if (node['dcterms:description']) {
            console.log(`  Description: ${node['dcterms:description']}`);
          }
          console.log(`  Outbound References (${outbound.length}):`);
          for (const ref of outbound) console.log(`    → ${ref}`);
          console.log(`  Inbound References  (${inbound.length}):`);
          for (const ref of inbound) console.log(`    ← ${ref}`);
          console.log('');
        }
        break;
      }

      case 'query': {
        if (flags['path-from'] && flags['path-to']) {
          const pathRes = store.findPath(flags['path-from'], flags['path-to'], Number(flags['max-depth'] || 6));
          if (isJson) {
            console.log(JSON.stringify(pathRes, null, 2));
          } else if (pathRes) {
            console.log(`\n🛤️ Path found between ${flags['path-from']} and ${flags['path-to']} (${pathRes.length - 1} hops):\n`);
            for (let i = 0; i < pathRes.length; i++) {
              console.log(`  [${i + 1}] ${pathRes[i].id} (${pathRes[i].node ? pathRes[i].node['dcterms:title'] || '' : ''})`);
            }
            console.log('');
          } else {
            console.log(`No direct reference path found between ${flags['path-from']} and ${flags['path-to']}.`);
          }
          return;
        }

        const filter = {};
        if (flags.type) filter.type = flags.type;
        if (flags.package) filter.package = flags.package;
        if (flags.search) filter.search = flags.search;

        let results = store.query(filter);
        if (flags['depends-on']) {
          const dependents = new Set(store.findDependents(flags['depends-on'], Number(flags.depth || 1)).dependents.map(d => d.node['@id']));
          results = results.filter(n => dependents.has(n['@id']));
        }
        if (isJson) {
          console.log(JSON.stringify(results, null, 2));
        } else {
          console.log(`\n🔍 Query returned ${results.length} node(s):\n`);
          for (const n of results) {
            console.log(`  • ${n['@id']} - ${n['dcterms:title'] || 'Untitled'}`);
          }
          console.log('');
        }
        break;
      }

      case 'impact':
      case 'blast-radius':
      case 'deps': {
        const id = _[1] || flags.id;
        if (!id) {
          console.error('Error: Node ID required. Usage: kgraph impact <node-id>');
          process.exit(1);
        }
        const depth = Number(flags.depth || 3);
        const blast = store.findDependents(id, depth);

        if (isJson) {
          console.log(JSON.stringify(blast, null, 2));
        } else {
          console.log(`\n💥 Impact Analysis & Blast Radius for \x1b[36m${id}\x1b[0m:`);
          console.log(`   Direct & Transitive Dependents: ${blast.blastRadiusCount} (Max Depth: ${depth})\n`);
          for (const dep of blast.dependents || []) {
            console.log(`  • [Depth ${dep.depth}] \x1b[33m${dep.node['@id']}\x1b[0m (${dep.node['dcterms:title'] || 'Untitled'}) via ${dep.via}`);
          }
          console.log('');
        }
        break;
      }

      case 'validate':
      case 'check':
      case 'lint': {
        const pkgId = _[1] || flags.package;
        const res = store.validate();

        if (isJson) {
          console.log(JSON.stringify(res, null, 2));
        } else if (res.conforms) {
          console.log(`\x1b[32m✔ Knowledge Graph passes 100% of W3C SHACL shape constraints (0 violations).\x1b[0m`);
        } else {
          console.error(`\x1b[31m❌ Knowledge Graph validation failed with ${res.results ? res.results.length : 0} violation(s):\x1b[0m`);
          for (const v of res.results || []) {
            console.error(`  - [${v.severity || 'Violation'}] ${v.resultMessage || v.message} (FocusNode: ${v.focusNode})`);
          }
          process.exit(1);
        }
        if (!res.conforms) process.exitCode = 1;
        break;
      }

      case 'export': {
        const fmt = flags.format || 'jsonld';
        const pkgId = flags.package || flags.pkg || null;
        const exported = store.exportGraph(fmt, pkgId);

        if (flags.output || flags.out) {
          const outPath = path.resolve(flags.output || flags.out);
          fs.writeFileSync(outPath, exported, 'utf8');
          console.log(`\x1b[32m✔ Exported Knowledge Graph to ${outPath} (${fmt})\x1b[0m`);
        } else {
          console.log(exported);
        }
        break;
      }

      case 'visualize':
      case 'viz':
      case 'mermaid': {
        const target = _[1] || flags.id || flags.package || null;
        let rootId = null;
        let packageId = null;
        if (target) {
          if (target.startsWith('urn:')) {
            rootId = target;
          } else {
            packageId = target;
          }
        }
        const direction = flags.direction || 'TD';
        const maxNodes = Number(flags['max-nodes'] || 40);
        const mermaid = store.generateMermaidGraph({ rootId, packageId, direction, maxNodes });

        if (flags.output || flags.out) {
          const outPath = path.resolve(flags.output || flags.out);
          fs.writeFileSync(outPath, mermaid, 'utf8');
          console.log(`\x1b[32m✔ Generated Mermaid diagram saved to ${outPath}\x1b[0m`);
        } else {
          console.log(mermaid);
        }
        break;
      }

      default:
        console.error(`Unknown command: ${command}`);
        printHelp();
        process.exit(1);
    }
  } catch (err) {
    console.error(`\x1b[31mError executing kgraph ${command}: ${err.message}\x1b[0m`);
    if (process.env.DEBUG) console.error(err.stack);
    process.exit(1);
  }
}

main();
