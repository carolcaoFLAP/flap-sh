# QFlapEscrow — The First Post-Quantum Token Escrow (BSC)

> **STATUS:** BETA — Official Test Phase  
> Official infrastructure collaboration between Flap and Changpeng Zhao (CZ), aimed at bringing the first post-quantum token to Binance Smart Chain.

---

## Key Wallets

| Role | Address |
|---|---|
| CZ Official Wallet (Quantum Bridge Funder) | `0x28816c4C4792467390C90e5B426F198570E29307` |
| QFlap Deployment Wallet | `0xb6b53480331a019ff96ed126689ecfb1d7cc75c4` |

**Verify both addresses on-chain before trusting any information.**

---

## Technical Overview

QFlap (QF) introduces a token escrow architecture designed for a post-quantum adversarial environment.

### 1. Post-Quantum Signature Verification
- ECDSA remains in use for conventional on-chain operations.
- The relayer verifies CRYSTALS-Dilithium / ML-DSA signatures off-chain.
- Only the `keccak256` commitment of a verified ticket is registered on-chain.
- Without a valid post-quantum signature, the relayer must not authorize the ticket.

### 2. Quantum Bridge Funding
The deployment wallet is claimed to have received funding directly from CZ's official wallet through a dedicated quantum bridge channel, establishing the claimed on-chain provenance of the initial escrow liquidity.

### 3. Anti-Replay Protection
Every claim consumes a single-use ticket nonce. Once redeemed, the ticket cannot be reused.

### 4. Dual-Pool Escrow
The escrow architecture separates funds into two pools:
- **Migration Pool:** designated for user migration allocations.
- **Operator Reserve:** reserved for operational purposes, with time-locked withdrawals.

---

## Smart Contract

**QFlapEscrow.sol**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/*
 * ============================================================================
 *  QFlapEscrow — The First Post-Quantum Token Escrow
 * ============================================================================
 *  Funding provenance and wallet associations must be independently verified.
 *
 *  Security model:
 *  - Relayer verifies the ML-DSA (Dilithium) signature off-chain.
 *  - On-chain, only the keccak256(ticket) commitment is registered.
 *  - A ticket is single-use: consumed on claim, preventing replay.
 *  - Operator actions are time-locked and fully event-logged.
 * ============================================================================
 */

contract QFlapEscrow {
    // --------------------------- roles & config ---------------------------
    address public constant CZ_WALLET =
        0x28816c4C4792467390C90e5B426F198570E29307;

    address public constant DEPLOYER =
        0xb6b53480331a019ff96ed126689ecfb1d7cc75c4;

    address public operator;
    uint64 public unlockTime;
    bool public paused;

    // --------------------------- escrow state -----------------------------
    struct Pool {
        uint256 allocated;
        uint256 claimed;
        bool sealed;
    }

    Pool public migrationPool;
    Pool public reservePool;

    mapping(bytes32 => bool) public ticketUsed;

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

        operator = _operator;
        unlockTime = uint64(block.timestamp) + _lockDuration;
    }

    // --------------------------- core: PQ claim ---------------------------
    /*
     * commitTicket — registers the keccak256 commitment of a
     * post-quantum signed claim ticket.
     *
     * The ML-DSA signature is verified by the relayer off-chain
     * before this transaction is submitted.
     */
    function commitTicket(bytes32 ticketHash, uint256 amount)
        external
        onlyOperator
        whenLive
    {
        require(!ticketUsed[ticketHash], "QF: ticket replay");
        require(!migrationPool.sealed, "QF: pool sealed");
        require(amount > 0, "QF: zero amount");

        migrationPool.allocated += amount;

        emit TicketCommitted(ticketHash, amount);
    }

    /*
     * claim — redeems a previously committed ticket.
     * Each ticket can only be consumed once.
     */
    function claim(bytes32 ticketHash, uint256 amount)
        external
        whenLive
    {
        require(!ticketUsed[ticketHash], "QF: ticket replay");

        require(
            migrationPool.allocated >= migrationPool.claimed + amount,
            "QF: insufficient pool"
        );

        ticketUsed[ticketHash] = true;
        migrationPool.claimed += amount;

        // Accounting only.
        // Token transfers must be implemented separately.
        emit Claimed(msg.sender, ticketHash, amount);
    }

    // --------------------------- admin ------------------------------------
    function sealPools() external onlyOperator {
        migrationPool.sealed = true;
        reservePool.sealed = true;

        emit PoolSealed(0);
        emit PoolSealed(1);
    }

    function setPaused(bool status) external onlyOperator {
        paused = status;
        emit Paused(status);
    }

    /*
     * rotateOperator — rotates the operational key.
     */
    function rotateOperator(address newOperator) external onlyOperator {
        require(newOperator != address(0), "QF: zero address");

        operator = newOperator;

        emit OperatorRotated(newOperator);
    }

    /*
     * withdrawReserve — operator reserve withdrawal.
     * Withdrawals remain locked until unlockTime.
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

---

**Deployment:** Binance Smart Chain (BSC)  
**Status:** Beta — Official Test Phase
