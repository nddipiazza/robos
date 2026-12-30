'use strict';
// The part of the Remote Execution API (REAPI v2) that kgbuild and kgworker speak, and a small protobuf codec for it.
// Field numbers are from bazelbuild/remote-apis remote_execution.proto and googleapis longrunning/rpc.
//   name: [number, type]      type is a scalar or another message; [type] means repeated
const M = {
  Digest: { hash: [1, 'string'], size: [2, 'int'] },
  Duration: { seconds: [1, 'int'], nanos: [2, 'int'] },
  Timestamp: { seconds: [1, 'int'], nanos: [2, 'int'] },
  Status: { code: [1, 'int'], message: [2, 'string'] },
  Any: { type: [1, 'string'], value: [2, 'bytes'] },
  SemVer: { major: [1, 'int'], minor: [2, 'int'] },
  Pair: { name: [1, 'string'], value: [2, 'string'] },
  Platform: { properties: [1, ['Pair']] },
  Action: { command: [1, 'Digest'], root: [2, 'Digest'], timeout: [6, 'Duration'], doNotCache: [7, 'bool'], platform: [10, 'Platform'] },
  Command: { args: [1, ['string']], env: [2, ['Pair']], outputFiles: [3, ['string']], platform: [5, 'Platform'], cwd: [6, 'string'], outputPaths: [7, ['string']] },
  FileNode: { name: [1, 'string'], digest: [2, 'Digest'], executable: [4, 'bool'] },
  DirectoryNode: { name: [1, 'string'], digest: [2, 'Digest'] },
  Directory: { files: [1, ['FileNode']], directories: [2, ['DirectoryNode']], symlinks: [3, ['bytes']] },
  OutputFile: { path: [1, 'string'], digest: [2, 'Digest'], executable: [4, 'bool'], contents: [5, 'bytes'] },
  Metadata: { worker: [1, 'string'], queued: [2, 'Timestamp'], start: [7, 'Timestamp'], end: [8, 'Timestamp'] },
  ActionResult: { files: [2, ['OutputFile']], exitCode: [4, 'int'], stdout: [5, 'bytes'], stdoutDigest: [6, 'Digest'], stderr: [7, 'bytes'], stderrDigest: [8, 'Digest'], metadata: [9, 'Metadata'] },
  ExecuteRequest: { instance: [1, 'string'], skipCache: [3, 'bool'], action: [6, 'Digest'], digestFunction: [9, 'int'] },
  ExecuteResponse: { result: [1, 'ActionResult'], cached: [2, 'bool'], status: [3, 'Status'], message: [5, 'string'] },
  Operation: { name: [1, 'string'], metadata: [2, 'Any'], done: [3, 'bool'], error: [4, 'Status'], response: [5, 'Any'] },
  OperationMetadata: { stage: [1, 'int'], action: [2, 'Digest'] },
  FindMissingRequest: { instance: [1, 'string'], digests: [2, ['Digest']], digestFunction: [3, 'int'] },
  FindMissingResponse: { missing: [2, ['Digest']] },
  Blob: { digest: [1, 'Digest'], data: [2, 'bytes'] },
  UpdateRequest: { instance: [1, 'string'], blobs: [2, ['Blob']], digestFunction: [5, 'int'] },
  UpdateOne: { digest: [1, 'Digest'], status: [2, 'Status'] },
  UpdateResponse: { responses: [1, ['UpdateOne']] },
  ReadRequest: { instance: [1, 'string'], digests: [2, ['Digest']], digestFunction: [4, 'int'] },
  ReadOne: { digest: [1, 'Digest'], data: [2, 'bytes'], status: [3, 'Status'] },
  ReadResponse: { responses: [1, ['ReadOne']] },
  GetResultRequest: { instance: [1, 'string'], action: [2, 'Digest'], digestFunction: [6, 'int'] },
  CapabilitiesRequest: { instance: [1, 'string'] },
  Capabilities: { cache: [1, 'CacheCapabilities'], execution: [2, 'ExecutionCapabilities'], low: [4, 'SemVer'], high: [5, 'SemVer'] },
  CacheCapabilities: { functions: [1, ['int']], maxBatch: [4, 'int'] },
  ExecutionCapabilities: { function: [1, 'int'], enabled: [2, 'bool'], functions: [5, ['int']] },
  Tool: { name: [1, 'string'], version: [2, 'string'] },
  RequestMetadata: { tool: [1, 'Tool'], action: [2, 'string'], invocation: [3, 'string'], mnemonic: [5, 'string'], target: [6, 'string'] },
};
const SHA256 = 1;

function varint(out, n) {
  let v = BigInt.asUintN(64, BigInt(n));
  do { const b = Number(v & 127n); v >>= 7n; out.push(v ? b | 128 : b); } while (v);
}
/** Fields go out in number order and defaults are left out, so equal messages have equal bytes (and digests). */
function encode(name, value) {
  const parts = [];
  const put = (n, wire, write) => { const head = []; varint(head, (n << 3) | wire); write(head); };
  const one = (n, type, v, keep) => {
    if (type === 'int' || type === 'bool') { if (Number(v) || keep) put(n, 0, h => { varint(h, Number(v)); parts.push(Buffer.from(h)); }); return; }
    const data = type === 'string' || type === 'bytes' ? Buffer.from(v) : encode(type, v);
    if (data.length || keep) put(n, 2, h => { varint(h, data.length); parts.push(Buffer.from(h), data); });
  };
  for (const [key, [n, type]] of Object.entries(M[name]).sort((a, b) => a[1][0] - b[1][0])) {
    const v = value[key];
    if (v === undefined || v === null) continue;
    if (Array.isArray(type)) v.forEach(x => one(n, type[0], x, true)); else one(n, type, v, !['int', 'bool', 'string', 'bytes'].includes(type));
  }
  return Buffer.concat(parts);
}
function decode(name, buffer) {
  const out = {}, byNumber = {};
  for (const [key, [n, type]] of Object.entries(M[name])) { byNumber[n] = [key, type]; if (Array.isArray(type)) out[key] = []; else if (type === 'int') out[key] = 0; else if (type === 'bool') out[key] = false; else if (type === 'string') out[key] = ''; }
  let at = 0;
  const number = () => { let v = 0n, shift = 0n; for (;;) { if (at >= buffer.length || shift > 63n) throw new Error('Malformed message'); const b = buffer[at++]; v |= BigInt(b & 127) << shift; if (b < 128) return Number(BigInt.asIntN(64, v)); shift += 7n; } };
  while (at < buffer.length) {
    const tag = number(), wire = tag & 7, [key, type] = byNumber[tag >>> 3] || [], base = Array.isArray(type) ? type[0] : type;
    let v;
    if (wire === 0) v = number();
    else if (wire === 2) { const n = number(); if (n < 0 || at + n > buffer.length) throw new Error('Malformed message'); v = buffer.subarray(at, at + n); at += n; }
    else if (wire === 1 || wire === 5) { at += wire === 1 ? 8 : 4; continue; }
    else throw new Error('Malformed message');
    if (!key) continue; // a field this version does not use
    if (wire === 2 && base === 'int') { const end = at; at -= v.length; while (at < end) out[key].push(number()); continue; } // packed
    if ((wire === 0) !== (base === 'int' || base === 'bool')) throw new Error('Malformed message');
    const x = base === 'bool' ? Boolean(v) : base === 'string' ? v.toString('utf8') : base === 'int' || base === 'bytes' ? v : decode(base, v);
    if (Array.isArray(type)) out[key].push(x); else out[key] = x;
  }
  return out;
}

const V2 = '/build.bazel.remote.execution.v2.';
const RPC = { // name: [path, request, response]
  capabilities: [`${V2}Capabilities/GetCapabilities`, 'CapabilitiesRequest', 'Capabilities'],
  missing: [`${V2}ContentAddressableStorage/FindMissingBlobs`, 'FindMissingRequest', 'FindMissingResponse'],
  update: [`${V2}ContentAddressableStorage/BatchUpdateBlobs`, 'UpdateRequest', 'UpdateResponse'],
  read: [`${V2}ContentAddressableStorage/BatchReadBlobs`, 'ReadRequest', 'ReadResponse'],
  result: [`${V2}ActionCache/GetActionResult`, 'GetResultRequest', 'ActionResult'],
  execute: [`${V2}Execution/Execute`, 'ExecuteRequest', 'Operation'],
};
const frame = data => { const head = Buffer.alloc(5); head.writeUInt32BE(data.length, 1); return Buffer.concat([head, data]); };
/** Split a stream of gRPC frames into messages. */
function deframer(onMessage, limit = 64 << 20) {
  let rest = Buffer.alloc(0);
  return chunk => {
    rest = rest.length ? Buffer.concat([rest, chunk]) : chunk;
    while (rest.length >= 5) {
      const n = rest.readUInt32BE(1);
      if (rest[0] || n > limit) throw new Error('Unsupported message');
      if (rest.length < 5 + n) return;
      onMessage(rest.subarray(5, 5 + n)); rest = rest.subarray(5 + n);
    }
  };
}
module.exports = { encode, decode, RPC, SHA256, frame, deframer };
