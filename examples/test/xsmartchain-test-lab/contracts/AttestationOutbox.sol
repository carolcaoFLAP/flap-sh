// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title AttestationOutbox
/// @notice Emits source messages for independent off-chain attesters.
/// @dev Deploy on BNB Smart Chain or another EVM source chain. Experimental and unaudited.
contract AttestationOutbox {
    uint64 public nextNonce;
    event MessageSent(uint64 indexed nonce, address indexed sender, bytes32 payloadHash, bytes payload);

    function send(bytes calldata payload) external returns (uint64 nonce) {
        require(payload.length <= 1024, "payload too large");
        nonce = nextNonce++;
        bytes32 payloadHash = sha256(abi.encodePacked(msg.sender, payload));
        emit MessageSent(nonce, msg.sender, payloadHash, payload);
    }
}
