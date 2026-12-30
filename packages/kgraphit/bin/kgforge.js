#!/usr/bin/env node
'use strict';
const path = require('node:path');
const readline = require('node:readline');
const { createForge } = require('../lib/forge/server');
const { Forge } = require('../lib/forge/db');
const { home } = require('../lib/core/repo');
const { parse, fail, main } = require('../lib/cli-kit');

const HELP = `kgforge: a home for kgraphit repositories, the way Gitea is one for git.

  kgforge serve [--port 3400] [--host 127.0.0.1] [--data dir] [--registration] [--https]
  kgforge user add <login> [--name "Ada"] [--data dir]     asks for a password (or reads KGFORGE_PASSWORD)

--registration   let visitors create accounts
--https          you run it behind a TLS proxy: use secure cookies and https links`;

const password = () => new Promise(resolve => {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout, terminal: process.stdin.isTTY });
  rl._writeToOutput = t => { if (t.startsWith('Password')) process.stdout.write('Password: '); };
  rl.question('Password: ', a => { rl.close(); console.log(); resolve(a); });
});

main(async () => {
  const [command, ...argv] = process.argv.slice(2);
  if (!command || ['help', '--help', '-h'].includes(command)) return console.log(HELP);
  const args = parse(argv, { values: ['port', 'host', 'data', 'name'], flags: ['registration', 'https'] });
  const data = args.data || path.join(home(), 'forge');
  if (command === 'user') {
    const [verb, login] = args._;
    if (verb !== 'add' || !login) fail('Use: kgforge user add <login>');
    try { await new Forge(data).addUser(login, process.env.KGFORGE_PASSWORD || await password(), { name: args.name }); } catch (e) { if (e.status) fail(e.message); throw e; }
    return console.log(`Added ${login}`);
  }
  if (command !== 'serve') fail(`Unknown command "${command}". Try: kgforge help`);
  const { server } = createForge({ data, registration: args.registration, secureCookies: args.https, log: line => console.log(`${new Date().toISOString()} ${line}`) });
  const port = Number(args.port ?? 3400), host = args.host || '127.0.0.1';
  await new Promise((resolve, reject) => { server.once('error', reject); server.listen(port, host, resolve); }).catch(e => fail(e.code === 'EADDRINUSE' ? `Port ${port} is in use` : e.message));
  console.log(`kgforge is running at http://${host}:${server.address().port}\nRepositories are in ${path.resolve(data)}`);
  return new Promise(() => {});
});
