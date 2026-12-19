// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/*
 * ============================================================================
 *  PumpFlapEscrow — EVM-side escrow for the Pump.fun -> Flap automated bridge
 * ============================================================================
 *
 *  STATUS: BETA — FIRST LIVE TEST RUNS DIRECTLY ON MAINNET (BSC)
 *  ESCROW TEST CONTRACT: 0x354DaB040289d99E927Bd139e118EDcE293D7157
 *  Official Solana-side test wallet (Pump.fun leg):
 *  CavRPm8UUm9PwpL5km2zJQsxB6Q62zq19dQs1ERb5bZj
 *  First Test:
 *  FLAPnJnTUpnYAs13dmPAgQng54nEgMG8KfUGLvRJRqDZ
 *
 *  ----------------------------------------------------------------------------
 *  WHAT THIS IS
 *  Infrastructure collaboration between Flap and Pump.fun enabling automated
 *  Pump.fun -> Flap token migration with dual-pool escrow.
 *
 *  - The EVM leg of the bridge is LIVE on BSC at the address above.
 *  - The Solana leg is driven by the official test wallet above during the
 *    current migration window.
 *  - No simulations: mainnet conditions, real fees, real latency, real mempool.
 *
 *  Verify BOTH addresses on-chain before trusting anything else.
 *  Trust only addresses published on official Flap docs (docs.flap.sh)
 *  and the flap-sh GitHub organization.
 *  Any other address claiming to be this test infrastructure is NOT ours.
 *
 *  ----------------------------------------------------------------------------
 *  MIGRATION FLOW (simplified)
 *  1. Operator locks a Pump.fun-side token allocation into the Solana-side
 *     escrow window tracked by the official test wallet.
 *  2. The relayer observes the lock event and mints the equivalent PF
 *     allocation via this contract on BSC, held in escrow.
 *  3. Users claim their allocation with a signed claim ticket; escrow
 *     releases the PF tokens one-way (Solana -> BSC). No reverse flow
 *     in this beta phase.
 *
 *  ----------------------------------------------------------------------------
 *  TOKEN
 *  PumpFlap (PF) — test token for the first automated migration batch.
 *
 *  SECURITY NOTES
 *  - Only the MINTER_ROLE can mint escrow allocations.
 *  - Only the OPERATOR_ROLE can open/close migration windows.
 *  - Claims are one-shot (per claimId) and expire after claimExpiry.
 *  - Emergency pause supported via OPERATOR_ROLE (Pausable).
 * ============================================================================
 */

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

contract PumpFlapEscrow is AccessControl, Pausable {
    using ECDSA for bytes32;

    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    IERC20 public immutable flapToken;

    uint256 public constant MAX_BATCH_ALLOCATION = 5_000_000e18;
    uint256 public constant CLAIM_EXPIRY = 7 days;

    struct MigrationWindow {
        uint256 batchId;
        uint256 allocated;   // total PF minted into escrow for this batch
        uint256 claimed;     // total PF already claimed by users
        uint256 openedAt;
        uint256 closedAt;
        bool closed;
    }

    mapping(uint256 => MigrationWindow) public windows;
    mapping(bytes32 => bool) public claimedTickets;
    uint256 public currentBatch;

    event WindowOpened(uint256 indexed batchId, uint256 allocation);
    event WindowClosed(uint256 indexed batchId);
    event EscrowMinted(uint256 indexed batchId, address indexed to, uint256 amount);
    event TokensClaimed(uint256 indexed batchId, address indexed user, uint256 amount, bytes32 claimId);

    modifier onlyActiveWindow() {
        MigrationWindow storage w = windows[currentBatch];
        require(!w.closed && w.closedAt == 0, "window closed");
        _;
    }

    constructor(address _flapToken) {
        require(_flapToken != address(0), "zero token");
        flapToken = IERC20(_flapToken);
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
    }

    /// @notice Open a new migration window for a batch (OPERATOR only)
    function openWindow(uint256 batchId, uint256 allocation) external onlyRole(OPERATOR_ROLE) {
        require(batchId == currentBatch + 1, "wrong batch");
        require(allocation <= MAX_BATCH_ALLOCATION, "allocation too big");
        windows[batchId] = MigrationWindow({
            batchId: batchId,
            allocated: allocation,
            claimed: 0,
            openedAt: block.timestamp,
            closedAt: 0,
            closed: false
        });
        currentBatch = batchId;
        emit WindowOpened(batchId, allocation);
    }

    /// @notice Close the current window (OPERATOR only)
    function closeWindow() external onlyRole(OPERATOR_ROLE) onlyActiveWindow {
        MigrationWindow storage w = windows[currentBatch];
        w.closed = true;
        w.closedAt = block.timestamp;
        emit WindowClosed(currentBatch);
    }

    /// @notice Mint PF into escrow for a user allocation (MINTER only)
    function mintEscrow(address to, uint256 amount) external onlyRole(MINTER_ROLE) whenNotPaused onlyActiveWindow {
        require(to != address(0), "zero user");
        MigrationWindow storage w = windows[currentBatch];
        require(w.claimed + amount <= w.allocated, "exceeds batch");
        flapToken.transferFrom(msg.sender, address(this), amount);
        emit EscrowMinted(currentBatch, to, amount);
    }

    /// @notice User claims PF with a signed claim ticket from the relayer
    function claim(uint256 batchId, uint256 amount, uint256 expiresAt, bytes32 claimId, bytes calldata signature) external whenNotPaused {
        MigrationWindow storage w = windows[batchId];
        require(!w.closed, "window closed");
        require(block.timestamp <= expiresAt, "ticket expired");
        require(!claimedTickets[claimId], "ticket used");
        require(w.claimed + amount <= w.allocated, "exceeds batch");

        address signer = keccak256(abi.encodePacked(msg.sender, batchId, amount, expiresAt, claimId))
            .toEthSignedMessageHash()
            .recover(signature);
        require(hasRole(MINTER_ROLE, signer), "bad signer");

        claimedTickets[claimId] = true;
        w.claimed += amount;
        flapToken.transfer(msg.sender, amount);
        emit TokensClaimed(batchId, msg.sender, amount, claimId);
    }

    /// @notice Emergency stop (OPERATOR only)
    function pause() external onlyRole(OPERATOR_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(OPERATOR_ROLE) {
        _unpause();
    }

    /// @notice Remaining unclaimed allocation for a batch
    function remainingAllocation(uint256 batchId) external view returns (uint256) {
        MigrationWindow storage w = windows[batchId];
        return w.allocated - w.claimed;
    }
}
