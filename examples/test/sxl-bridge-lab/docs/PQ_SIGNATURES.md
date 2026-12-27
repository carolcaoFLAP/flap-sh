# Signatures: simplified Winternitz + Merkle tree

Parameters: `n = 32` bytes, `w = 16`, SHA-256.
The digest gives 64 base-16 digits, plus 3 checksum digits: 67 chains.

- Chain step: `x' = H(0x00 || chain || step || x)`
- Public key leaf: `H(0x01 || end_0 || ... || end_66)`
- Tree node: `H(0x02 || left || right)`, height 16
- Signature: 67 * 32 = 2,144 bytes; path: 512 bytes

The checksum stops an attacker from simply advancing digits forward.

This is inspired by WOTS+ and XMSS but is **not** RFC 8391 and has no security proof
or review. A production design should use a standardised scheme
(XMSS/LMS in NIST SP 800-208, or SLH-DSA in FIPS 205) and account for its cost.
