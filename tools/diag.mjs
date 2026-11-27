import { parseBatch, getEndpoints } from './probe.mjs';

const addr = process.argv[2];
const secs = Number(process.argv[3] || 14);

if (!addr) {
  console.error('Usage: node tools/diag.mjs <ADDRESS> [SECONDS]');
  process.exit(1);
}

const { wsUrl } = getEndpoints();
const modes = ['processed', 'confirmed', 'finalized'];
const ws = new WebSocket(wsUrl);
const subs = new Map();
const rec = Object.fromEntries(modes.map(m => [m, []]));

ws.onopen = () => {
  modes.forEach((m, i) => {
    ws.send(JSON.stringify({
      jsonrpc: '2.0',
      id: i + 1,
      method: 'logsSubscribe',
      params: [{ mentions: [addr] }, { commitment: m }]
    }));
  });
};

ws.onmessage = (ev) => {
  const now = Date.now();
  const msg = JSON.parse(String(ev.data));
  if (msg.id && typeof msg.result === 'number') {
    subs.set(msg.result, modes[msg.id - 1]);
    return;
  }
  if (msg.method !== 'logsNotification') return;
  const mode = subs.get(msg.params.subscription);
  if (!mode) return;
  const v = msg.params.result.value;
  const b = parseBatch(v.logs);
  rec[mode].push({
    slot: msg.params.result.context.slot,
    sig: v.signature.slice(0, 8),
    err: v.err,
    seq: b?.seq,
    lat: b ? now - b.sentAt : null
  });
};

console.log(`Monitoring commitments [${modes.join(', ')}] on ${wsUrl} for ${secs}s...`);
await new Promise(r => setTimeout(r, secs * 1000));
ws.close();

console.log('\n================ Commitment Diagnostic ================');
for (const m of modes) {
  const r = rec[m];
  const bySig = new Map();
  for (const x of r) {
    if (!bySig.has(x.sig)) bySig.set(x.sig, []);
    bySig.get(x.sig).push(x);
  }
  const multi = [...bySig.values()].filter(a => a.length > 1);
  const first = [...bySig.values()]
    .map(a => a[0].lat)
    .filter(x => x != null)
    .sort((a, b) => a - b);

  const p50 = first.length > 0 ? first[Math.floor(first.length * 0.5)] : 'N/A';
  const max = first.length > 0 ? first[first.length - 1] : 'N/A';

  console.log(
    `${m.padEnd(10)} notifications ${String(r.length).padEnd(4)} | ` +
    `unique txs ${String(bySig.size).padEnd(4)} | ` +
    `multi-notified ${String(multi.length).padEnd(4)} | ` +
    `failed ${String(r.filter(x => x.err).length).padEnd(2)} | ` +
    `delay p50 ${String(p50).padStart(3)} / max ${String(max).padStart(3)} ms`
  );
}
console.log('=======================================================\n');
process.exit(0);
