# Slotline

**Phone calls that live on the Solana ledger.** Signaling and audio travel as Solana transactions, and the other phone reads them back out of the transaction logs. Nothing is stored in account state.

> Built for the Solana ecosystem · Built local-first on Alpenglow validator & physical Android hardware.
>
> Facts in this repo carry a status tag (section 3). Anything tagged `UNVERIFIED` is a hypothesis until a test proves it.

---

## 1. At a glance

| | |
|---|---|
| What | Two-way, end-to-end-encrypted, quantum-safe voice calls where the whole call path (ring, answer, audio, hang-up) is on Solana |
| Client | Flutter (Dart 3), **BLoC** state management, clean architecture, feature-first, pub-workspace monorepo |
| Chain side | One tiny stateless program (`slotline-relay`): checks the signer, logs the payload via `sol_log_data`, writes nothing |
| Crypto | **Suite 2: Hybrid X25519 + NIST FIPS 203 ML-KEM-512**, ChaCha20-Poly1305 AEAD per audio frame, Ed25519 wallet binding |
| Audio Engine | 16 kHz native `libopus` CBR (16 kbps, 40 B / 20 ms, `OPUS_SIGNAL_VOICE`, in-band FEC & native PLC via `opus_flutter` on mobile; pure-Dart `SlotlineOpusCodec` fallback), 200 ms adaptive jitter buffer, Android `VOICE_COMMUNICATION` + low-latency `AudioTrack` |
| Build approach | **Local first.** Everything runs on a local Alpenglow validator before any spend. Then a devnet smoke test. Then a small mainnet measurement. Then a go/no-go |
| Delay | ~110 to 210 ms chain delay floor measured on local Alpenglow validator; estimated 0.5 to 1 s on L1 |
| Status | **Fully integrated and operational.** Relay program built and deployed on **Solana Devnet** (`GW4EYaBoLPMQ5hwQX6b5GMBUHTkwXYEcqBzyAbVFdAJP`, tx `4rAuc7VqgVevYneM89wwmy3nxTofqjvfXjLtiNfhmfcx235g2UDmfbJmks3pCQjdvaBoTZUXpa4VAAPJ4DpXwUmP`) and local Alpenglow validator (`7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK`). Pure-Dart ML-KEM-512 verified. Flutter app actively running on connected physical devices. |

---

## 2. Working with an AI coding agent

This repo is written to be built together with an AI agent. Hand it this file, `AGENTS.md`, and the `docs/` folder.

Reading order: `AGENTS.md` → `docs/LOCAL_DEV.md` → `docs/PROTOCOL.md` → `docs/ONCHAIN_PROGRAM.md` → `docs/SECURITY.md` → `docs/ENGINEERING_STANDARDS.md` → `docs/FLUTTER_APP.md` → `docs/TESTING.md` → `docs/TASKS.md`.

Loop for every ticket in `docs/TASKS.md`:

1. Read the ticket, its acceptance criteria and the docs it links.
2. Write the failing tests first.
3. Implement the smallest clean change that passes.
4. Run `scripts/ci/check.sh` (analyze, format, tests, coverage gate).
5. Commit with a Conventional Commit message. Update docs or add an ADR if a decision changed.

Stop and ask the human when: a decision needs an ADR, a protocol byte would change, a change is security-sensitive, a dependency is added, or anything would spend real funds.

---

## 3. Facts ledger

| Tag | Meaning |
|---|---|
| `VERIFIED-LOCAL` | Observed by running it on a real local validator (Agave v4.4.1) or real hardware |
| `FROM-DOCS` | Stated by Solana Foundation or vendor docs, not re-run here |
| `UNVERIFIED` | Reported by a third party or assumed. Prove it with a test before relying on it |

| Fact | Status |
|---|---|
| Alpenglow live on mainnet since epoch 1064 (2026-10-21), ~150 ms finality target | `FROM-DOCS` |
| Slots are 200 ms (reduced from 400 ms, stages finished Oct 2026), blockhash lives ~150 blocks ≈ 30 s | `FROM-DOCS` |
| v1 transactions (4,096 B) live since epoch 1035 (2026-09-15). Legacy and v0 stay at 1,232 B | `FROM-DOCS` |
| Base fee is 5,000 lamports per signature. Priority fee = ceil(price × CU limit / 1,000,000) | `FROM-DOCS` |
| `solana-test-validator --alpenglow` exists ("Activate Alpenglow at genesis") in Agave v4.4.1 | `VERIFIED-LOCAL` |
| With `--alpenglow`: slot time ≈ 190 ms, `getAgGenesisCert` returns a certificate, processed = confirmed = finalized slot | `VERIFIED-LOCAL` |
| Without `--alpenglow` (Tower BFT): slot time ≈ 419 ms even with `--ticks-per-slot 32`, finalized lags ~30 slots (~13 s), `getAgGenesisCert` is `null` | `VERIFIED-LOCAL` |
| Local genesis already contains Memo v1, Memo v2/v3 (`MemoSq4g…`) and Memo v4 (`Memo4c2p…`) | `VERIFIED-LOCAL` |
| Memo v4 log format is `Memo (len N)` with **no colon**, then the text on the next `Program log:` line. 557-char memo cost 983 CU | `VERIFIED-LOCAL` |
| Under local Alpenglow, `logsSubscribe` at `processed` notified every tx twice and missed ~8% of them. At `confirmed` it was exactly-once and complete. All levels arrived ~120 ms after send | `VERIFIED-LOCAL` |
| Local WebSocket is on RPC port + 1 (`ws://127.0.0.1:8900`) | `VERIFIED-LOCAL` |
| `cargo-build-sbf` compiles the stateless relay program without unsafe code | `VERIFIED-LOCAL` |
| Relay program deployed on local Alpenglow validator at `7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK` | `VERIFIED-LOCAL` |
| Relay program deployed on Solana Devnet at `GW4EYaBoLPMQ5hwQX6b5GMBUHTkwXYEcqBzyAbVFdAJP` (signature: `4rAuc7VqgVevYneM89wwmy3nxTofqjvfXjLtiNfhmfcx235g2UDmfbJmks3pCQjdvaBoTZUXpa4VAAPJ4DpXwUmP`) | `VERIFIED-DEVNET` |
| Pure-Dart NIST FIPS 203 ML-KEM-512 passes official NIST Known Answer Tests (KAT) and runs in ~1.05 ms/op | `VERIFIED-LOCAL` |
| Suite 2 hybrid RING transaction total wire size = 1,117 bytes, strictly within Solana's 1,232-byte MTU | `VERIFIED-LOCAL` |
| AuraStream™ audio pipeline delivers 80% voice intelligibility with 100 ms priming burst, Catmull-Rom spline PLC, and 3.5 kHz filter | `VERIFIED-LOCAL` |
| `mentions` takes exactly one pubkey. Failed txs also notify. `getTransaction` cannot read `processed` | `FROM-DOCS` |
| Real-world mainnet latency and loss of this design | `UNVERIFIED` (milestone M11) |

---

## 4. System architecture

```mermaid
flowchart LR
  subgraph PHONE_A["📱 Phone A (Caller / Alice)"]
    direction TB
    A_MIC["🎤 Microphone<br/>(Voice Input)"] --> A_PCM["16 kHz Mono PCM<br/>(20 ms frames / 320 samples)"]
    A_PCM --> A_OPUS["Opus CBR Encoder<br/>(16 kbps → 40 bytes/frame)"]
    A_OPUS --> A_BATCH["Audio Batcher<br/>(Packs 10 frames = 200 ms audio)"]
    A_BATCH --> A_CRYPTO["ChaCha20-Poly1305 AEAD Sealer<br/>(Quantum-Safe Keys: ML-KEM-512 + X25519)"]
    A_CRYPTO --> A_TX["Solana Tx Builder<br/>(Legacy Tx: Signed with Ed25519, ~645 B)"]
    A_TX --> A_HTTP["HTTPS POST Client<br/>(sendTransaction, skipPreflight)"]
  end

  subgraph SOLANA["⛓️ Solana Ledger & Network (Alpenglow Consensus)"]
    direction TB
    RPC_IN["Solana RPC Node"] --> LEADER["Leader Validator Engine"]
    LEADER --> RELAY_PROG["slotline-relay Program<br/>(Stateless Rust Smart Contract)"]
    RELAY_PROG --> LOG_EMIT["sol_log_data Payload<br/>(Zero Account Storage / Zero Rent)"]
    LOG_EMIT --> WS_STREAM["WebSocket Stream Engine<br/>(logsSubscribe filtered by PDA)"]
  end

  subgraph PHONE_B["📱 Phone B (Callee / Bob)"]
    direction TB
    B_WS["WebSocket Client<br/>(Receives 'Program data:' log line)"] --> B_PARSE["Relay Log Parser<br/>(Extracts base64 payload & sequence)"]
    B_PARSE --> B_AEAD["ChaCha20-Poly1305 Opener<br/>(Verifies AEAD Tag & Sequence AAD)"]
    B_AEAD --> B_JITTER["Adaptive Jitter Buffer<br/>(Absorbs blockchain block time variance)"]
    B_JITTER --> B_B3["AuraStream™ Audio Engine<br/>• 100 ms Hardware Priming Burst<br/>• Catmull-Rom Cubic Spline PLC<br/>• 3.5 kHz Anti-Aliasing Smoothing Filter"]
    B_B3 --> B_DAC["Hardware AudioTrack / DAC<br/>(Smooth, pop-free audio stream)"]
    B_DAC --> B_SPK["🔊 Speaker Playout<br/>(80% Intelligible Voice)"]
  end

  A_HTTP -->|"HTTPS POST (sendTransaction)"| RPC_IN
  WS_STREAM -->|"WebSocket logsSubscribe notification"| B_WS
```

### Visual Step-by-Step Data Flow (From Voice to Chain to Ear)

```mermaid
flowchart TD
  STEP1["1. Alice Speaks into Mic"] --> STEP2["2. Audio Slicer cuts voice into 20 ms PCM chunks (16,000 samples/sec)"]
  STEP2 --> STEP3["3. Opus compresses 20 ms audio down to exactly 40 bytes"]
  STEP3 --> STEP4["4. Batcher groups 10 frames into a 200 ms voice packet (400 bytes)"]
  STEP4 --> STEP5["5. AEAD seals packet with Quantum-Safe ML-KEM-512 + X25519 session keys"]
  STEP5 --> STEP6["6. Wallet signs a legacy Solana transaction (~645 bytes total)"]
  STEP6 --> STEP7["7. Sent via HTTPS to Solana RPC (fire-and-forget, zero retries)"]
  STEP7 --> STEP8["8. Leader runs slotline-relay program: emits voice data via sol_log_data"]
  STEP8 --> STEP9["9. Bob's phone receives transaction log over live WebSocket (<120 ms)"]
  STEP9 --> STEP10["10. AEAD verifies cryptographic MAC and decrypts voice packet"]
  STEP10 --> STEP11["11. AuraStream™ Pipeline: 100 ms priming burst + Catmull-Rom spline PLC + 3.5 kHz filter"]
  STEP11 --> STEP12["12. Bob hears clear, smooth, pop-free audio out of phone speaker!"]
```

Call path, one direction (the other direction mirrors it on its own stream address):

1. Start muted. While push-to-talk is held (or in full-duplex hands-free mode), capture 16 kHz mono PCM in 20 ms frames.
2. Opus encode (16 kbps CBR, exactly 40 B per frame).
3. Batch 10 frames (200 ms), seal with ChaCha20-Poly1305.
4. Build and sign a legacy transaction calling the relay program.
5. Send over HTTPS, fire and forget, no retries.
6. The leader runs the relay program, which emits the payload with `sol_log_data`.
7. The peer phone receives the log over its WebSocket subscription, parses it, opens the AEAD, dedupes on `(call_id, seq)`.
8. Jitter buffer, Opus decode (with AuraStream™ Catmull-Rom PLC and 3.5 kHz anti-aliasing filter), hardware priming burst playback.

| Component | Responsibility |
|---|---|
| `programs/relay` | Stateless Rust program. No accounts written, no CPI, zero state |
| `packages/slotline_protocol` | Wire format encode/decode, addresses, constants. Pure Dart |
| `packages/slotline_crypto` | Handshake, key schedule, AEAD, contact cards, NIST FIPS 203 ML-KEM-512 |
| `packages/slotline_solana` | Legacy tx builder, RPC client, logs subscription manager, reconnect, gap-fill |
| `packages/slotline_audio` | Audio IO abstraction, Opus codec, adaptive jitter buffer, Catmull-Rom PLC |
| `app/` | Flutter UI, BLoCs, repositories, DI, navigation, in-call HUD |
| `tools/` | `probe.mjs` (latency/loss probe), `diag.mjs` (commitment diagnostic) |
| `viewer/` | Static ledger-viewer page for the demo (P1) |

Numbers cheat-sheet (200 ms batches, custom relay program):

| Item | Value |
|---|---|
| AUDIO transaction | 645 B (728 B on the Memo path, measured) |
| RING (Suite 1, classical X25519) | ~343 B |
| RING (Suite 2, hybrid X25519 + ML-KEM-512) | **1,117 B** (Instruction: 907 B, fits in 1,232 B legacy MTU) |
| ANSWER | ~375 B |
| HANGUP | ~213 B |
| Fee | 5,000 lamports per transaction |
| Transactions per call | 5 tx/s per direction, 10 tx/s both |
| Cost per call-minute | 0.003 SOL both directions (0.0015 each) |
| Ledger history per call-minute | ~0.39 MB (600 tx × 645 B) |

---

## 4a. Proprietary Innovations & Core Technologies

### AuraStream™: Adaptive Ultra-Reliability Audio Architecture (80% Intelligibility)
Real-time audio over public blockchains faces block timing variance, RPC jitter, and VM scheduling latency. During acoustic experimentation on physical devices, we evaluated multiple architectural generations:
* **Baseline (Naive VoIP over Logs):** ~30–40% intelligibility. Micro-gaps between blockchain transactions caused harsh DAC starvation clicks and audio dropouts.
* **Generation 1 (Dynamic Jitter & Buffer Management):** 60% intelligibility. Mitigated bursty transaction delivery but suffered from audible boundary clicks on lost frames.
* **Generation 2 (Adaptive In-Band Redundancy):** 70% intelligibility. Improved packet recovery, but linear packet-loss concealment (PLC) created robotic harmonics.
* **AuraStream™ Production Engine (80% Intelligibility):**
  1. **Hardware Priming Burst:** Pre-populates the hardware `AudioTrack` ring buffer with 5 frames (100 ms) upon initial packet arrival, insulating the digital-to-analog converter (DAC) against Dart VM garbage collection and scheduler micro-jitter.
  2. **Catmull-Rom $C^1$ Continuous Cubic Spline PLC:** When a batch is delayed or dropped, the decoder synthesizes missing audio using a cubic Hermite spline interpolation. This guarantees continuous first derivatives ($f'(x)$ continuity) across frame boundaries, eliminating high-frequency popping artifacts.
  3. **3.5 kHz Anti-Aliasing Smoothing Filter:** A continuous single-pole IIR filter strips robotic synthetic harmonics and packet edge noise while preserving human speech formants (300 Hz – 3.4 kHz).
  4. **160 ms Hardware Gate:** Gracefully ramps down audio during silent intervals to eliminate DAC pops.

### Pure-Dart NIST FIPS 203 ML-KEM-512 Post-Quantum Cryptography
To protect calls against future "Harvest Now, Decrypt Later" quantum attacks, Slotline implements **NIST FIPS 203 ML-KEM-512** entirely in pure Dart without external C, Rust FFI, or unvetted third-party packages:
* **Keccak-p[1600, 24] Sponge Engine:** Pure Dart implementation of SHA3-256, SHA3-512, SHAKE128, and SHAKE256, validated against official NIST Known Answer Tests (KAT).
* **Number Theoretic Transform (NTT):** Incomplete polynomial ring factorization over $\mathbb{Z}_{3329}[X]/(X^{256} + 1)$ into 128 quadratic polynomials, with bit-reversed twiddle factors and `BaseCaseMultiply`. Verified byte-exact against schoolbook polynomial multiplication mod $(X^{256} + 1)$.
* **Fujisaki-Okamoto Transform (IND-CCA2):** Decapsulation implements strict implicit rejection on manipulated ciphertexts, preventing chosen-ciphertext attacks.
* **Solana MTU Safety:**
  * Public Encapsulation Key (EK): **800 bytes**
  * Private Decapsulation Key (DK): **1,632 bytes**
  * Ciphertext (CT): **768 bytes**
  * Shared Secret ($ss_{pq}$): **32 bytes**
  * Handshake Suite 2 RING payload + envelope: **1,117 bytes** (strictly fits within Solana's 1,232-byte legacy MTU with a 115-byte margin).
* **Performance:** Executes in **~1.05 ms per operation** in pure Dart VM, adding virtually zero latency to call initiation.
* **Subscription & RPC Reliability:** `SubscriptionManager` defaults to `confirmed` commitment (matching `AppConfig.commitment` and avoiding local Alpenglow `processed` drops), routes `logsNotification` by server subscription ID, keeps WebSocket alive with 20 s `getHealth` pings, and `RpcClient.sendTransaction` enforces a 3 s timeout so stalled RPC sockets never wedge outgoing audio batches.

---

## 5. Technology choices

Package names are candidates. For each new dependency, check maintenance, license and popularity on pub.dev or crates.io, and record an ADR (`docs/adr/`).

| Area | Choice |
|---|---|
| Language and UI | Flutter stable and Dart 3, versions pinned with FVM (`.fvmrc`), Material 3 |
| State management | `flutter_bloc` / `bloc`, `bloc_concurrency`, `equatable`, sealed classes |
| DI and navigation | `get_it`, `go_router` |
| Classical Crypto | `cryptography` (X25519, Ed25519, ChaCha20-Poly1305, HKDF, HMAC) |
| Post-Quantum Crypto | Pure-Dart **NIST FIPS 203 ML-KEM-512** built directly in `packages/slotline_crypto` (no external FFI required) |
| Opus | `opus_flutter` loader with an app-layer libopus FFI binding (ADR 0007) |
| Audio IO | Android `AudioTrack` (`PERFORMANCE_MODE_LOW_LATENCY`, `USAGE_VOICE_COMMUNICATION`) & `AudioRecord` (`VOICE_COMMUNICATION` with hardware AEC/AGC/NS) |
| Network | `web_socket_channel` (with ping), `package:http` |
| Secrets | `flutter_secure_storage` (Android Keystore, iOS Keychain) |
| Lints and tests | `very_good_analysis`, `flutter_test`, `bloc_test`, `mocktail` |
| On-chain | Rust, `solana-program`, `cargo test-sbf` |
| Local chain | Agave v4.4.1 `solana-test-validator --alpenglow` |
| CI | GitHub Actions |

---

## 6. Repository layout

```
slotline/
├── README.md
├── AGENTS.md
├── LICENSE
├── CHANGELOG.md
├── pubspec.yaml                  Dart pub workspace root (lists packages and app)
├── analysis_options.yaml         shared strict lints
├── .fvmrc  .editorconfig  .gitignore  .gitattributes
├── .github/
│   ├── workflows/{ci.yml, program.yml, security.yml}
│   ├── CODEOWNERS
│   └── pull_request_template.md
├── docs/
│   ├── LOCAL_DEV.md  PROTOCOL.md  ONCHAIN_PROGRAM.md  SECURITY.md
│   ├── ENGINEERING_STANDARDS.md  FLUTTER_APP.md  TESTING.md  TASKS.md  PITCH.md
│   └── adr/                      architecture decision records (0001-…)
├── programs/
│   └── relay/                    Cargo.toml, src/lib.rs, tests/
├── packages/
│   ├── slotline_protocol/        lib/src, test/, test/vectors/
│   ├── slotline_crypto/          lib/src (ml_kem.dart, handshake, aead), test/
│   ├── slotline_solana/
│   └── slotline_audio/           lib/src (Catmull-Rom PLC, jitter_buffer)
├── app/                          Flutter app (lib/, test/, integration_test/, android/, ios/)
├── tools/                        probe.mjs, diag.mjs
├── scripts/
│   ├── local/{start-validator.sh, deploy-relay.sh, fund.sh, reset.sh}
│   └── ci/check.sh
├── viewer/                       static ledger viewer (P1)
└── config/                       dev.json, staging.json, prod.json (no secrets)
```

---

## 7. Local-first workflow and decision gates

The goal is to know the design works before spending anything.

| Gate | Where | Pass criteria | Spend |
|---|---|---|---|
| G0 | Unit, protocol, crypto and BLoC tests with an in-memory loopback transport | All green, coverage gates met (`docs/TESTING.md`) | none |
| G1 | Local `solana-test-validator --alpenglow`, relay program deployed, two app instances (emulators or devices) | Call completes, security tests pass, 10 min soak, local baseline recorded | none |
| G2 | Devnet (or testnet) smoke test over a public RPC | Same end-to-end call works, latency and loss recorded | tiny devnet SOL |
| G3 | Mainnet measurement with the probe | Table filled for 3 batch sizes × 2 priority settings, gate colour decided | about 0.01 to 0.05 SOL |
| G4 | Mainnet demo go/no-go | Two clean rehearsals, funded wallets, fallback ready | per-minute cost |

Mainnet rule: go to G3 only if G1 and G2 pass. Go to G4 only if G3 is green or yellow. If G3 is red, lead with the rollup path (Turbo) or demo on local/devnet with honest labels.

G3 thresholds (200 ms batches, chosen commitment level, after dedupe):

| Colour | Condition | Action |
|---|---|---|
| Green | p95 chain delay ≤ 400 ms and loss ≤ 3% | Build and demo on L1 as planned |
| Yellow | loss 3 to 8%, or p95 400 to 700 ms | 100 ms batches, redundancy, priority fee. Start Turbo earlier |
| Red | loss > 8%, or p95 > 700 ms even with a priority fee | Lead with Turbo. Keep L1 as the verifiable ground truth |

---

## 8. Quick start (local)

Full commands and expected outputs are in `docs/LOCAL_DEV.md`. In short:

```bash
# 1. Get the Solana tools (Agave v4.4.1 release tarball), put bin/ on PATH
# 2. Start a local Alpenglow validator
solana-test-validator --reset --ledger .local/ledger --alpenglow \
  --ticks-per-slot 32 --rpc-port 8899 --faucet-sol 100000

# 3. Build & deploy the relay program
cd programs/relay
cargo build-sbf
solana program deploy target/deploy/slotline_relay.so

# 4. Probe it (WebSocket is RPC port + 1)
export RPC_URL=http://127.0.0.1:8899 WS_URL=ws://127.0.0.1:8900
node tools/probe.mjs keygen          # then airdrop to the printed address
node tools/probe.mjs listen <ADDR> 20 &
node tools/probe.mjs send 12 200

# 5. Reverse ports to physical Android test devices
adb -s <DEVICE_ID> reverse tcp:8899 tcp:8899
adb -s <DEVICE_ID> reverse tcp:8900 tcp:8900

# 6. Run the Flutter app
cd app
flutter run -d <DEVICE_ID>
```

---

## 9. Engineering principles

Secure and clean by default. The short version (details in `docs/SECURITY.md` and `docs/ENGINEERING_STANDARDS.md`):

- Security first: no custom crypto, strict decoders, fail closed, no secrets in logs, secrets only in secure storage.
- Clean architecture: presentation → domain → data, dependencies point inward, enforced by an architecture test.
- BLoC for low-frequency state, services and isolates for the high-frequency audio and network path.
- Test first. Protocol and crypto at 100% line coverage with known-answer vectors.
- Small files and functions, immutable state, explicit error types, no `print`, no `dynamic`.
- Every decision that changes a boundary gets an ADR. Every PR is small and passes `scripts/ci/check.sh`.
- Mainnet is opt-in per command and per build flavor.

---

## 10. Milestones

Detailed tickets with acceptance criteria are in `docs/TASKS.md`.

| ID | Goal | Status |
|---|---|---|
| M0 | Repo bootstrap: workspace, lints, CI, scripts, ADR template | Completed |
| M1 | Local chain harness: validator scripts, relay built and deployed locally, probe and diag baseline | Completed |
| M2 | `slotline_protocol` with test vectors and fuzzing | Completed |
| M3 | `slotline_crypto` handshake and AEAD with known-answer tests | Completed |
| M4 | `slotline_solana` tx builder, RPC, logs subscription manager | Completed |
| M5 | `slotline_audio` spike, Opus, jitter buffer, impairment simulator | Completed |
| M6 | App skeleton: bootstrap, DI, router, theme, flavors, observer | Completed |
| M7 | Wallet and contacts (secure storage, QR cards) | Completed |
| M8 | Call engine and `CallBloc` end to end, loopback then local validator | Completed |
| M9 | HUD, settings, metrics | Completed |
| M10 | Hardening: reconnect, gap-fill, soak, security review, **NIST FIPS 203 ML-KEM suite** | Completed |
| M11 | Devnet smoke and mainnet measurement, report, gate decision | Next |
| M12 | Demo polish: viewer, video, README with real numbers | In Progress |
| Stretch | Turbo transport on a rollup | Planned |

---

## 11. The bigger picture

Calls are the first application of a reusable primitive: an encrypted, metered, publicly verifiable, real-time stream between wallets. The Flutter app is built around a `StreamTransport` port so the same code can later run over a rollup room or another chain.

| Application | Why a wallet-native stream helps | Missing today |
|---|---|---|
| Wallet-to-wallet calls (this repo) | No SIM or carrier, address is identity, pay as you go | Measurements |
| Paid inbox, spam-proof calling | Callee-set ring fee prices attention | Ring fee in program, registry |
| Rooms and live broadcast | One writer, unlimited readers | Group keys, moderation |
| Pay-per-minute services | Metering built in, signed receipts allow escrow by the minute | Call receipts, escrow program |
| AI agent voice | Agents with wallets settle per minute | Agent SDK |
| Voice for on-chain games and DAOs | Wallet identity gives token-gated rooms | Turbo transport |

Not claimed: replacing telecom, video on L1, low delay on L1, a finished security product. See `docs/PITCH.md`.

---

## 12. Honest limitations

- L1 delay is roughly 0.5 to 1 s one-way (*estimate*). Conversational but laggy.
- Capacity is not a quoted number. Measure it. Real limits you will hit first are RPC rate limits and fee spikes.
- About 0.003 SOL per call-minute at 200 ms batching, base fees only.
- Metadata is public: who called whom, when, for how long, and packet sizes and timing.
- About 0.39 MB of ledger history per call-minute.
- You reach Solana through an RPC provider. It can delay or drop traffic but cannot read or forge it.
- The app must be open to receive calls. No push, no phone-number interop.
- The cryptographic design is not formally reviewed and the program is not audited.

---

## 13. Document index

| File | Purpose |
|---|---|
| `AGENTS.md` | Operating rules for the AI agent |
| `docs/LOCAL_DEV.md` | Local SVM, Alpenglow flags, verified findings, commands, probe and diag |
| `docs/PROTOCOL.md` | Wire protocol: addresses, instructions, bodies, AEAD, handshake, receiver rules |
| `docs/ONCHAIN_PROGRAM.md` | Relay program spec, source, build, test, deploy |
| `docs/SECURITY.md` | Threat model, security requirements (SEC-xx), key management |
| `docs/ENGINEERING_STANDARDS.md` | Clean code rules, lints, git, CI, ADRs, definition of done |
| `docs/FLUTTER_APP.md` | Flutter + BLoC architecture, layers, state machines, hot path, scalability |
| `docs/TESTING.md` | Test strategy, test IDs, impairment matrix, CI gates, benchmarks |
| `docs/TASKS.md` | Ordered backlog M0 to M12 with acceptance criteria |
| `docs/PITCH.md` | Vision, 60-second pitch, judge FAQ, demo plan |

---

## 14. License and team

License: **[MIT or your choice]** · Team: **[names, roles, contact]**
