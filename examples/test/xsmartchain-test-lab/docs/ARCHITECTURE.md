# BNB Smart Chain Architecture

## System topology

```mermaid
flowchart LR
  A[Application] -->|send payload| B[AttestationOutbox on EVM]
  B -->|MessageSent event| C[Independent attesters]
  C -->|finality and validity checks| D[WOTS signer]
  D -->|signature plus Merkle path| E[PQAttestationHub on BSC]
  E -->|verify key commitment| F[Validator stake accounting]
  F -->|greater than 2/3 snapshot| G[Finalized attestation]
```

The implementation is EVM-native. `AttestationOutbox` is a source-side event emitter; `PQAttestationHub` is the destination-side coordination and verification contract. Both can be deployed on BNB Smart Chain for a single-chain test, or the outbox can be deployed on another EVM chain while the hub remains on BSC. In a multi-chain deployment, source chain identity and destination hub identity must be included in the signed domain.

## Message commitment and digest

The outbox assigns a `uint64` nonce and emits:

`payloadHash = SHA256(sender || payload)`

The hub reconstructs the attestation digest as:

`SHA256("PQBL_MSG" || hub_address || source_chain_id || source_outbox || nonce || payload_hash)`

Fields use fixed-width EVM encodings except the fixed protocol tag. `source_outbox` is a 20-byte EVM address. `source_chain_id` is the numeric EVM chain ID, not a network label. The hub address provides deployment-level domain separation.

The current digest does not include an explicit protocol version or destination chain ID. A production protocol should use a rigorously specified domain-separation format, include source and destination chain identifiers, and publish canonical test vectors shared by Solidity and client implementations.

## EVM storage model

Solidity mappings replace the account-addressing model used by Solana programs:

| Storage object | Key | State |
|---|---|---|
| Global configuration | Contract singleton | Administrator, stake token, epoch, active stake, pending stake |
| Validator | EVM validator address | Merkle root, deposited stake, activation epoch, registration flag |
| Attestation | Message digest | Source nonce, opening epoch, stake snapshot, signed stake, finalization flag |
| Vote replay guard | Digest + validator address | Whether that validator has already contributed a verified vote |

There are no PDAs, Anchor account constraints, rent-exempt accounts, or Solana transaction instructions. Contract storage and emitted events provide the state and indexing surface.

## Transaction lifecycle

1. **Publish:** the application calls `send` on the outbox. The emitted event is the canonical input for off-chain observers.
2. **Observe:** each attester independently checks the event, source network, outbox address, payload commitment, and agreed finality policy.
3. **Open:** a relayer calls `openAttestation` on the hub with the source nonce, chain ID, outbox address, and payload hash. The hub recomputes the digest and snapshots current active stake.
4. **Sign:** the validator signs the digest using the WOTS key assigned to the source nonce. The signature and 16-element Merkle path are submitted as one EVM transaction.
5. **Verify:** the hub reconstructs the WOTS public-key leaf, folds the Merkle path according to the nonce bits, and compares the result with the validator's registered root.
6. **Count:** a successful vote contributes the validator's registered stake once. Finalization occurs when `signedStake * 3 > stakeSnapshot * 2`.

## Why one transaction is used for the signature

The serialized WOTS signature contains 67 32-byte chain elements and a 16-element, 32-byte Merkle path: 2,656 bytes. This is larger than a typical Solana transaction packet budget, which motivated chunked account writes in the original design. An EVM transaction can carry this payload in calldata, so the BNB implementation accepts the complete byte string in one call. This removes the intermediate upload state machine, but verification still consumes gas through SHA-256 precompile calls, calldata, memory expansion, and storage writes. Benchmark on BSC testnet with realistic signatures and worst-case calldata before setting operational limits.

## Trust boundaries and unresolved work

- **Source authenticity:** the hub does not verify a BSC receipt proof or another chain's light-client proof. It relies on attesters to validate source events.
- **Finality:** attesters must wait for the protocol's defined source-chain finality threshold. A relayer's observation or soft confirmation is insufficient.
- **Stake governance:** the administrator advances epochs. Compromise or censorship of this key can delay validator activation.
- **Stake immutability:** the prototype has no unstaking, slashing, or stake reduction.
- **Validator identity:** registration is one-time per EVM address. There is no key rotation or root migration procedure.
- **Replay domains:** a production digest must specify source and destination chain IDs, outbox and hub addresses, protocol version, and nonce semantics without ambiguity.
- **Application semantics:** the hub attests to a digest, not to the meaning or safety of the payload.
- **Gas and liveness:** a valid signature may be uneconomical to submit under adverse gas conditions. Relayer incentives and recovery paths are unspecified.

This design is an attestation experiment, not a trust-minimized bridge. A production bridge requires source verification, destination execution safeguards, governance controls, economic security analysis, and independent audits.
