# Hash-Based Signatures: WOTS-Style Chains and a Merkle Commitment

## Construction parameters

The reference implementation uses a 32-byte message digest, SHA-256, Winternitz parameter `w = 16`, 67 chains, Merkle tree height 16, and 65,536 one-time public-key leaves.

The digest is expanded into 64 hexadecimal digits in the range 0–15. A three-digit checksum is appended, producing 67 chain positions. The checksum is the sum of `15 - digit` over the 64 message digits, encoded as three base-16 digits.

## Hash domains

Distinct one-byte prefixes separate operations:

- Chain step: `SHA256(0x00 || chain_index || step_index || value)`
- WOTS leaf: `SHA256(0x01 || endpoint_0 || ... || endpoint_66)`
- Merkle parent: `SHA256(0x02 || left_child || right_child)`

Each WOTS secret element is derived from a seed, a 32-bit little-endian key index, and the chain index. The signature publishes each chain element advanced by the corresponding message digit. Verification advances each published element to the end of its chain, reconstructs the leaf, and checks the 16-sibling authentication path against the validator's committed Merkle root.

## Serialization and EVM verification

The signature is serialized as 67 consecutive 32-byte WOTS elements followed by 16 consecutive 32-byte Merkle siblings:

`(67 + 16) * 32 = 2,656 bytes`

`PQAttestationHub.submitVote` accepts this complete byte sequence as calldata. The verifier uses the EVM SHA-256 precompile through Solidity's `sha256` primitive. The EVM implementation must remain byte-for-byte compatible with `client/wots.py`; test vectors should cover digit extraction, chain derivation, leaf construction, path ordering, and final root equality.

## Security status and standards

This is an educational, project-specific WOTS-style construction. It is inspired by Winternitz one-time signatures and Merkle aggregation, but it is not a conforming implementation of XMSS, LMS, or SLH-DSA. It has no formal security proof, independent cryptographic review, or production-grade key-management specification.

For a production design, evaluate standardized schemes and their implementation requirements, including XMSS/LMS as specified in NIST SP 800-208 or SLH-DSA in FIPS 205. The choice must account for stateful-signature safety, key exhaustion, signature size, verification cost, implementation maturity, and target-chain gas economics. Do not describe this prototype as quantum-proof or quantum-safe; it is an experiment with hash-based signatures intended to explore post-quantum design considerations.
