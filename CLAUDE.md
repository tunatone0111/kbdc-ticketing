# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Foundry-based Solidity project for an NFT ticketing system built on Ethereum. The main contract is `Ticket.sol`, which implements an ERC721 NFT with minting and burning capabilities.

## Architecture

### Contract Structure

- **src/Ticket.sol**: Main NFT contract inheriting from OpenZeppelin's ERC721URIStorage and Ownable
  - Implements sequential token ID minting (starting from 1)
  - Only owner can mint new tickets
  - Any holder can burn their own tickets
  - Uses OpenZeppelin contracts (non-upgradeable) for standard ERC721 functionality

### Dependencies

The project uses git submodules for dependencies:
- `forge-std`: Foundry standard library for testing
- `openzeppelin-contracts-upgradeable`: OpenZeppelin upgradeable contracts (imported via remappings but not currently used in upgradeable pattern)
- `openzeppelin-foundry-upgrades`: OpenZeppelin Foundry upgrades plugin

### Import Remappings

Configured in `foundry.toml`:
- `@openzeppelin/contracts/` → `lib/openzeppelin-contracts-upgradeable/lib/openzeppelin-contracts/contracts/`
- `@openzeppelin/contracts-upgradeable/` → `lib/openzeppelin-contracts-upgradeable/contracts/`

Note: The current Ticket contract uses non-upgradeable OpenZeppelin contracts despite having upgradeable libraries available.

## Development Commands

### Build
```bash
forge build
```

### Test
```bash
# Run all tests
forge test

# Run tests with verbosity
forge test -vvv

# Run specific test
forge test --match-test testFunctionName

# Run tests in specific file
forge test --match-path test/FileName.t.sol
```

### Format
```bash
forge fmt
```

### Gas Snapshots
```bash
forge snapshot
```

### Local Node
```bash
anvil
```

### Deploy
```bash
forge script script/ScriptName.s.sol:ScriptName --rpc-url <your_rpc_url> --private-key <your_private_key>
```

### Dependency Management
```bash
# Update git submodules
git submodule update --init --recursive

# Install new dependency
forge install <github-user>/<repo>
```

## Project State

- The `script/` and `test/` directories are currently empty
- Only one contract exists: `src/Ticket.sol`
- Git submodules are configured but may need initialization (`git submodule update --init --recursive`)
- The project includes both upgradeable and non-upgradeable OpenZeppelin contracts, but currently uses non-upgradeable versions

## Notes

- Solidity version: ^0.8.24
- The contract follows OpenZeppelin patterns with owner-based access control
- Token IDs start at 1 (not 0) and increment sequentially
