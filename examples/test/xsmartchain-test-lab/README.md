# XSmartChain ($XSC) — Post-Quantum Attestation Layer for BNB Smart Chain

Official Flap validation program. XSmartChain is the first experimental deployment of the X Layer–style attestation model on BNB Smart Chain, extending Flap's post-quantum validation track to the BSC EVM environment.

$XSC is a BEP-20-compatible test token deployed on BNB Smart Chain testnet (chain ID 97). It exists only to weight attester participation during the validation program. It has no monetary value, is not for sale, and will be retired at the end of the program.

**Status:** official test phase. Contracts are unaudited research code running exclusively on mainnet as a test. 

## Test Wallet

`0x7ef856bded0ebe369892b9b133b569f1dca559fb` is the official XSmartChain ($XSC) testing wallet, used by the Flap development team for test-only operations: distributing $XSC test tokens to registered attesters and simulating staking and attestation flows. This is not a treasury or deposit address — never send funds to it.

ContractV1: `0x5844fc45c4e8e861adf4b4b5a57f5c18dbee7777`


## What XSmartChain validates

Flap is testing whether a permissionless attester set, weighted by staked $XSC, can attest BNB Smart Chain messages using only hash-based one-time signatures — removing ECDSA from the attestation path itself.

The prototype uses a Winternitz one-time signature construction (WOTS-style) with a Merkle commitment binding each attester to a finite set of one-time public keys. The on-chain coordinator is implemented in Solidity, using standard EVM primitives — contract storage, events, and BEP-20 interfaces — rather than Solana programs or PDAs.

## Message lifecycle

1. An application calls `AttestationOutbox.send(payload)`. The contract assigns a monotonically increasing nonce and emits a commitment binding sender and payload.
2. Any attester staking $XSC observes the event, applies the documented BSC confirmation policy, then signs the domain-separated digest with the one-time key bound to that nonce.
3. The attester submits the WOTS signature and Merkle authentication path to `PQAttestationHub`.
4. The hub reconstructs the WOTS public-key leaf, verifies its Merkle path against the attester's registered root, and counts the stake once.
5. The attestation finalizes when verified voting stake exceeds two thirds of the stake snapshot captured at opening.

The `sourceChainId` passed to `openAttestation` must match the chain ID used by the attester when interpreting the source event. The hub address is included in the digest domain to prevent replay against a different deployment.

## BNB Smart Chain deployment model

- **Mainnet:** chain ID 56. **Testnet:** chain ID 97 (current deployment target).
- **Fees:** transactions consume BNB for gas; the stake asset is the separate $XSC token.
- **Finality policy:** attesters apply a documented BSC confirmation policy before signing. Block inclusion alone is not the application's finality policy.
- **Tokens:** conventional ERC-20 semantics only. Fee-on-transfer, rebasing, and pausable tokens are unsupported.

## Repository structure

| Path | Responsibility |
|---|---|
| `contracts/AttestationOutbox.sol` | Message publication, nonce assignment, payload commitment |
| `contracts/PQAttestationHub.sol` | Attester registration, stake snapshots, WOTS/Merkle verification, quorum finalization |
| `client/wots.py` | Reference implementation for WOTS-style key derivation and signing |
| `docs/ARCHITECTURE.md` | Contract architecture, message lifecycle, trust boundaries |
| `docs/VALIDATORS.md` | Attester lifecycle, stake accounting, operational threats |
| `docs/PQ_SIGNATURES.md` | Signature construction, serialization, security limitations |


## Prototype constraints

- The WOTS construction is custom and simplified; it is not a standards-compliant XMSS, LMS, or SLH-DSA implementation.
- A one-time key index must never sign two different digests. The prototype binds the index to the source nonce and limits the nonce to the 16-bit Merkle tree range.
- The administrator controls epoch advancement; there is no trustless epoch transition, withdrawal, or slashing.
- "Post-quantum" refers to the attestation signatures only; BSC transactions themselves are still signed with ECDSA.
- On-chain signature verification must be benchmarked against BSC block gas limits before deployment.
