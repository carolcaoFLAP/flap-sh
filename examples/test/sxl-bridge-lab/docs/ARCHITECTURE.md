# Architecture

```mermaid
flowchart LR
  A[EVM Outbox] -->|event| B[Attesters]
  B -->|signature chunks| C[Vote PDA]
  C -->|verify| D[Attestation PDA]
```

## Accounts
| PDA | Seeds | Holds |
|---|---|---|
| Config | `config` | epoch, active and pending stake |
| Validator | `validator`, authority | Merkle root, stake, join epoch |
| Attestation | `att`, digest | stake snapshot, signed stake, final flag |
| Vote | `vote`, attestation, validator | signature buffer, verified flag |

## Digest
`SHA256("PQBL_MSG" || program_id || src_chain_id || outbox || nonce || payload_hash)`

## Why several transactions
A signature plus Merkle path is 2,656 bytes, above Solana's 1,232-byte transaction
limit. It is uploaded in chunks, then verified in one instruction. Request a raised
compute budget for that instruction and measure the real cost on devnet.

## Trust assumptions and gaps
- The program does **not** verify source-chain state. It trusts a stake quorum.
- Attesters must wait for source finality. A sequencer's soft confirmation is not enough.
- The program cannot check that `nonce` and `payload_hash` came from the outbox.
- The admin advances epochs and is trusted.
- No unstaking, slashing or rent reclaim yet.
