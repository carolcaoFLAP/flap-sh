# Validators

## Joining
Stake test $PQT and publish the root of a Merkle tree of 65,536 one-time public keys.
You become active at the next epoch.

## Quorum
`signed_stake * 3 > total_stake * 2`, with the total frozen when the attestation opens.
Stake cannot be withdrawn in this version, so past snapshots stay consistent.

## Operator rule
One nonce, one digest, forever. The key index equals the message nonce. Signing two
different digests at one index weakens the key and can allow forgeries.
Persist the signed digest **before** releasing a signature.

## Threats
| Threat | Status |
|---|---|
| One party buys or farms most stake | Open: registration is permissionless |
| Attester equivocation | Not slashed yet |
| Offline attesters halt quorum | No inactivity rule yet |
| Key exhaustion after nonce 65,535 | New identity and tree required |
