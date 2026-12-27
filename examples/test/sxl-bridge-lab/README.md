# SolanaXLayer — Post-Quantum Attestation Bridge

**Official Flap testnet feature.** SolanaXLayer is an experimental validation track
developed by Flap to evaluate porting X Layer–style message attestation onto Solana
with post-quantum signature coverage.

**$SXL is a test token.** It exists only to weight attester participation
during the validation program. It has no monetary value, is not for sale, and
will be burned or retired at the end of the program.

> **Status:** official test phase. Contracts and programs are unaudited research
> code running exclusively on devnet. 

## Dev Wallet

`FLAPjZxBNT8yLhcniAkGidYEjNcJQM41AKVWnQykYZf6` is the official SolanaXLayer ($SXL) testing wallet, used by the Flap development team for test-only operations: distributing $SXL test tokens to registered attesters and simulating staking and attestation flows. This is not a treasury or deposit address — never send funds to it. All balances are devnet $SXL with no monetary value.

TESTv1: `7wXgYFVXKvv1NUecp4Et3MfeZzKSZPEWu8EEQad3FLAP`

## What SolanaXLayer validates

Flap is testing whether a permissionless attester set, weighted by staked $SXL,
can carry EVM message attestation onto a Solana program using only hash-based
one-time signatures — removing Ed25519/ECDSA from the attestation path itself.

The track answers three concrete questions:

1. **Throughput:** how many WOTS+ attestations can a Solana program verify per
   instruction under realistic CU budgets?
2. **Stake weighting:** does 2/3-of-active-stake aggregation behave correctly
   across epoch rotation, including slashing-free offline attesters?
3. **Client cost:** what does key management for hash-based one-time signatures
   cost a browser wallet in practice (state growth, mint-once discipline,
   leaf synchronization)?

## Architecture

```
EVM chain (X Layer testnet)                Solana devnet
┌──────────────────────┐                  ┌──────────────────────────┐
│ AttestationOutbox    │  message hash    │ pq_attest (Anchor)       │
│  emit MessageHash(h) │ ───────────────▶ │  register attestation   │
└──────────────────────┘                  │  aggregate stake        │
        │                                  │  finalize @ >2/3 stake  │
        ▼ wots.py (reference signer)       └──────────────────────────┘
   WOTS+ signature over h                        ▲ stake in $SXL (SPL)
```

## Flow

1. `AttestationOutbox.sol` (X Layer testnet) records a message and emits its
   Keccak-256 hash `h`.
2. Any account staking ≥ 1,000 $SXL registers as an attester for the current
   epoch (epochs: 4 hours, indexed `u64`).
3. Each attester signs `h` with a WOTS+ one-time key
   (SHA-256, `n = 32`, `w = 8`, `len = 67`: 60 checksum chains + 7 checksum
   leaves). Public keys are registered once per epoch; leaves are burned on
   use and signing the same `h` twice is rejected.
4. The Solana program `pq_attest` verifies each signature against the
   registered WOTS+ public key, accumulates the attester's stake weight, and
   marks the message **attested** once signatures covering more than 2/3 of
   active epoch stake have been verified.

## Threats explicitly in scope for the test

- **Attester key reuse** (WOTS+ is one-shot): leaf bookkeeping is program state,
  not client trust.
- **Offline stake inflation:** stake from attesters who never sign still counts
  in the denominator, so the 2/3 threshold cannot be met by ignoring them.
- **Cross-epoch replay:** an attestation valid in epoch `e` cannot finalize a
  message in epoch `e+1`.
- **Post-quantum scope:** PQ coverage applies to attestation signatures only.
  Solana transactions and the EVM outbox remain Ed25519/ECDSA-signed. This is
  precisely the boundary the program measures.

## Repository layout

| Path | Content |
|---|---|
| `docs/ARCHITECTURE.md` | Accounts, PDA layout, CU budget analysis |
| `docs/VALIDATORS.md` | Attester registration, epochs, threat model |
| `docs/PQ_SIGNATURES.md` | WOTS+ parameter choice and rationale |
| `programs/pq_attest/` | Anchor program (Rust) |
| `contracts/` | EVM outbox (Solidity, X Layer testnet) |
| `client/wots.py` | Reference signer and self-test |
| `sdk/` | $SXL SPL token metadata and devnet mints |

## Running the self-test

```bash
python client/wots.py
```

Runs a WOTS+ sign/verify self-test against deterministic test vectors, including
a double-signing rejection case.

## Current limitations

- `wots.py` is the only executable component in this phase; the Anchor program
  and Solidity outbox are specification-complete but not yet deployed.
- Verify is ~67 SHA-256 chains per signature; CU cost per attestation is the
  primary metric under measurement.
- 2/3-stake finalization assumes honest stake registration; no slashing yet.
