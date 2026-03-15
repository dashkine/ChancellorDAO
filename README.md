# ChancellorDAO

A Clarity smart contract deployed on the Stacks blockchain that governs institutional rule-making, administrative policy adoption, and academic governance workflows on-chain. ChancellorDAO provides a structured, auditable, and permissioned governance system for universities, academic institutions, or any organization that requires multi-tiered administrative decision-making.

---

## Table of Contents

- [Overview](#overview)
- [Roles](#roles)
- [Proposal Types](#proposal-types)
- [Proposal Lifecycle](#proposal-lifecycle)
- [Governance Parameters](#governance-parameters)
- [Contract Functions](#contract-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Chancellor Management](#chancellor-management)
  - [Dean Management](#dean-management)
  - [Member Management](#member-management)
  - [Proposal Submission](#proposal-submission)
  - [Proposal Lifecycle Functions](#proposal-lifecycle-functions)
  - [Voting](#voting)
  - [Tallying and Finalization](#tallying-and-finalization)
  - [Execution and Expiry](#execution-and-expiry)
- [Error Codes](#error-codes)
- [Events](#events)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

ChancellorDAO encodes the governance structure of an academic or administrative institution into a transparent, tamper-proof on-chain system. Proposals progress through a well-defined lifecycle from draft through voting to execution or expiry. All actions emit structured on-chain events for off-chain indexing and auditing.

The contract deployer automatically becomes the first Chancellor and is registered as voting member index 0, giving them immediate governance rights upon deployment.

---

## Roles

| Role | Description | Permissions |
|---|---|---|
| Chancellor | Supreme administrator of the DAO | Appoint/remove deans, add/remove members, sponsor proposals, activate/cancel proposals, vote, execute proposals, transfer chancellorship |
| Dean | Faculty-level administrator | Add/remove members, sponsor proposals, activate/cancel proposals, vote, execute proposals |
| Member | Voting participant (faculty, staff, or elected representative) | Submit proposals, activate own proposals, cancel own proposals, vote |

Any address holding at least one of the above roles is considered a governance actor.

---

## Proposal Types

| ID | Name | Description |
|---|---|---|
| `0` | RULE | New or amended institutional rule |
| `1` | POLICY | Administrative policy adoption |
| `2` | ACADEMIC | Academic governance action (curriculum changes, degree approvals, etc.) |
| `3` | EMERGENCY | Fast-track resolution subject to a shorter voting window and higher approval threshold |

---

## Proposal Lifecycle

```
draft  -->  active  -->  passed  -->  executed
                    -->  rejected
                    -->  cancelled
                                 -->  expired
```

1. **Draft**: A proposal is submitted and exists but voting has not opened.
2. **Active**: The proposer, a dean, or the chancellor activates the proposal, opening the voting window.
3. **Passed / Rejected**: After the voting window closes, any caller may finalize the proposal. The contract evaluates quorum and approval thresholds to determine the outcome.
4. **Executed**: A passed proposal is actioned by the chancellor or a dean within the execution window. An on-chain note is recorded.
5. **Expired**: A passed proposal whose execution window elapsed without execution transitions to expired.
6. **Cancelled**: A draft or active proposal withdrawn by the proposer, a dean, or the chancellor.

---

## Governance Parameters

All block-based durations assume approximately 10 minutes per Stacks block.

| Parameter | Standard | Emergency |
|---|---|---|
| Voting duration | 1008 blocks (~7 days) | 144 blocks (~1 day) |
| Execution window | 432 blocks (~3 days) | 432 blocks (~3 days) |
| Quorum (votes-for / total members) | 33% (3300 bp) | 50% (5000 bp) |
| Approval threshold (votes-for / votes-cast) | 51% (5100 bp) | 66% (6600 bp) |

Basis points (bp) are used for all threshold calculations where `10000 bp = 100%`. Abstain votes do not count toward or against the approval threshold but are recorded on-chain.

---

## Contract Functions

### Read-Only Functions

---

#### `get-chancellor`

```clarity
(get-chancellor) -> principal
```

Returns the principal address of the current chancellor.

---

#### `is-chancellor`

```clarity
(is-chancellor (addr principal)) -> bool
```

Returns `true` if the given address is the current chancellor.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to check |

---

#### `is-dean`

```clarity
(is-dean (addr principal)) -> bool
```

Returns `true` if the given address holds the dean role.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to check |

---

#### `is-member`

```clarity
(is-member (addr principal)) -> bool
```

Returns `true` if the given address is a registered voting member.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to check |

---

#### `is-governance-actor`

```clarity
(is-governance-actor (addr principal)) -> bool
```

Returns `true` if the given address is a chancellor, dean, or member.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to check |

---

#### `get-proposal`

```clarity
(get-proposal (proposal-id uint)) -> (optional {...})
```

Returns the full proposal tuple for the given ID, or `none` if it does not exist.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to retrieve |

Returned fields: `proposer`, `proposal-type`, `title`, `content`, `state`, `created-at`, `vote-start`, `vote-end`, `exec-deadline`, `votes-for`, `votes-against`, `votes-abstain`, `executed-by`.

---

#### `get-vote-receipt`

```clarity
(get-vote-receipt (proposal-id uint) (voter principal)) -> (optional { vote: uint, cast-at: uint })
```

Returns the vote receipt for a specific voter on a specific proposal, or `none` if they have not voted.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal |
| `voter` | `principal` | Address of the voter |

---

#### `get-proposal-count`

```clarity
(get-proposal-count) -> uint
```

Returns the total number of proposals ever submitted (including all states).

---

#### `get-member-count`

```clarity
(get-member-count) -> uint
```

Returns the current number of active voting members. This value is used for quorum calculations.

---

#### `get-amendment-predecessor`

```clarity
(get-amendment-predecessor (proposal-id uint)) -> (optional uint)
```

If the given proposal is an amendment, returns the ID of the predecessor RULE proposal it amends. Returns `none` for non-amendment proposals.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the amendment proposal |

---

#### `get-execution-note`

```clarity
(get-execution-note (proposal-id uint)) -> (optional (string-ascii 512))
```

Returns the on-chain execution note recorded when a proposal was executed, or `none` if not yet executed.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the executed proposal |

---

#### `get-member-at-index`

```clarity
(get-member-at-index (idx uint)) -> (optional principal)
```

Returns the principal stored at the given member index. Used for off-chain enumeration of the member list. Note that removed members leave gaps; indices are not reclaimed.

| Parameter | Type | Description |
|---|---|---|
| `idx` | `uint` | Member index to look up |

---

#### `check-outcome`

```clarity
(check-outcome (proposal-id uint)) -> (response { votes-for: uint, votes-against: uint, votes-abstain: uint, quorum-needed: uint, quorum-met: bool, approval-met: bool, would-pass: bool } uint)
```

Computes and returns the current outcome metrics for any proposal without mutating state. Useful for previewing results before calling `finalize-proposal`.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to evaluate |

Returns `ERR-NOT-FOUND` (`u101`) if the proposal does not exist.

---

#### `get-proposals-page`

```clarity
(get-proposals-page (offset uint)) -> { total: uint, page: (list 10 (optional {...})) }
```

Returns a paginated snapshot of up to 10 sequential proposals starting at `offset`. Entries beyond the total proposal count will be `none`. Pair with `get-proposal-count` to implement full pagination.

| Parameter | Type | Description |
|---|---|---|
| `offset` | `uint` | Starting proposal ID for this page |

---

### Chancellor Management

---

#### `transfer-chancellorship`

```clarity
(transfer-chancellorship (new-chancellor principal)) -> (response bool uint)
```

Transfers the chancellor role to a new principal. Only the current chancellor may call this function. The current chancellor cannot transfer to themselves.

| Parameter | Type | Description |
|---|---|---|
| `new-chancellor` | `principal` | Address of the incoming chancellor |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-SELF-ACTION` (`u110`)

---

### Dean Management

---

#### `appoint-dean`

```clarity
(appoint-dean (addr principal)) -> (response bool uint)
```

Grants the dean role to the specified address. Only the chancellor may call this. The chancellor cannot appoint themselves as a dean.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to receive the dean role |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-SELF-ACTION` (`u110`), `ERR-ALREADY-EXISTS` (`u102`)

---

#### `remove-dean`

```clarity
(remove-dean (addr principal)) -> (response bool uint)
```

Revokes the dean role from the specified address. Only the chancellor may call this.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to have the dean role removed |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-NOT-FOUND` (`u101`)

---

### Member Management

---

#### `add-member`

```clarity
(add-member (addr principal)) -> (response bool uint)
```

Registers a new voting member and assigns them the next available member index. The chancellor or any dean may call this function.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address to register as a voting member |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-ALREADY-EXISTS` (`u102`)

---

#### `remove-member`

```clarity
(remove-member (addr principal)) -> (response bool uint)
```

Removes a voting member and decrements the active member count. Historical `member-index` entries are preserved for audit trail purposes. The chancellor or any dean may call this.

| Parameter | Type | Description |
|---|---|---|
| `addr` | `principal` | Address of the member to remove |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-NOT-FOUND` (`u101`)

---

### Proposal Submission

---

#### `submit-proposal`

```clarity
(submit-proposal (proposal-type uint) (title (string-ascii 128)) (content (string-ascii 1024))) -> (response uint uint)
```

Creates a new governance proposal in DRAFT state. Any governance actor (chancellor, dean, or member) may submit. Returns the new proposal ID on success.

| Parameter | Type | Description |
|---|---|---|
| `proposal-type` | `uint` | Type of proposal: `0` RULE, `1` POLICY, `2` ACADEMIC, `3` EMERGENCY |
| `title` | `string-ascii 128` | Short descriptive title for the proposal (non-empty) |
| `content` | `string-ascii 1024` | Full body text describing the proposal (non-empty) |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-INVALID-PARAM` (`u103`)

---

#### `submit-amendment`

```clarity
(submit-amendment (predecessor-id uint) (title (string-ascii 128)) (content (string-ascii 1024))) -> (response uint uint)
```

Creates a new RULE-type proposal that amends an existing RULE proposal. The predecessor proposal must be in PASSED or EXECUTED state. The new proposal is linked to its predecessor in the `amendments` map. Returns the new proposal ID.

| Parameter | Type | Description |
|---|---|---|
| `predecessor-id` | `uint` | ID of the existing RULE proposal being amended |
| `title` | `string-ascii 128` | Short descriptive title for the amendment (non-empty) |
| `content` | `string-ascii 1024` | Full body text of the amendment (non-empty) |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-NOT-FOUND` (`u101`), `ERR-INVALID-PARAM` (`u103`), `ERR-BAD-STATE` (`u104`)

---

### Proposal Lifecycle Functions

---

#### `activate-proposal`

```clarity
(activate-proposal (proposal-id uint)) -> (response bool uint)
```

Transitions a DRAFT proposal to ACTIVE, opening the voting window. The voting end block is calculated based on the proposal type. The proposer, any dean, or the chancellor may activate a proposal.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the draft proposal to activate |

**Errors**: `ERR-NOT-FOUND` (`u101`), `ERR-BAD-STATE` (`u104`), `ERR-NOT-AUTHORIZED` (`u100`)

---

#### `cancel-proposal`

```clarity
(cancel-proposal (proposal-id uint)) -> (response bool uint)
```

Cancels a proposal that is in DRAFT or ACTIVE state. The proposer, any dean, or the chancellor may cancel. Cancelled proposals are terminal and cannot be reactivated.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to cancel |

**Errors**: `ERR-NOT-FOUND` (`u101`), `ERR-NOT-AUTHORIZED` (`u100`), `ERR-BAD-STATE` (`u104`)

---

### Voting

---

#### `cast-vote`

```clarity
(cast-vote (proposal-id uint) (vote-value uint)) -> (response bool uint)
```

Casts a vote on an ACTIVE proposal. Each governance actor may vote exactly once per proposal. Votes are tallied immediately. Voting is only valid within the `vote-start` and `vote-end` block range.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the active proposal |
| `vote-value` | `uint` | `0` = FOR, `1` = AGAINST, `2` = ABSTAIN |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-INVALID-PARAM` (`u103`), `ERR-ALREADY-VOTED` (`u107`), `ERR-NOT-FOUND` (`u101`), `ERR-BAD-STATE` (`u104`), `ERR-VOTING-CLOSED` (`u106`)

---

### Tallying and Finalization

---

#### `finalize-proposal`

```clarity
(finalize-proposal (proposal-id uint)) -> (response uint uint)
```

Evaluates an ACTIVE proposal after its voting window has closed and transitions it to PASSED or REJECTED. Quorum is satisfied when the number of FOR votes meets or exceeds the required threshold based on total member count. Approval is satisfied when the FOR-to-total-cast ratio exceeds the threshold. Any caller may invoke this function to progress the lifecycle.

Returns the new state code (`u2` for PASSED, `u3` for REJECTED).

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the active proposal to finalize |

**Errors**: `ERR-NOT-FOUND` (`u101`), `ERR-BAD-STATE` (`u104`), `ERR-VOTING-OPEN` (`u105`)

---

### Execution and Expiry

---

#### `execute-proposal`

```clarity
(execute-proposal (proposal-id uint) (note (string-ascii 512))) -> (response bool uint)
```

Marks a PASSED proposal as EXECUTED and records a permanent on-chain execution note. Must be called before the `exec-deadline` block. Only the chancellor or a dean may execute proposals.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the passed proposal to execute |
| `note` | `string-ascii 512` | Description of the action taken on-chain |

**Errors**: `ERR-NOT-AUTHORIZED` (`u100`), `ERR-NOT-FOUND` (`u101`), `ERR-BAD-STATE` (`u104`), `ERR-EXEC-WINDOW-CLOSED` (`u109`)

---

#### `expire-proposal`

```clarity
(expire-proposal (proposal-id uint)) -> (response bool uint)
```

Transitions a PASSED proposal to EXPIRED once its execution window has lapsed. Any caller may invoke this to keep state consistent and accurate. Cannot be called before the execution deadline.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the passed proposal whose execution window has closed |

**Errors**: `ERR-NOT-FOUND` (`u101`), `ERR-BAD-STATE` (`u104`), `ERR-EXEC-WINDOW-CLOSED` (`u109`)

---

## Error Codes

| Constant | Code | Description |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller does not have the required role |
| `ERR-NOT-FOUND` | `u101` | Proposal, member, or dean does not exist |
| `ERR-ALREADY-EXISTS` | `u102` | Dean or member already registered |
| `ERR-INVALID-PARAM` | `u103` | Parameter value is out of range or empty |
| `ERR-BAD-STATE` | `u104` | Proposal is not in a valid state for this operation |
| `ERR-VOTING-OPEN` | `u105` | Voting window has not yet closed |
| `ERR-VOTING-CLOSED` | `u106` | Voting window has already closed |
| `ERR-ALREADY-VOTED` | `u107` | Caller has already cast a vote on this proposal |
| `ERR-QUORUM-NOT-MET` | `u108` | Reserved for future use |
| `ERR-EXEC-WINDOW-CLOSED` | `u109` | Execution deadline has passed or has not yet lapsed |
| `ERR-SELF-ACTION` | `u110` | Caller attempted an action on themselves (e.g., self-appoint as dean) |

---

## Events

All state-mutating functions emit a structured `print` event. Events can be indexed by off-chain services using the Stacks API.

| Event | Emitted By | Key Fields |
|---|---|---|
| `dao-initialized` | Contract deployment | `chancellor`, `block` |
| `chancellorship-transferred` | `transfer-chancellorship` | `from`, `to`, `block` |
| `dean-appointed` | `appoint-dean` | `addr`, `by`, `block` |
| `dean-removed` | `remove-dean` | `addr`, `by`, `block` |
| `member-added` | `add-member` | `addr`, `index`, `by`, `block` |
| `member-removed` | `remove-member` | `addr`, `by`, `block` |
| `proposal-submitted` | `submit-proposal` | `proposal-id`, `proposal-type`, `proposer`, `block` |
| `amendment-submitted` | `submit-amendment` | `proposal-id`, `predecessor-id`, `proposer`, `block` |
| `proposal-activated` | `activate-proposal` | `proposal-id`, `vote-start`, `vote-end`, `block` |
| `proposal-cancelled` | `cancel-proposal` | `proposal-id`, `by`, `block` |
| `vote-cast` | `cast-vote` | `proposal-id`, `voter`, `vote`, `block` |
| `proposal-finalized` | `finalize-proposal` | `proposal-id`, `state`, `quorum-met`, `approval-met`, `block` |
| `proposal-executed` | `execute-proposal` | `proposal-id`, `executor`, `note`, `block` |
| `proposal-expired` | `expire-proposal` | `proposal-id`, `block` |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for test tooling)
- [Git](https://git-scm.com/)

### Install Clarinet

On macOS using Homebrew:

```sh
brew install clarinet
```

Using the install script on Linux or macOS:

```sh
curl -L https://install.clarinet.sh | sh
```

On Windows, download the installer from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases).

Verify the installation:

```sh
clarinet --version
```

### Clone the Repository

```sh
git clone https://github.com/your-org/chancellor-dao.git
cd chancellor-dao
```

### Project Structure

```
chancellor-dao/
├── Clarinet.toml
├── contracts/
│   └── chancellor-dao.clar
├── tests/
│   └── chancellor-dao.test.ts
└── settings/
    ├── Devnet.toml
    └── Testnet.toml
```

### Initialize a New Clarinet Project (if starting from scratch)

```sh
clarinet new chancellor-dao
cd chancellor-dao
clarinet contract new chancellor-dao
```

Copy the contract source into `contracts/chancellor-dao.clar`.

---

## Testing

### Run All Tests

```sh
clarinet test
```

### Run Tests with Code Coverage

```sh
clarinet test --coverage
```

### Open the Interactive Console

The Clarinet console allows you to call contract functions manually against a local in-memory chain:

```sh
clarinet console
```

Example console session:

```clarity
;; Check the initial chancellor
(contract-call? .chancellor-dao get-chancellor)

;; Add a member
(contract-call? .chancellor-dao add-member 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG)

;; Submit a proposal
(contract-call? .chancellor-dao submit-proposal u1 "Policy: Remote Work Guidelines" "This policy establishes remote work eligibility criteria for all administrative staff.")

;; Activate the proposal
(contract-call? .chancellor-dao activate-proposal u0)

;; Cast a vote (FOR)
(contract-call? .chancellor-dao cast-vote u0 u0)

;; Check current outcome
(contract-call? .chancellor-dao check-outcome u0)
```

### Advance Blocks in Tests

To simulate the passage of time (e.g., to close a voting window), use `chain.mineEmptyBlockUntil` or `simnet.mineEmptyBlocks` in your test files depending on your Clarinet version.

---

## Deployment

### Devnet (Local Development)

Start a local Stacks devnet:

```sh
clarinet integrate
```

This spins up a full local Stacks node with a Bitcoin regtest node. The contract is deployed automatically based on `Clarinet.toml`.

### Testnet Deployment

Ensure your `settings/Testnet.toml` file contains a funded testnet account. You can obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

Deploy using the Clarinet deployment plans:

```sh
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

Or deploy directly with the Stacks CLI:

```sh
stacks-cli deploy \
  --contract-name chancellor-dao \
  --contract-file contracts/chancellor-dao.clar \
  --network testnet \
  --private-key YOUR_PRIVATE_KEY
```

### Mainnet Deployment

Generate and review the mainnet deployment plan:

```sh
clarinet deployments generate --mainnet
```

Review the generated plan in `deployments/default.mainnet-plan.yaml`, then apply:

```sh
clarinet deployments apply --mainnet
```

Important: The deploying wallet address becomes the initial chancellor and is automatically registered as voting member index 0. Ensure the deploying key is the intended permanent administrator or immediately call `transfer-chancellorship` after deployment.

### Post-Deployment Checklist

1. Verify the chancellor address with `get-chancellor`.
2. Appoint initial deans with `appoint-dean`.
3. Register founding members with `add-member`.
4. Confirm member count with `get-member-count`.
5. Submit and test a pilot proposal through the full lifecycle.
6. Index the contract address in your front-end configuration.

---

## Security Considerations

- **Chancellor key custody**: The chancellor account controls all administrative functions. Use a hardware wallet or multi-signature scheme for the chancellor principal on mainnet.
- **Quorum with a small member set**: With very few members, quorum thresholds can be satisfied by a small number of votes. Ensure the member roster is sufficiently large and representative before deploying consequential governance proposals.
- **Member index gaps**: Removing a member does not reclaim their index slot. Off-chain enumeration must handle `none` entries from `get-member-at-index`.
- **Execution window**: Passed proposals expire if not executed within approximately 3 days. Establish an operational process to ensure timely execution of critical proposals.
- **Emergency proposals**: Emergency proposals have a 1-day voting window and require a 66% approval threshold. Use this type sparingly and only for genuinely time-sensitive governance actions.
- **Amendment chain**: There is no limit on the depth of amendment chains. Off-chain tooling should traverse the `amendments` map recursively to display the full lineage of a rule.
- **No upgrade mechanism**: The contract has no upgrade path. Governance changes to the contract itself require deploying a new instance and migrating state off-chain.