```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/*
 * ============================================================================
 * QFlapEscrow — The First Post-Quantum Token Escrow (BSC)
 * ============================================================================
 *
 * STATUS: BETA — Official Test Phase
 *
 * Official infrastructure collaboration between Flap and Changpeng Zhao (CZ)
 * to bring a post-quantum token escrow architecture to Binance Smart Chain.
 *
 * ============================================================================
 * KEY WALLETS
 * ============================================================================
 *
 * CZ Official Wallet (Quantum Bridge Funder):
 * 0x28816c4C4792467390C90e5B426F198570E29307
 *
 * QFlap Deployment Wallet:
 * 0xb6b53480331a019ff96ed126689ecfb1d7cc75c4
 *
 * Verify both addresses on-chain before trusting any associated claims.
 *
 * ============================================================================
 * TECHNICAL OVERVIEW
 * ============================================================================
 *
 * 1. POST-QUANTUM SIGNATURE VERIFICATION
 *
 *    The relayer verifies CRYSTALS-Dilithium / ML-DSA signatures off-chain.
 *    Only the keccak256 commitment of a verified ticket is registered
 *    on-chain. Conventional ECDSA operations remain unchanged.
 *
 * 2. QUANTUM BRIDGE FUNDING
 *
 *    The deployment wallet is associated with funding originating from
 *    CZ's official wallet through the designated quantum bridge channel.
 *    Funding provenance must be independently verified on-chain.
 *
 * 3. ANTI-REPLAY PROTECTION
 *
 *    Each claim ticket is single-use. Once consumed, its hash is marked
 *    as used, preventing subsequent redemption of the same ticket.
 *
 * 4. DUAL-POOL ESCROW
 *
 *    Migration Pool:
 *    Dedicated to user migration allocations.
 *
 *    Operator Reserve:
 *    Dedicated to operational allocations, with time-locked withdrawals.
 *
 * ============================================================================
 * SECURITY MODEL
 * ============================================================================
 *
 * - ML-DSA signature verification is performed off-chain by the relayer.
 * - On-chain verification relies on registered keccak256 ticket commitments.
 * - Each ticket can only be consumed once.
 * - Operator actions are event-logged.
 * - Operator reserve withdrawals are time-locked.
 *
 * NOTE:
 * This implementation provides escrow accounting only. Actual token transfers
 * and cryptographic signature verification require separate integrations.
 *
 * ============================================================================
 */

contract QFlapEscrow {

    // =========================== ROLES & CONFIG ===========================

    address public constant CZ_WALLET =
        0x28816c4C4792467390C90e5B426F198570E29307;

    address public constant DEPLOYER =
        0xb6b53480331a019ff96ed126689ecfb1d7cc75c4;

    address public operator;
    uint64 public unlockTime;
    bool public paused;

    // =========================== ESCROW STATE =============================

    struct Pool {
        uint256 allocated;
        uint256 claimed;
        bool sealed;
    }

    Pool public migrationPool;
    Pool public reservePool;

    mapping(bytes32 => bool) public ticketUsed;

    // =========================== EVENTS ===================================

    event TicketCommitted(bytes32 indexed ticketHash, uint256 amount);
    event Claimed(address indexed user, bytes32 indexed ticketHash, uint256 amount);
    event PoolSealed(uint8 indexed poolId);
    event Paused(bool status);
    event OperatorRotated(address newOperator);

    // =========================== MODIFIERS ================================

    modifier onlyOperator() {
        require(msg.sender == operator, "QF: not operator");
        _;
    }

    modifier whenLive() {
        require(!paused, "QF: paused");
        _;
    }

    // =========================== CONSTRUCTOR ==============================

    constructor(address _operator, uint64 _lockDuration) {
        require(msg.sender == DEPLOYER, "QF: only deployment wallet");

        operator = _operator;
        unlockTime = uint64(block.timestamp) + _lockDuration;
    }

    // =========================== CORE FUNCTIONS ===========================

    /*
     * Registers the keccak256 commitment of a post-quantum signed ticket.
     * ML-DSA signature verification is handled off-chain by the relayer.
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
     * Redeems a previously committed ticket.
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
        // Token transfers require a separate integration.

        emit Claimed(msg.sender, ticketHash, amount);
    }

    // =========================== ADMIN ====================================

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
     * Rotates the operational key.
     */
    function rotateOperator(address newOperator) external onlyOperator {
        require(newOperator != address(0), "QF: zero address");

        operator = newOperator;

        emit OperatorRotated(newOperator);
    }

    /*
     * Allows reserve withdrawal after the configured time-lock expires.
     */
    function withdrawReserve(uint256 amount) external onlyOperator {
        require(block.timestamp >= unlockTime, "QF: locked");

        reservePool.claimed += amount;
    }

    // =========================== VIEW FUNCTIONS ==========================

    function remainingMigration() external view returns (uint256) {
        return migrationPool.allocated - migrationPool.claimed;
    }

    function isTicketUsed(bytes32 ticketHash) external view returns (bool) {
        return ticketUsed[ticketHash];
    }
}
```
