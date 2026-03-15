# TriageX

TriageX is a Clarity smart contract deployed on the Stacks blockchain that delivers rapid-decision governance for emergency-response coordination. It provides on-chain infrastructure for incident command, shared resource staging, and structured governance proposals — enabling distributed teams to coordinate emergency operations with cryptographic accountability and transparent audit trails.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Contract Constants](#contract-constants)
- [Contract Functions](#contract-functions)
  - [Admin / Protocol](#admin--protocol)
  - [Responder Registration](#responder-registration)
  - [Incident Management](#incident-management)
  - [Resource Pool Management](#resource-pool-management)
  - [Resource Staging](#resource-staging)
  - [Governance Proposals](#governance-proposals)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

TriageX models the Incident Command System (ICS) as a set of verifiable on-chain state machines. Registered responders open incidents, assume command authority, stage resources from a shared pool, and drive consensus on command decisions through time-boxed governance proposals. Every state transition is logged immutably to a per-incident activity ledger, giving any observer a tamper-proof record of who did what and when.

---

## Features

**Responder Registry**
Principals self-register with a name and role. The contract owner can deactivate or reactivate accounts. Only active registered responders may open incidents, stage resources, or participate in governance.

**Incident Lifecycle Management**
Incidents progress through four statuses: open, contained, resolved, and closed. Each incident carries a severity level (1 through 5), a free-text location, an incident type tag, and a structured audit log. The opening responder becomes the initial incident commander.

**Hierarchical Command Authority**
The incident commander may appoint one or more deputy commanders who share full command authority. Command can be formally transferred to any other registered responder. The contract owner holds a global override role for all command operations.

**Shared Resource Pool**
Any registered responder can contribute resources — personnel, vehicles, equipment, supplies, or facilities — into a shared pool. Resources carry a total quantity and an available quantity that is updated atomically as staging orders are created and released.

**Resource Staging**
Commanders assign pool resources to active incidents through staging orders. Each order records the requester, block height, quantity, and free-text notes. Releasing a staging order returns the quantity to the available pool and decrements the per-incident staging tally.

**Governance Proposals**
Any registered responder may open a time-boxed governance proposal tied to an incident. Proposals support action types such as escalate, de-escalate, reassign, release, and custom. Registered responders vote yes, no, or abstain. Proposals require a 51 percent yes-vote quorum to pass. Critical and catastrophic incidents use a fast-track voting window of approximately one hour; all other incidents use a 24-hour window.

**Immutable Incident Logs**
Every significant state change — opened, severity update, command transfer, resource staging, vote finalization — appends a structured entry to the incident log. Entries are keyed by incident ID and a monotonically increasing index and are permanently readable.

**Emergency Protocol Pause**
The contract owner can pause the entire protocol, blocking all mutating operations until the pause is lifted. Read-only functions remain unaffected.

---

## Architecture

```
TriageX Contract
├── Data Vars          (nonces, paused flag, responder count)
├── Data Maps
│   ├── responders
│   ├── incidents
│   ├── incident-commanders
│   ├── deputy-commanders
│   ├── resources
│   ├── staging-orders
│   ├── resource-incident-staging
│   ├── proposals
│   ├── votes
│   ├── incident-logs
│   └── incident-log-counts
├── Private Helpers    (auth checks, quorum, log append)
└── Public Functions   (admin, responders, incidents, resources, staging, governance)
```

---

## Contract Constants

| Constant | Value | Description |
|---|---|---|
| SEVERITY-LOW | 1 | Low severity incident |
| SEVERITY-MODERATE | 2 | Moderate severity incident |
| SEVERITY-HIGH | 3 | High severity incident |
| SEVERITY-CRITICAL | 4 | Critical severity incident |
| SEVERITY-CATASTROPHIC | 5 | Catastrophic severity incident |
| STATUS-OPEN | 1 | Incident is active and open |
| STATUS-CONTAINED | 2 | Incident has been contained |
| STATUS-RESOLVED | 3 | Incident has been resolved |
| STATUS-CLOSED | 4 | Incident is permanently closed |
| RTYPE-PERSONNEL | 1 | Personnel resource type |
| RTYPE-VEHICLE | 2 | Vehicle resource type |
| RTYPE-EQUIPMENT | 3 | Equipment resource type |
| RTYPE-SUPPLY | 4 | Supply resource type |
| RTYPE-FACILITY | 5 | Facility resource type |
| VOTE-WINDOW-BLOCKS | 144 | Standard voting window (~24 hours) |
| FAST-TRACK-BLOCKS | 6 | Fast-track voting window (~1 hour) |
| QUORUM-THRESHOLD | 51 | Minimum yes-vote percentage to pass |

---

## Contract Functions

### Admin / Protocol

#### `set-protocol-paused`

```clarity
(set-protocol-paused (paused bool))
```

Pauses or unpauses the entire protocol. When paused, all public mutating functions revert with `ERR-NOT-AUTHORIZED`. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| paused | bool | true to pause, false to unpause |

Returns `(ok bool)`.

---

### Responder Registration

#### `register-responder`

```clarity
(register-responder (name (string-ascii 64)) (role (string-ascii 32)))
```

Registers the transaction sender as a new responder. Each principal may register once. Common role values include `responder`, `commander`, `logistics`, and `medical`.

| Parameter | Type | Description |
|---|---|---|
| name | string-ascii 64 | Display name of the responder |
| role | string-ascii 32 | Functional role of the responder |

Returns `(ok true)`.

---

#### `update-responder-role`

```clarity
(update-responder-role (new-role (string-ascii 32)))
```

Updates the calling responder's role string. The caller must be active.

| Parameter | Type | Description |
|---|---|---|
| new-role | string-ascii 32 | New role designation |

Returns `(ok true)`.

---

#### `deactivate-responder`

```clarity
(deactivate-responder (who principal))
```

Marks a responder as inactive. A responder may deactivate themselves; the contract owner may deactivate any responder.

| Parameter | Type | Description |
|---|---|---|
| who | principal | Address of the responder to deactivate |

Returns `(ok true)`.

---

#### `reactivate-responder`

```clarity
(reactivate-responder (who principal))
```

Restores an inactive responder to active status. Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| who | principal | Address of the responder to reactivate |

Returns `(ok true)`.

---

### Incident Management

#### `open-incident`

```clarity
(open-incident
  (title (string-ascii 128))
  (description (string-ascii 256))
  (severity uint)
  (location (string-ascii 128))
  (incident-type (string-ascii 64)))
```

Creates a new incident record. The calling responder becomes the initial incident commander. Severity must be a value between 1 and 5.

| Parameter | Type | Description |
|---|---|---|
| title | string-ascii 128 | Short descriptive title |
| description | string-ascii 256 | Detailed situational description |
| severity | uint | Severity level 1 (low) through 5 (catastrophic) |
| location | string-ascii 128 | Geographic or logical location |
| incident-type | string-ascii 64 | Category of incident (e.g., fire, flood, medical) |

Returns `(ok uint)` where the uint is the new incident ID.

---

#### `update-incident-severity`

```clarity
(update-incident-severity (incident-id uint) (new-severity uint))
```

Changes the severity level of an open incident. Requires commander, deputy, or owner authority.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| new-severity | uint | New severity level 1 through 5 |

Returns `(ok true)`.

---

#### `update-incident-status`

```clarity
(update-incident-status (incident-id uint) (new-status uint))
```

Advances or changes the lifecycle status of an incident. Valid values are 1 (open), 2 (contained), 3 (resolved), and 4 (closed). Setting status to 4 permanently closes the incident and records the block height as the closed block.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| new-status | uint | New status code 1 through 4 |

Returns `(ok true)`.

---

#### `update-incident-description`

```clarity
(update-incident-description (incident-id uint) (new-description (string-ascii 256)))
```

Replaces the incident description with updated situational notes. Requires command authority.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| new-description | string-ascii 256 | Updated description text |

Returns `(ok true)`.

---

#### `transfer-command`

```clarity
(transfer-command (incident-id uint) (new-commander principal))
```

Transfers the primary command role to another registered responder. The new commander must be active and registered.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| new-commander | principal | Address of the incoming commander |

Returns `(ok true)`.

---

#### `appoint-deputy`

```clarity
(appoint-deputy (incident-id uint) (deputy principal))
```

Authorizes a registered responder as a deputy commander for the incident. Only the primary incident commander may appoint deputies.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| deputy | principal | Address of the deputy to appoint |

Returns `(ok true)`.

---

#### `remove-deputy`

```clarity
(remove-deputy (incident-id uint) (deputy principal))
```

Revokes deputy commander authorization. Only the primary incident commander may remove deputies.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| deputy | principal | Address of the deputy to remove |

Returns `(ok true)`.

---

#### `add-incident-log`

```clarity
(add-incident-log (incident-id uint) (action (string-ascii 64)) (details (string-ascii 256)))
```

Appends a manual situational-awareness entry to the incident log. Any active registered responder may call this on an open incident.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| action | string-ascii 64 | Short action label |
| details | string-ascii 256 | Full detail text |

Returns `(ok true)`.

---

### Resource Pool Management

#### `register-resource`

```clarity
(register-resource
  (name (string-ascii 64))
  (resource-type uint)
  (description (string-ascii 128))
  (quantity uint))
```

Adds a new resource to the shared pool. The calling responder becomes the resource owner. Resource type must be a value between 1 and 5.

| Parameter | Type | Description |
|---|---|---|
| name | string-ascii 64 | Resource name |
| resource-type | uint | Type code 1 (personnel) through 5 (facility) |
| description | string-ascii 128 | Description of the resource |
| quantity | uint | Initial total quantity (must be greater than zero) |

Returns `(ok uint)` where the uint is the new resource ID.

---

#### `update-resource-quantity`

```clarity
(update-resource-quantity (resource-id uint) (delta-qty uint) (add bool))
```

Adjusts the total and available quantity of a resource. The resource owner or the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| resource-id | uint | Target resource |
| delta-qty | uint | Amount to add or subtract |
| add | bool | true to increase quantity, false to decrease |

Returns `(ok true)`.

---

### Resource Staging

#### `stage-resources`

```clarity
(stage-resources
  (incident-id uint)
  (resource-id uint)
  (quantity uint)
  (notes (string-ascii 128)))
```

Creates a staging order that assigns a quantity of a pool resource to an active incident. The available quantity in the pool is reduced atomically. Requires commander or deputy authority.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Target incident |
| resource-id | uint | Resource to stage |
| quantity | uint | Number of units to stage |
| notes | string-ascii 128 | Operational notes for the staging order |

Returns `(ok uint)` where the uint is the new staging order ID.

---

#### `release-resources`

```clarity
(release-resources (staging-id uint))
```

Marks a staging order as released and returns the staged quantity to the available pool. Requires commander or deputy authority over the incident associated with the staging order.

| Parameter | Type | Description |
|---|---|---|
| staging-id | uint | Staging order to release |

Returns `(ok true)`.

---

### Governance Proposals

#### `create-proposal`

```clarity
(create-proposal
  (incident-id uint)
  (title (string-ascii 128))
  (description (string-ascii 256))
  (action-type (string-ascii 32)))
```

Opens a governance proposal tied to an incident. The voting deadline is calculated automatically based on incident severity. Critical and catastrophic incidents use a fast-track window of approximately 6 blocks; all others use 144 blocks. Any active registered responder may create a proposal.

| Parameter | Type | Description |
|---|---|---|
| incident-id | uint | Incident the proposal applies to |
| title | string-ascii 128 | Short proposal title |
| description | string-ascii 256 | Full proposal description |
| action-type | string-ascii 32 | Action category: escalate, de-escalate, reassign, release, or custom |

Returns `(ok uint)` where the uint is the new proposal ID.

---

#### `cast-vote`

```clarity
(cast-vote (proposal-id uint) (vote (string-ascii 8)))
```

Records a vote on an open proposal. Each responder may vote once. The proposal must be within its voting window. Accepted vote values are `yes`, `no`, and `abstain`.

| Parameter | Type | Description |
|---|---|---|
| proposal-id | uint | Target proposal |
| vote | string-ascii 8 | Vote value: "yes", "no", or "abstain" |

Returns `(ok true)`.

---

#### `finalize-proposal`

```clarity
(finalize-proposal (proposal-id uint))
```

Closes a proposal after its voting deadline and evaluates whether it passed. A proposal passes if yes votes represent at least 51 percent of all votes cast. Any active registered responder may finalize an expired proposal.

| Parameter | Type | Description |
|---|---|---|
| proposal-id | uint | Proposal to finalize |

Returns `(ok bool)` where the bool indicates whether the proposal passed.

---

#### `close-proposal-early`

```clarity
(close-proposal-early (proposal-id uint))
```

Closes a proposal before its deadline without executing it. Requires command authority over the associated incident or contract owner status.

| Parameter | Type | Description |
|---|---|---|
| proposal-id | uint | Proposal to close early |

Returns `(ok true)`.

---

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-incident` | `incident-id uint` | `(optional incident)` | Full incident record |
| `get-incident-commander` | `incident-id uint` | `(optional { commander: principal })` | Current commander for an incident |
| `get-deputy-info` | `incident-id uint, deputy principal` | `(optional { authorized-block: uint })` | Deputy authorization record |
| `get-resource` | `resource-id uint` | `(optional resource)` | Resource pool entry |
| `get-staging-order` | `staging-id uint` | `(optional staging-order)` | Staging order record |
| `get-staged-for-incident` | `resource-id uint, incident-id uint` | `uint` | Total units of a resource staged to an incident |
| `get-proposal` | `proposal-id uint` | `(optional proposal)` | Governance proposal record |
| `get-vote` | `proposal-id uint, voter principal` | `(optional { vote, cast-block })` | Individual vote record |
| `get-responder` | `who principal` | `(optional responder)` | Responder profile |
| `get-log-entry` | `incident-id uint, log-index uint` | `(optional log-entry)` | Single incident log entry |
| `get-log-count` | `incident-id uint` | `uint` | Total number of log entries for an incident |
| `get-protocol-state` | none | `{ paused, total-responders, incident-count, resource-count, proposal-count, staging-count }` | Global protocol summary |
| `is-proposal-active` | `proposal-id uint` | `bool` | Whether a proposal is within its voting window |
| `check-proposal-quorum` | `proposal-id uint` | `bool` | Whether a proposal currently meets quorum |
| `get-current-block` | none | `uint` | Current Stacks block height |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks required authority |
| u101 | ERR-INCIDENT-NOT-FOUND | No incident exists with the given ID |
| u102 | ERR-INCIDENT-CLOSED | Operation is not permitted on a closed incident |
| u103 | ERR-INCIDENT-ACTIVE | Incident is already active |
| u104 | ERR-ALREADY-COMMANDER | Principal is already the incident commander |
| u105 | ERR-NOT-COMMANDER | Caller does not have command authority |
| u106 | ERR-RESOURCE-NOT-FOUND | No resource exists with the given ID |
| u107 | ERR-RESOURCE-UNAVAILABLE | Insufficient available quantity or staging order is inactive |
| u108 | ERR-PROPOSAL-NOT-FOUND | No proposal exists with the given ID |
| u109 | ERR-PROPOSAL-EXPIRED | Voting window has passed |
| u110 | ERR-ALREADY-VOTED | Caller has already cast a vote on this proposal |
| u111 | ERR-QUORUM-NOT-MET | Proposal did not reach the 51 percent quorum threshold |
| u112 | ERR-INVALID-SEVERITY | Severity value is outside the range 1 through 5 |
| u113 | ERR-INVALID-PARAMS | One or more parameters failed validation |
| u114 | ERR-RESPONDER-EXISTS | Principal is already registered as a responder |
| u115 | ERR-RESPONDER-NOT-FOUND | No responder record found for the given principal |
| u116 | ERR-STAGING-NOT-FOUND | No staging order exists with the given ID |
| u117 | ERR-PROPOSAL-CLOSED | Proposal has already been closed or finalized |
| u118 | ERR-NOT-REGISTERED | Caller is not a registered active responder |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) version 2.0 or later
- [Node.js](https://nodejs.org) version 18 or later (for integration tests)
- Git

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / Windows (using the installer script)**

```bash
curl -L https://install.clarity.tools | bash
```

**Verify installation**

```bash
clarinet --version
```

### Clone and Initialize

```bash
git clone https://github.com/your-org/triagex.git
cd triagex
```

If starting from scratch, initialize a new Clarinet project and add the contract:

```bash
clarinet new triagex
cd triagex
```

Place the contract source file at `contracts/triagex.clar` and register it in `Clarinet.toml`:

```toml
[contracts.triagex]
path = "contracts/triagex.clar"
clarity_version = 3
epoch = "3.0"
```

---

## Testing

### Run the Clarinet console for interactive exploration

```bash
clarinet console
```

Inside the console you can call any function directly. Example workflow:

```clarity
;; Register a responder
(contract-call? .triagex register-responder "Alice" "commander")

;; Open an incident
(contract-call? .triagex open-incident "Structure Fire" "Three-story residential building" u3 "123 Main St" "fire")

;; Register a resource
(contract-call? .triagex register-resource "Engine 7" u2 "Fire engine with full crew" u1)

;; Stage resources to incident 1
(contract-call? .triagex stage-resources u1 u1 u1 "Deployed to scene")

;; Create a governance proposal
(contract-call? .triagex create-proposal u1 "Escalate to High" "Request mutual aid" "escalate")

;; Cast a vote
(contract-call? .triagex cast-vote u1 "yes")
```

### Run automated tests

```bash
clarinet test
```

To run a specific test file:

```bash
clarinet test tests/triagex_test.ts
```

### Check syntax and static analysis

```bash
clarinet check
```

---

## Deployment

### Testnet Deployment

1. Ensure you have a funded Stacks testnet wallet. You can get testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Configure your deployer account in `settings/Testnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twelve word mnemonic phrase here"
```

3. Deploy to testnet using the Clarinet deploy command:

```bash
clarinet deployments apply --testnet --manifest deployments/default.devnet-plan.yaml
```

Alternatively, deploy using the Stacks CLI directly:

```bash
stacks-cli deploy \
  --contract-name triagex \
  --contract-file contracts/triagex.clar \
  --network testnet \
  --fee 2000
```

4. Verify the deployment on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet) by searching for your deployer address.

### Mainnet Deployment

1. Ensure your deployer wallet holds sufficient STX to cover deployment fees (typically 2,000 to 10,000 microSTX depending on contract size).

2. Audit the contract thoroughly before mainnet deployment. The contract owner address is set permanently to `tx-sender` at deployment time and cannot be changed.

3. Deploy using the Stacks CLI or Hiro Platform:

```bash
stacks-cli deploy \
  --contract-name triagex \
  --contract-file contracts/triagex.clar \
  --network mainnet \
  --fee 10000
```

4. After deployment, record the contract principal in the format `deployer-address.triagex` and distribute it to all participating responders.

5. As the contract owner, register yourself as the first responder and optionally pause the protocol until initial onboarding is complete:

```clarity
(contract-call? 'SP1DEPLOYER.triagex register-responder "Incident Command Center" "admin")
```

### Post-Deployment Checklist

- Verify `get-protocol-state` returns expected initial values
- Register at least one responder and confirm `get-responder` returns the record
- Open a test incident and verify the log entry is written with `get-log-entry`
- Confirm the contract owner can pause and unpause the protocol
- Document the contract principal address and share with all responders

---

## Security Considerations

**Contract ownership is permanent.** The `CONTRACT-OWNER` constant is set to `tx-sender` at deployment and cannot be modified. Choose the deployer wallet carefully and secure the private key accordingly.

**Responder registration is permissionless.** Any principal can register as a responder. If access control over registration is required, consider a pre-approval workflow or wrapping the contract with an allowlist.

**Proposal quorum is based on votes cast, not total registered responders.** A proposal can pass with a small number of votes if few responders participate. For high-stakes deployments, consider supplementing on-chain quorum with off-chain coordination requirements.

**Voting windows are measured in blocks, not wall-clock time.** Stacks block times average approximately 10 minutes but can vary. Fast-track windows of 6 blocks may close in as little as 30 minutes under normal conditions.

**The protocol pause mechanism is a single point of control.** If the contract owner key is lost or compromised, the protocol cannot be paused or unpaused. Secure the deployer key with a hardware wallet or multi-signature setup.

**Audit the contract before mainnet use.** This contract has not been formally audited. Conduct a security review appropriate to the value and criticality of the operations it will govern.