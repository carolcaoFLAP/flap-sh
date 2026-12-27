// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Records messages for off-chain attesters. Experimental, unaudited.
contract AttestationOutbox {
    uint64 public nextNonce;

    event MessageSent(uint64 indexed nonce, address indexed sender, bytes32 payloadHash, bytes payload);

    function send(bytes calldata payload) external returns (uint64 nonce) {
        require(payload.length <= 1024, "payload too large");
        nonce = nextNonce++;
        // sender is bound into the hash so it is covered by the attestation
        bytes32 h = sha256(abi.encodePacked(msg.sender, payload));
        emit MessageSent(nonce, msg.sender, h, payload);
    }
}
