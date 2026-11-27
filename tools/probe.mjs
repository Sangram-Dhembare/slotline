import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

// --- Base58 Encoding/Decoding ---
const B58_CHARS = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
const B58_MAP = new Uint8Array(256).fill(255);
for (let i = 0; i < B58_CHARS.length; i++) {
  B58_MAP[B58_CHARS.charCodeAt(i)] = i;
}

export function bs58Encode(buf) {
  if (buf.length === 0) return '';
  let zeroes = 0;
  while (zeroes < buf.length && buf[zeroes] === 0) zeroes++;
  const digits = [0];
  for (let i = zeroes; i < buf.length; i++) {
    let carry = buf[i];
    for (let j = 0; j < digits.length; j++) {
      carry += digits[j] << 8;
      digits[j] = carry % 58;
      carry = (carry / 58) | 0;
    }
    while (carry > 0) {
      digits.push(carry % 58);
      carry = (carry / 58) | 0;
    }
  }
  let str = '1'.repeat(zeroes);
  for (let i = digits.length - 1; i >= 0; i--) {
    str += B58_CHARS[digits[i]];
  }
  return str;
}

export function bs58Decode(str) {
  if (str.length === 0) return Buffer.alloc(0);
  let zeroes = 0;
  while (zeroes < str.length && str[zeroes] === '1') zeroes++;
  const bytes = [0];
  for (let i = zeroes; i < str.length; i++) {
    const val = B58_MAP[str.charCodeAt(i)];
    if (val === 255) throw new Error(`Invalid base58 character at index ${i}: ${str[i]}`);
    let carry = val;
    for (let j = 0; j < bytes.length; j++) {
      carry += bytes[j] * 58;
      bytes[j] = carry & 0xff;
      carry >>= 8;
    }
    while (carry > 0) {
      bytes.push(carry & 0xff);
      carry >>= 8;
    }
  }
  const prefix = Buffer.alloc(zeroes, 0);
  return Buffer.concat([prefix, Buffer.from(bytes.reverse())]);
}

// --- Key Management ---
const PKCS8_PREFIX = Buffer.from('302e020100300506032b657004220420', 'hex');

export function generateKeypair() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
  const pub = publicKey.export({ type: 'spki', format: 'der' }).subarray(-32);
  const priv = privateKey.export({ type: 'pkcs8', format: 'der' }).subarray(-32);
  return { pub, priv, pub58: bs58Encode(pub) };
}

export function loadKeypair(filePath) {
  if (!fs.existsSync(filePath)) {
    throw new Error(`Key file not found: ${filePath}. Run 'keygen' first.`);
  }
  const data = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  const priv = Buffer.from(data.secretKey, 'hex');
  const pub = Buffer.from(data.publicKey, 'hex');
  return { pub, priv, pub58: bs58Encode(pub) };
}

export function sign(message, rawPriv) {
  const privKeyObj = crypto.createPrivateKey({
    key: Buffer.concat([PKCS8_PREFIX, rawPriv]),
    format: 'der',
    type: 'pkcs8'
  });
  return crypto.sign(null, message, privKeyObj);
}

// --- URL & Environment Utilities ---
export function getEndpoints() {
  const rpcUrl = process.env.RPC_URL || 'http://127.0.0.1:8899';
  let wsUrl = process.env.WS_URL;
  if (!wsUrl) {
    try {
      const u = new URL(rpcUrl);
      if (u.hostname === '127.0.0.1' || u.hostname === 'localhost') {
        const wsPort = parseInt(u.port || '8899', 10) + 1;
        wsUrl = `ws://${u.hostname}:${wsPort}`;
      } else {
        wsUrl = rpcUrl.replace(/^http/, 'ws');
      }
    } catch {
      wsUrl = 'ws://127.0.0.1:8900';
    }
  }
  const keyFile = process.env.KEY_FILE || '.local/probe-session.json';
  return { rpcUrl, wsUrl, keyFile };
}

export function getRelayProgramId() {
  if (process.env.RELAY_PROGRAM_ID) return process.env.RELAY_PROGRAM_ID;
  const cfgPath = path.resolve('config/dev.json');
  if (fs.existsSync(cfgPath)) {
    try {
      const cfg = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
      if (cfg.RELAY_PROGRAM_ID) return cfg.RELAY_PROGRAM_ID;
    } catch {}
  }
  return null;
}

// Compact-u16 encoder for Solana transactions
function encodeCompactU16(val) {
  const out = [];
  let rem = val;
  while (rem >= 0x80) {
    out.push((rem & 0x7f) | 0x80);
    rem >>= 7;
  }
  out.push(rem & 0x7f);
  return Buffer.from(out);
}

// Build a signed legacy transaction
export function buildRelayTransaction({ signerPub, signerPriv, mentionPub, programPub, blockhashBuf, instructionData }) {
  // Accounts: 0=signer (writable, signer), 1=mention (readonly, unsigned), 2=program (readonly, unsigned)
  const numRequiredSignatures = 1;
  const numReadonlySignedAccounts = 0;
  const numReadonlyUnsignedAccounts = 2; // mention + program

  const messageParts = [
    Buffer.from([numRequiredSignatures, numReadonlySignedAccounts, numReadonlyUnsignedAccounts]),
    encodeCompactU16(3), // 3 account keys
    signerPub,
    mentionPub,
    programPub,
    blockhashBuf,
    encodeCompactU16(1), // 1 instruction
    Buffer.from([2]),     // program_id_index = 2
    encodeCompactU16(2), // 2 accounts passed to instruction
    Buffer.from([0, 1]), // indices: 0 (signer), 1 (mention)
    encodeCompactU16(instructionData.length),
    instructionData
  ];
  const message = Buffer.concat(messageParts);
  const signature = sign(message, signerPriv);

  return Buffer.concat([
    encodeCompactU16(1), // 1 signature
    signature,
    message
  ]);
}

// Log line parser for probe batches
export function parseBatch(logs) {
  if (!Array.isArray(logs)) return null;
  // Look for Program data: lines
  for (const line of logs) {
    if (!line.startsWith('Program data: ')) continue;
    const slices = line.slice('Program data: '.length).trim().split(' ');
    // Relay AUDIO: [tag(1), signer(32), call_id(8), seq(4), sealed(N)]
    if (slices.length >= 5) {
      try {
        const tag = Buffer.from(slices[0], 'base64')[0];
        if (tag === 3) {
          const seq = Buffer.from(slices[3], 'base64').readUInt32LE(0);
          const sealed = Buffer.from(slices[4], 'base64');
          if (sealed.length >= 8) {
            const sentAt = Number(sealed.readBigUInt64LE(0));
            return { seq, sentAt, tag: 3 };
          }
        }
      } catch {}
    }
  }
  // Fallback: Memo parsing
  for (let i = 0; i < logs.length; i++) {
    const line = logs[i];
    const memoMatch = line.match(/Memo \(len \d+\):?\s*$/);
    if (memoMatch && i + 1 < logs.length) {
      const next = logs[i + 1].replace(/^Program log:\s*/, '');
      try {
        const parsed = JSON.parse(next);
        if (typeof parsed.sentAt === 'number') {
          return { seq: parsed.seq, sentAt: parsed.sentAt, tag: 'memo' };
        }
      } catch {}
    }
  }
  return null;
}

// RPC helper
async function rpcCall(url, method, params = []) {
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params })
  });
  const data = await res.json();
  if (data.error) throw new Error(`RPC Error (${method}): ${JSON.stringify(data.error)}`);
  return data.result;
}

// --- CLI Commands ---
async function main() {
  const args = process.argv.slice(2);
  const cmd = args[0];
  const { rpcUrl, wsUrl, keyFile } = getEndpoints();

  if (cmd === 'keygen') {
    const dir = path.dirname(keyFile);
    if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
    const kp = generateKeypair();
    fs.writeFileSync(keyFile, JSON.stringify({
      publicKey: kp.pub.toString('hex'),
      secretKey: kp.priv.toString('hex'),
      address: kp.pub58
    }, null, 2));
    console.log(`Generated new session keypair:`);
    console.log(`Address:  ${kp.pub58}`);
    console.log(`Saved to: ${keyFile}`);
    console.log(`\nTo fund it locally, run:`);
    console.log(`scripts/local/fund.sh ${kp.pub58} 2`);
    return;
  }

  if (cmd === 'send') {
    const durationSec = Number(args[1] || 10);
    const batchMs = Number(args[2] || 200);
    const relayIdx = args.indexOf('--relay');
    const relayId = relayIdx !== -1 ? args[relayIdx + 1] : getRelayProgramId();

    if (!relayId) {
      console.error('ERROR: No relay program ID specified. Use --relay <PROGRAM_ID> or set RELAY_PROGRAM_ID.');
      process.exit(1);
    }

    const kp = loadKeypair(keyFile);
    const programPub = bs58Decode(relayId);
    const callId = crypto.randomBytes(8);
    const mentionIdx = args.indexOf('--mention');
    let mentionPub;
    if (mentionIdx !== -1) {
      mentionPub = bs58Decode(args[mentionIdx + 1]);
    } else {
      mentionPub = crypto.createHash('sha256').update(Buffer.concat([
        Buffer.from('slotline/stream/v1'),
        callId,
        Buffer.from([0x00])
      ])).digest();
    }

    console.log(`=== Slotline Probe Sender ===`);
    console.log(`RPC:         ${rpcUrl}`);
    console.log(`Sender:      ${kp.pub58}`);
    console.log(`Program:     ${relayId}`);
    console.log(`Mention:     ${bs58Encode(mentionPub)}`);
    console.log(`Duration:    ${durationSec}s, Batch: ${batchMs}ms`);

    // Fetch initial blockhash
    let { value: { blockhash } } = await rpcCall(rpcUrl, 'getLatestBlockhash', [{ commitment: 'confirmed' }]);
    let blockhashBuf = bs58Decode(blockhash);

    const totalBatches = Math.floor((durationSec * 1000) / batchMs);
    let sentCount = 0;
    const startTime = Date.now();

    for (let seq = 0; seq < totalBatches; seq++) {
      const now = Date.now();
      // Payload: 428 bytes (8 bytes sentAt timestamp + random filler)
      const sealed = Buffer.alloc(428);
      sealed.writeBigUInt64LE(BigInt(now), 0);
      crypto.randomFillSync(sealed, 8);

      // AUDIO instruction data: 0x03 || call_id[8] || seq[4 LE] || sealed
      const seqBuf = Buffer.alloc(4);
      seqBuf.writeUInt32LE(seq, 0);
      const instructionData = Buffer.concat([
        Buffer.from([0x03]),
        callId,
        seqBuf,
        sealed
      ]);

      const txBytes = buildRelayTransaction({
        signerPub: kp.pub,
        signerPriv: kp.priv,
        mentionPub,
        programPub,
        blockhashBuf,
        instructionData
      });

      const b64Tx = txBytes.toString('base64');
      try {
        await rpcCall(rpcUrl, 'sendTransaction', [b64Tx, { skipPreflight: true, encoding: 'base64' }]);
        sentCount++;
      } catch (err) {
        console.error(`Send error at seq ${seq}:`, err.message);
      }

      const elapsed = Date.now() - now;
      const wait = Math.max(0, batchMs - elapsed);
      await new Promise(r => setTimeout(r, wait));
    }

    console.log(`Done sending. Sent ${sentCount}/${totalBatches} batches in ${Date.now() - startTime}ms.`);
    return;
  }

  if (cmd === 'listen') {
    const mentionAddr = args[1];
    const durationSec = Number(args[2] || 15);
    const commitment = process.env.COMMITMENT || 'confirmed';

    if (!mentionAddr) {
      console.error('Usage: node tools/probe.mjs listen <MENTION_ADDRESS> [DURATION_SEC]');
      process.exit(1);
    }

    console.log(`=== Slotline Probe Listener ===`);
    console.log(`WebSocket:   ${wsUrl}`);
    console.log(`Mention:     ${mentionAddr}`);
    console.log(`Commitment:  ${commitment}`);
    console.log(`Duration:    ${durationSec}s`);

    const received = [];
    const signatures = new Map();
    const ws = new WebSocket(wsUrl);

    await new Promise((resolve, reject) => {
      ws.onopen = () => {
        ws.send(JSON.stringify({
          jsonrpc: '2.0',
          id: 1,
          method: 'logsSubscribe',
          params: [{ mentions: [mentionAddr] }, { commitment }]
        }));
        resolve();
      };
      ws.onerror = reject;
    });

    ws.onmessage = (ev) => {
      const now = Date.now();
      const msg = JSON.parse(String(ev.data));
      if (msg.method !== 'logsNotification') return;
      const v = msg.params.result.value;
      const sig = v.signature;
      signatures.set(sig, (signatures.get(sig) || 0) + 1);

      const parsed = parseBatch(v.logs);
      if (parsed) {
        const delay = now - parsed.sentAt;
        received.push({ seq: parsed.seq, delay, sig, err: v.err });
      }
    };

    await new Promise(r => setTimeout(r, durationSec * 1000));
    ws.close();

    const uniqueTxs = signatures.size;
    let duplicateNotifications = 0;
    for (const count of signatures.values()) {
      if (count > 1) duplicateNotifications += (count - 1);
    }

    const delays = received.map(r => r.delay).sort((a, b) => a - b);
    const p50 = delays.length > 0 ? delays[Math.floor(delays.length * 0.5)] : 0;
    const p95 = delays.length > 0 ? delays[Math.floor(delays.length * 0.95)] : 0;
    const max = delays.length > 0 ? delays[delays.length - 1] : 0;

    console.log('\n================ Probe Results ================');
    console.log(`Total notifications:  ${received.length}`);
    console.log(`Unique transactions:  ${uniqueTxs}`);
    console.log(`Duplicate notifies:   ${duplicateNotifications}`);
    console.log(`First-seen delay:     p50=${p50}ms | p95=${p95}ms | max=${max}ms`);
    console.log('================================================\n');

    if (process.env.OUTPUT_JSON) {
      fs.writeFileSync(process.env.OUTPUT_JSON, JSON.stringify({
        totalNotifications: received.length,
        uniqueTxs,
        duplicateNotifications,
        delays: { p50, p95, max }
      }, null, 2));
    }
    return;
  }

  console.log(`Usage:`);
  console.log(`  node tools/probe.mjs keygen`);
  console.log(`  node tools/probe.mjs send <duration_sec> <batch_ms> [--relay <PROGRAM_ID>]`);
  console.log(`  node tools/probe.mjs listen <ADDRESS> [duration_sec]`);
}

// Run main only if executed directly
import { fileURLToPath } from 'node:url';
if (process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1])) {
  main().catch(err => {
    console.error(err);
    process.exit(1);
  });
}
