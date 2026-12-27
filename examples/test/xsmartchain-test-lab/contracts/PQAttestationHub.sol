// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

/// @title PQAttestationHub
/// @notice Experimental post-quantum message-attestation coordinator for BNB Smart Chain.
/// @dev Uses SHA-256 precompile and a project-specific WOTS/Merkle construction.
///      Unaudited. Do not use to secure production assets.
contract PQAttestationHub {
    uint256 public constant TREE_HEIGHT = 16;
    uint256 public constant WOTS_CHAINS = 67;
    uint256 public constant SIGNATURE_BYTES = (WOTS_CHAINS + TREE_HEIGHT) * 32;

    IERC20 public immutable stakeToken;
    address public admin;
    uint64 public epoch;
    uint256 public activeStake;
    uint256 public pendingStake;

    struct Validator {
        bytes32 merkleRoot;
        uint256 stake;
        uint64 joinedEpoch;
        bool exists;
    }

    struct Attestation {
        bytes32 digest;
        uint64 sourceNonce;
        uint64 openedEpoch;
        uint256 stakeSnapshot;
        uint256 signedStake;
        bool finalized;
    }

    mapping(address => Validator) public validators;
    mapping(bytes32 => Attestation) public attestations;
    mapping(bytes32 => mapping(address => bool)) public hasVoted;

    event ValidatorRegistered(address indexed validator, bytes32 indexed merkleRoot, uint256 stake, uint64 activationEpoch);
    event EpochAdvanced(uint64 indexed epoch, uint256 activeStake);
    event AttestationOpened(bytes32 indexed digest, uint64 indexed sourceNonce, uint64 epoch, uint256 stakeSnapshot);
    event VoteVerified(bytes32 indexed digest, address indexed validator, uint256 stake, uint256 signedStake);
    event AttestationFinalized(bytes32 indexed digest, uint256 signedStake, uint256 stakeSnapshot);

    error Unauthorized();
    error InvalidStake();
    error InvalidDigest();
    error InvalidNonce();
    error InvalidSignatureLength();
    error ValidatorAlreadyRegistered();
    error ValidatorInactive();
    error DuplicateVote();
    error InvalidMerkleProof();

    modifier onlyAdmin() {
        if (msg.sender != admin) revert Unauthorized();
        _;
    }

    constructor(address token) {
        require(token != address(0), "zero token");
        stakeToken = IERC20(token);
        admin = msg.sender;
    }

    function registerValidator(bytes32 merkleRoot, uint256 amount) external {
        if (amount == 0 || merkleRoot == bytes32(0)) revert InvalidStake();
        if (validators[msg.sender].exists) revert ValidatorAlreadyRegistered();
        if (!stakeToken.transferFrom(msg.sender, address(this), amount)) revert InvalidStake();

        validators[msg.sender] = Validator(merkleRoot, amount, epoch + 1, true);
        pendingStake += amount;
        emit ValidatorRegistered(msg.sender, merkleRoot, amount, epoch + 1);
    }

    /// @notice Activates stake queued during the preceding epoch.
    /// @dev The administrator is a trust assumption in this prototype.
    function advanceEpoch() external onlyAdmin {
        epoch += 1;
        activeStake += pendingStake;
        pendingStake = 0;
        emit EpochAdvanced(epoch, activeStake);
    }

    /// @notice Opens an attestation for a message emitted by an EVM outbox.
    function openAttestation(uint64 sourceNonce, uint256 sourceChainId, address sourceOutbox, bytes32 payloadHash)
        external returns (bytes32 digest)
    {
        if (sourceNonce >= (1 << TREE_HEIGHT)) revert InvalidNonce();
        digest = sha256(abi.encodePacked(
            "PQBL_MSG", address(this), sourceChainId, sourceOutbox, sourceNonce, payloadHash
        ));
        if (attestations[digest].digest != bytes32(0)) revert InvalidDigest();
        if (activeStake == 0) revert InvalidStake();

        attestations[digest] = Attestation(digest, sourceNonce, epoch, activeStake, 0, false);
        emit AttestationOpened(digest, sourceNonce, epoch, activeStake);
    }

    /// @notice Verifies a complete WOTS signature and Merkle authentication path.
    /// @dev 67 WOTS elements followed by 16 Merkle siblings, all 32 bytes each.
    function submitVote(bytes32 digest, bytes calldata signatureAndPath) external {
        Attestation storage att = attestations[digest];
        Validator storage validator = validators[msg.sender];

        if (att.digest == bytes32(0) || att.finalized) revert InvalidDigest();
        if (!validator.exists || validator.joinedEpoch > att.openedEpoch) revert ValidatorInactive();
        if (hasVoted[digest][msg.sender]) revert DuplicateVote();
        if (signatureAndPath.length != SIGNATURE_BYTES) revert InvalidSignatureLength();

        bytes memory sig = signatureAndPath;
        uint8[WOTS_CHAINS] memory msgDigits = _digits(digest);
        bytes memory leafInput = abi.encodePacked(bytes1(0x01));

        for (uint256 i = 0; i < WOTS_CHAINS; ++i) {
            bytes32 element;
            assembly { element := mload(add(add(sig, 32), mul(i, 32))) }
            for (uint256 step = msgDigits[i]; step < 15; ++step) {
                element = sha256(abi.encodePacked(bytes1(0x00), bytes1(uint8(i)), bytes1(uint8(step)), element));
            }
            leafInput = bytes.concat(leafInput, abi.encodePacked(element));
        }

        bytes32 node = sha256(leafInput);
        for (uint256 h = 0; h < TREE_HEIGHT; ++h) {
            bytes32 sibling;
            assembly { sibling := mload(add(add(sig, 32), mul(add(WOTS_CHAINS, h), 32))) }
            if (((uint256(att.sourceNonce) >> h) & 1) == 0) {
                node = sha256(abi.encodePacked(bytes1(0x02), node, sibling));
            } else {
                node = sha256(abi.encodePacked(bytes1(0x02), sibling, node));
            }
        }
        if (node != validator.merkleRoot) revert InvalidMerkleProof();

        hasVoted[digest][msg.sender] = true;
        att.signedStake += validator.stake;
        emit VoteVerified(digest, msg.sender, validator.stake, att.signedStake);

        if (att.signedStake * 3 > att.stakeSnapshot * 2) {
            att.finalized = true;
            emit AttestationFinalized(digest, att.signedStake, att.stakeSnapshot);
        }
    }

    function _digits(bytes32 digest) private pure returns (uint8[WOTS_CHAINS] memory out) {
        uint256 checksum;
        for (uint256 i = 0; i < 32; ++i) {
            uint8 b = uint8(digest[i]);
            uint8 hi = b >> 4;
            uint8 lo = b & 0x0f;
            out[2 * i] = hi;
            out[2 * i + 1] = lo;
            checksum += 15 - hi;
            checksum += 15 - lo;
        }
        out[64] = uint8((checksum >> 8) & 0x0f);
        out[65] = uint8((checksum >> 4) & 0x0f);
        out[66] = uint8(checksum & 0x0f);
    }

    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "zero admin");
        admin = newAdmin;
    }
}
