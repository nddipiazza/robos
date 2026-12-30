#!/usr/bin/env node
'use strict';
const os = require('node:os');
const path = require('node:path');
const { createWorker } = require('../lib/remote/server');
const { c, parse, fail, main } = require('../lib/cli-kit');

const HELP = `kgworker: build and test for others. It speaks the Remote Execution API (REAPI v2), like a Bazel cluster.

  kgworker serve [--port 8980] [--jobs N] [--data folder] [--name label]

Then, on any machine:  kgbuild test --remote grpc://127.0.0.1:8980

It listens on this machine only. To let others in, set a token and add --host 0.0.0.0:
  KGWORKER_TOKEN=<secret> kgworker serve --host 0.0.0.0     put it behind a TLS proxy; tokens need grpcs://`;

main(async () => {
  const [command, ...argv] = process.argv.slice(2);
  if (!command || ['help', '--help', '-h'].includes(command)) return console.log(HELP);
  if (command !== 'serve') fail(`Unknown command "${command}". Try: kgworker help`);
  const args = parse(argv, { values: ['port', 'jobs', 'data', 'host', 'name'] });
  const host = args.host || '127.0.0.1', port = Number(args.port ?? 8980), jobs = args.jobs === undefined ? undefined : Number(args.jobs), token = process.env.KGWORKER_TOKEN || '';
  if (!Number.isInteger(port) || port < 0 || port > 65535) fail('--port must be a port number');
  if (jobs !== undefined && !(Number.isInteger(jobs) && jobs > 0)) fail('--jobs must be a positive number');
  if (!['127.0.0.1', 'localhost', '::1'].includes(host) && token.length < 16) fail('A worker runs programs for whoever can reach it. Set KGWORKER_TOKEN (16 characters or more) before using --host');
  const server = createWorker({ jobs, token, name: args.name, dir: path.resolve(args.data || path.join(os.homedir(), '.cache', 'robos', 'kgworker')),
    log: e => console.log(`${e.error || e.exitCode ? c.red('failed') : c.green('ran   ')}  ${(e.target || 'action').padEnd(24)} ${c.dim(e.error || e.worker)}`) });
  await new Promise((r, x) => { server.once('error', x); server.listen(port, host, r); });
  console.log(`kgworker is ready at grpc://${host.includes(':') ? `[${host}]` : host}:${server.address().port}`);
  return new Promise(() => {});
});
