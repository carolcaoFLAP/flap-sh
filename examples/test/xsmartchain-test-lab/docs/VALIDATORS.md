# Validator Operations and Threat Model

## Registration and activation

A validator generates a finite Merkle tree containing 65,536 one-time public-key leaves. It deposits the configured BEP-20-compatible stake token by approving `PQAttestationHub` and calling `registerValidator(merkleRoot, amount)`.

Registration transfers stake into the hub and records the validator's root, stake amount, and activation epoch. Deposits are added to `pendingStake`; they do not count toward the current quorum. The administrator activates pending deposits by calling `advanceEpoch`. A validator becomes eligible for attestations opened in its `joinedEpoch` or later.

The contract currently permits one registration per EVM address. There is no top-up, withdrawal, delegation, slashing, key rotation, or replacement-root flow. Operators should treat the registered root and stake as immutable for this prototype.

## Quorum accounting

When an attestation is opened, the hub snapshots `activeStake`. A validator's stake contributes only after its signature and Merkle path have been verified on-chain. Each `(attestation digest, validator address)` pair can be counted once.

The threshold is strict:

`signedStake * 3 > stakeSnapshot * 2`

Exactly two thirds is not sufficient. The snapshot prevents later registrations from changing the denominator of an already-open attestation. Because this version does not support withdrawal or slashing, the accounting model is deliberately limited.

## One-time key discipline

The key index is derived from the source message nonce. The same validator must sign at most one digest for a given nonce and key tree. Reusing a WOTS one-time key for different messages can expose enough chain information to undermine signature security.

Operational requirements:

- Persist the `(tree identity, key index, digest)` reservation durably before producing or releasing a signature.
- Refuse to sign if that key index has already been reserved for another digest.
- Back up the seed securely and restrict access to the signing process.
- Never regenerate a tree under the same registered root from an uncertain or partially restored seed.
- Rotate to a new validator identity and Merkle root before exhausting the 65,536 available indices.

The contract prevents duplicate votes for the same attestation, but it cannot detect that an operator has reused a one-time key off-chain to sign a different digest.

## Threat register

| Threat | Current treatment | Remaining exposure |
|---|---|---|
| One operator controls most deposited stake | Permissionless registration | Stake concentration can dominate quorum |
| Validator equivocation | No slashing mechanism | Conflicting signatures are not economically penalized |
| Offline validators | No inactivity policy | Quorum may never be reached |
| WOTS key reuse | Operational rule; nonce selects index | Contract cannot observe off-chain key reuse |
| Nonce exhaustion | 16-bit index space | New tree and validator identity required |
| Malicious stake token | Conventional ERC-20 transfer interface | Fee-on-transfer or adversarial token behavior unsupported |
| Admin compromise | Single administrator | Epoch transitions and governance are centralized |
| Invalid source event | Attester-side checks only | Hub does not verify source-chain inclusion or finality |
| Gas griefing / fee spikes | No mitigation | Submission economics and liveness require analysis |

## BNB Smart Chain operations

Validators and relayers submit ordinary EVM transactions and pay gas in BNB. Operators must configure the correct RPC endpoint, chain ID, contract addresses, and confirmation/finality policy for the selected network. Mainnet and testnet deployments must use separate stake tokens, validator roots, and operational keys.

Do not reuse a validator's one-time key tree across networks or hub deployments unless the signed domain and key-management policy explicitly make that safe. The current contract binds the hub address and source chain ID into the digest, but a production revision should add an explicit destination chain ID and protocol version.
