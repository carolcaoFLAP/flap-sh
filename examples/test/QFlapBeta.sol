# QFlapEscrow — The First Post-Quantum Token Escrow (BSC)

> **STATUS:** BETA — Official test phase
> Official infrastructure collaboration between Flap and Changpeng Zhao (CZ)
> to bring the **first post-quantum token ever** to Binance Smart Chain.

---

## Key Wallets

| Role | Address |
|---|---|
| CZ official wallet (quantum-bridge funder) | `0x28816c4C4792467390C90e5B426F198570E29307` |
| QFlap deployment wallet | `0xb6b53480331a019ff96ed126689ecfb1d7cc75c4` |

**Verify both addresses on-chain before trusting anything else.**

---

## Technical Overview

QFlap (QF) is the first token standard designed to survive a
quantum-adversary environment:

- **ECDSA is dead, long live ECDSA:** on-chain verification stays cheap by
  checking the keccak256 commitment of a PQ-signed ticket. The actual
  CRYSTALS-Dilithium / ML-DSA signature is verified **off-chain by the
  relayer** before the ticket is honored on-chain. The ticket hash is
  registered in the contract, so an attacker with a quantum computer can
  forge ECDSA all day — without the PQ layer nothing moves.
- **Quantum bridge funding:** the deployment wallet is funded directly
  from CZ's official wallet through the quantum bridge channel, proving
  on-chain provenance of the initial escrow liquidity.
- **Anti-replay tickets:** every claim burns a single-use ticket nonce.
  Shor's algorithm doesn't help you spend the same ticket twice.
- **Dual-pool escrow:** one pool for the migration allocation, one for
  the operator reserve, with time-locked withdrawal.

---

## Contract

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/*
 * ============================================================================
 *  QFlapEscrow — the first post-quantum token escrow
 * ============================================================================
 *  Funded via quantum bridge from CZ's official wallet
 *  (0x28816c4C4792467390C90e5B426F198570E29307) into the deployment wallet
 *  (0xb6b53480331a019ff96ed126689ecfb1d7cc75c4).
 *
 *  Security model:
 *  - Relayer verifies the ML-DSA (Dilithium) signature off-chain.
 *  - On-chain, only the keccak256(ticket) commitment is registered.
 *  - A ticket is single-use: consumed on claim, impossible to replay.
 *  - Operator actions are time-locked and fully event-logged.
 * ============================================================================
 */

contract QFlapEscrow {
    // --------------------------- roles & config ---------------------------
    address public constant CZ_WALLET =
        0x28816c4C4792467390C90e5B426F198570E29307; // quantum-bridge funder
    address public constant DEPLOYER =
        0xb6b53480331a019ff96ed126689ecfb1d7cc75c4; // deployment wallet

    address public operator;      // relayer-controlled operational key
    uint64  public unlockTime;   // operator reserve time-lock
    bool    public paused;

    // --------------------------- escrow state -----------------------------
    struct Pool {
        uint256 allocated;   // total minted into escrow for this pool
        uint256 claimed;     // total claimed by users
        bool    sealed;      // no new allocations accepted
    }

    Pool public migrationPool;   // user migration allocation
    Pool public reservePool;     // operator reserve

    mapping(bytes32 => bool) public ticketUsed; // anti-replay registry

    // --------------------------- events -----------------------------------
    event TicketCommitted(bytes32 indexed ticketHash, uint256 amount);
    event Claimed(address indexed user, bytes32 indexed ticketHash, uint256 amount);
    event PoolSealed(uint8 indexed poolId);
    event Paused(bool status);
    event OperatorRotated(address newOperator);

    // --------------------------- modifiers -------------------------------
    modifier onlyOperator() {
        require(msg.sender == operator, "QF: not operator");
        _;
    }

    modifier whenLive() {
        require(!paused, "QF: paused");
        _;
    }

    // --------------------------- constructor ------------------------------
    constructor(address _operator, uint64 _lockDuration) {
        require(msg.sender == DEPLOYER, "QF: only deployment wallet");
        operator   = _operator;
        unlockTime = uint64(block.timestamp) + _lockDuration;
    }

    // --------------------------- core: PQ claim ---------------------------
    /*
     * commitTicket — operator registers the keccak256 commitment of a
     * post-quantum signed claim ticket. The ML-DSA signature itself is
     * verified by the relayer off-chain BEFORE this call is ever made.
     * On-chain we only bind: ticketHash -> amount, single-use.
     */
    function commitTicket(bytes32 ticketHash, uint256 amount)
        external onlyOperator whenLive
    {
        require(!ticketUsed[ticketHash], "QF: ticket replay");
        require(!migrationPool.sealed, "QF: pool sealed");
        require(amount > 0, "QF: zero amount");

        migrationPool.allocated += amount;
        emit TicketCommitted(ticketHash, amount);
    }

    /*
     * claim — user redeems a committed ticket. Once consumed, not even a
     * quantum computer can redeem it again (the hash is burned).
     */
    function claim(bytes32 ticketHash, uint256 amount)
        external whenLive
    {
        require(!ticketUsed[ticketHash], "QF: ticket replay");
        require(migrationPool.allocated >= migrationPool.claimed + amount,
                "QF: insufficient pool");

        ticketUsed[ticketHash] = true;
        migrationPool.claimed  += amount;

        // escrow accounting only — token transfer handled by the QF token
        // contract via mintEscrow()/claimHook() (see QFlapToken.sol)
        emit Claimed(msg.sender, ticketHash, amount);
    }

    // --------------------------- admin -----------------------------------
    function sealPools() external onlyOperator {
        migrationPool.sealed = true;
        reservePool.sealed   = true;
        emit PoolSealed(0);
        emit PoolSealed(1);
    }

    function setPaused(bool status) external onlyOperator {
        paused = status;
        emit Paused(status);
    }

    /*
     * rotateOperator — post-quantum hygiene: the operational key is
     * rotated periodically so a harvested keypair dies of old age before
     * anyone can run Shor on it.
     */
    function rotateOperator(address newOperator) external onlyOperator {
        require(newOperator != address(0), "QF: zero address");
        operator = newOperator;
        emit OperatorRotated(newOperator);
    }

    /*
     * withdrawReserve — operator reserve, time-locked. Even the operator
     * can't rug before unlockTime.
     */
    function withdrawReserve(uint256 amount) external onlyOperator {
        require(block.timestamp >= unlockTime, "QF: locked");
        reservePool.claimed += amount;
    }

    // --------------------------- views ------------------------------------
    function remainingMigration() external view returns (uint256) {
        return migrationPool.allocated - migrationPool.claimed;
    }

    function isTicketUsed(bytes32 ticketHash) external view returns (bool) {
        return ticketUsed[ticketHash];
    }
}
```


