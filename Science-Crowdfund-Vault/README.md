# Milestone-Gated Research Crowdfund

A decentralized smart contract protocol on the Stacks blockchain that enables scientists and researchers to raise community funding for projects structured around verifiable milestones. Contributors vote to approve each milestone before funds are released to the project creator, ensuring accountability and reducing the risk of misuse.

---

## Table of Contents

- [Overview](#overview)
- [How It Works](#how-it-works)
- [Contract Architecture](#contract-architecture)
  - [Constants](#constants)
  - [Data Variables](#data-variables)
  - [Data Maps](#data-maps)
- [Project Lifecycle](#project-lifecycle)
- [Public Functions](#public-functions)
- [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Fee Structure](#fee-structure)
- [Governance and Access Control](#governance-and-access-control)
- [Security Considerations](#security-considerations)

---

## Overview

This contract allows any principal on the Stacks blockchain to create a research funding project with a defined goal, deadline, and set of milestones. Community contributors fund the project in STX. Once the funding goal is met, the project moves to an active state where contributors vote on each milestone. Funds are released proportionally only when a milestone vote passes. If a project is cancelled at any point, contributors can reclaim their contributions.

---

## How It Works

1. A researcher creates a project with a title, description, funding goal, deadline, and category.
2. The researcher defines milestones, each specifying what percentage of raised funds will be released upon approval.
3. Contributors send STX to the project. A platform fee is deducted from each contribution.
4. Once the funding goal is reached, the project status becomes `funded`.
5. Any contributor can open a vote on a specific milestone.
6. Contributors cast yes or no votes during the voting window (approximately 1008 blocks, roughly one week).
7. After the voting window closes, anyone can finalize the vote. If more than 50% of votes are in favor, the milestone is marked complete and the corresponding share of funds is transferred to the project creator.
8. When all milestones are approved, the project is marked `completed`.
9. If the project is cancelled, contributors can claim a full refund of their net contribution.

---

## Contract Architecture

### Constants

| Name | Value | Description |
|------|-------|-------------|
| `deployer` | `tx-sender` at deploy time | The deployer's principal address |
| `ERR-UNAUTHORIZED-ACCESS` | `err u401` | Caller lacks permission |
| `ERR-INSUFFICIENT-FUNDS` | `err u402` | Refund amount is zero |
| `ERR-ALREADY-FUNDED` | `err u409` | Project has already reached its funding goal |
| `ERR-PROJECT-EXPIRED` | `err u410` | Funding deadline or vote window has passed |
| `ERR-INVALID-STATUS` | `err u411` | Action not valid in the current project state |
| `ERR-MILESTONE-NOT-FOUND` | `err u412` | Milestone ID does not exist |
| `ERR-MILESTONE-COMPLETED` | `err u413` | Milestone has already been completed |
| `ERR-VOTING-IN-PROGRESS` | `err u414` | A vote is already open or has not yet closed |
| `ERR-DUPLICATE-VOTE` | `err u415` | Caller has already voted |
| `ERR-INVALID-INPUT-DATA` | `err u417` | Provided string or ID failed validation |
| `ERR-INVALID-AMOUNT` | `err u400` | Numeric value is out of range |
| `ERR-PROJECT-NOT-FOUND` | `err u404` | Project ID does not exist |
| `project-status-proposed` | `u0` | Project created but not yet receiving contributions |
| `project-status-active` | `u1` | Accepting contributions, goal not yet reached |
| `project-status-funded` | `u2` | Funding goal has been met |
| `project-status-completed` | `u3` | All milestones have been approved |
| `project-status-cancelled` | `u4` | Project has been cancelled; refunds available |
| `milestone-vote-duration-blocks` | `u1008` | Number of blocks a milestone vote stays open |

### Data Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `next-available-project-id` | `u1` | Auto-incrementing ID counter for new projects |
| `platform-fee-basis-points` | `u250` | Platform fee in basis points (250 = 2.5%) |
| `minimum-allowed-funding` | `u1000000` | Minimum funding goal in microSTX |

### Data Maps

**`research-projects`**
Stores all core metadata for each project, keyed by `project-id`.

| Field | Type | Description |
|-------|------|-------------|
| `creator-principal` | `principal` | The wallet that created the project |
| `project-title` | `string-ascii 100` | Short title |
| `project-description` | `string-ascii 500` | Full description |
| `funding-goal-amount` | `uint` | Target funding in microSTX |
| `total-funds-raised` | `uint` | Net funds raised so far (after fees) |
| `funding-deadline-block` | `uint` | Block height at which contributions close |
| `current-project-status` | `uint` | One of the five project status constants |
| `research-category` | `string-ascii 50` | Research domain or category |
| `block-created-at` | `uint` | Block height at creation |
| `total-milestone-count` | `uint` | Number of milestones registered |
| `approved-milestone-count` | `uint` | Number of milestones that have passed a vote |

**`contributor-project-record`**
Keyed by `{project-id, contributor}`. Tracks how much each principal has contributed to a specific project and at which block.

**`project-milestone-registry`**
Keyed by `{project-id, milestone-id}`. Stores each milestone's title, description, release percentage, completion status, and completion block.

**`global-contributor-stats`**
Keyed by `{contributor}`. Tracks lifetime contribution totals and the total number of unique projects a principal has funded.

**`milestone-vote-record`**
Keyed by `{project-id, milestone-id, voter}`. Records whether a contributor voted in favor and at which block.

**`milestone-vote-tally`**
Keyed by `{project-id, milestone-id}`. Tracks the running vote totals, the block at which voting closes, and whether the vote is still active.

---

## Project Lifecycle

```
create-research-project
         |
         v
    [proposed]
         |
   add-project-milestone (repeat as needed)
         |
         v
   contribute-to-project
         |
         v
     [active] -----> goal reached -----> [funded]
                                              |
                                    open-milestone-vote
                                              |
                                    cast-milestone-vote (contributors)
                                              |
                                    finalize-milestone-vote
                                              |
                               approved? -----+-----> [completed] (all milestones done)
                                    |
                               rejected (vote re-openable)
         |
   cancel-research-project (creator or deployer)
         |
         v
    [cancelled]
         |
   claim-contribution-refund (contributors)
```

---

## Public Functions

### `create-research-project`

Creates a new research project in the `proposed` state.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-title` | `string-ascii 100` | Non-empty title, max 100 characters |
| `project-description` | `string-ascii 500` | Non-empty description, max 500 characters |
| `funding-goal-amount` | `uint` | Must meet or exceed `minimum-allowed-funding` |
| `funding-deadline-block` | `uint` | Must be a future block height |
| `research-category` | `string-ascii 50` | Non-empty category, max 50 characters |

**Returns:** `(ok uint)` — the new project ID.

---

### `add-project-milestone`

Registers a deliverable milestone on a proposed project. Only the project creator may call this. Milestones must be added sequentially starting from ID 1.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Target project |
| `milestone-id` | `uint` | Sequential ID starting at 1 |
| `milestone-title` | `string-ascii 100` | Non-empty title |
| `milestone-description` | `string-ascii 300` | Non-empty description |
| `release-percentage` | `uint` | Share of total raised funds (1–100) to release on approval |

**Returns:** `(ok true)`

---

### `contribute-to-project`

Sends STX to a project in escrow. The platform fee is deducted and forwarded to the deployer. The net amount is credited to the contributor and added to the project total. If the goal is reached, the project status advances to `funded`.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Target project |
| `gross-contribution-amount` | `uint` | Total STX to send (fee included) |

**Returns:** `(ok uint)` — the net contribution amount credited.

---

### `open-milestone-vote`

Opens a voting window for a specific milestone. The caller must be a contributor to the project. The vote remains open for `milestone-vote-duration-blocks` blocks. Can only be called if no vote is currently recorded for that milestone.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Target project |
| `milestone-id` | `uint` | Milestone to vote on |

**Returns:** `(ok true)`

---

### `cast-milestone-vote`

Records the caller's vote on an active milestone vote. Each contributor may vote once. Votes can only be cast before the `vote-close-block`.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Target project |
| `milestone-id` | `uint` | Milestone being voted on |
| `vote-in-favor` | `bool` | `true` to approve, `false` to reject |

**Returns:** `(ok true)`

---

### `finalize-milestone-vote`

Closes a milestone vote after the voting window has elapsed. If more than 50% of cast votes are in favor, the milestone is marked complete and the proportional share of raised funds is transferred to the project creator. If all milestones are now approved, the project status is set to `completed`.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Target project |
| `milestone-id` | `uint` | Milestone to finalize |

**Returns:** `(ok { approved: bool, released: uint })`

---

### `cancel-research-project`

Cancels a project that has not yet completed. Only the deployer or the project creator may call this.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Target project |

**Returns:** `(ok true)`

---

### `claim-contribution-refund`

Allows a contributor to reclaim their net contribution after a project is cancelled. The contribution record is deleted to prevent double-claiming.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | Cancelled project to claim from |

**Returns:** `(ok uint)` — the refunded amount.

---

### `update-platform-fee`

Allows the deployer to update the platform fee. Capped at 1000 basis points (10%).

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `new-fee-basis-points` | `uint` | New fee, must be 1000 or below |

**Returns:** `(ok true)`

---

### `update-minimum-funding-amount`

Allows the deployer to adjust the minimum allowed funding goal. Must be between 1 and 100,000,000 microSTX.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `new-minimum-amount` | `uint` | New minimum in microSTX |

**Returns:** `(ok true)`

---

## Read-Only Functions

| Function | Description |
|----------|-------------|
| `get-research-project (project-id)` | Returns the full project record, or `none` |
| `get-contributor-project-info (project-id, contributor)` | Returns a contributor's record for a project |
| `get-project-milestone (project-id, milestone-id)` | Returns a specific milestone record |
| `get-contributor-lifetime-stats (contributor)` | Returns lifetime contribution stats; defaults to zero if no history |
| `get-next-available-project-id` | Returns the ID that will be assigned to the next project |
| `get-platform-fee-basis-points` | Returns the current platform fee in basis points |
| `compute-platform-fee (gross-contribution)` | Calculates the platform fee for a given gross amount |
| `get-milestone-vote-tally (project-id, milestone-id)` | Returns current vote tally and state |
| `has-contributor-voted (project-id, milestone-id, voter)` | Returns `true` if the voter has already cast a vote |
| `get-escrow-balance` | Returns the current STX balance held in the contract escrow |

---

## Error Codes

| Code | Constant | Meaning |
|------|----------|---------|
| `u400` | `ERR-INVALID-AMOUNT` | Numeric value out of acceptable range |
| `u401` | `ERR-UNAUTHORIZED-ACCESS` | Caller is not permitted to perform this action |
| `u402` | `ERR-INSUFFICIENT-FUNDS` | Refund amount is zero |
| `u404` | `ERR-PROJECT-NOT-FOUND` | No project exists with the given ID |
| `u409` | `ERR-ALREADY-FUNDED` | Project has already reached its funding goal |
| `u410` | `ERR-PROJECT-EXPIRED` | Funding deadline or vote window has elapsed |
| `u411` | `ERR-INVALID-STATUS` | Current project status does not allow this action |
| `u412` | `ERR-MILESTONE-NOT-FOUND` | No milestone found for the given project and milestone ID |
| `u413` | `ERR-MILESTONE-COMPLETED` | Milestone has already been approved and closed |
| `u414` | `ERR-VOTING-IN-PROGRESS` | A vote is already open or has not yet been finalized |
| `u415` | `ERR-DUPLICATE-VOTE` | This caller has already voted on this milestone |
| `u417` | `ERR-INVALID-INPUT-DATA` | A string or ID failed length or existence validation |

---

## Fee Structure

The platform charges a fee on every contribution, expressed in basis points.

- Default fee: 250 basis points (2.5%)
- Maximum fee: 1000 basis points (10%)
- The fee is calculated as: `(gross-contribution * fee-basis-points) / 10000`
- The fee is transferred immediately to the deployer address upon each contribution.
- The net contribution (gross minus fee) is the amount credited to the contributor and counted toward the funding goal.
- Refunds are issued based on the net contribution. The platform fee is not refundable.

---

## Governance and Access Control

| Action | Who Can Perform It |
|--------|--------------------|
| Create a project | Any principal |
| Add milestones | Project creator only, while status is `proposed` |
| Contribute | Any principal, while project is not expired or cancelled |
| Open a milestone vote | Any contributor with a positive contribution to the project |
| Cast a milestone vote | Any contributor with a positive contribution to the project |
| Finalize a milestone vote | Any principal, after the vote window has closed |
| Cancel a project | Deployer or project creator |
| Claim a refund | Any contributor on a cancelled project |
| Update platform fee | Deployer only |
| Update minimum funding amount | Deployer only |

---