;; TriageX - Rapid-Decision Governance for Emergency Response
;; Delivers emergency-response coordination, resource staging, and incident-command consensus
;; on the Stacks blockchain.

;; =============================================================================
;; CONSTANTS
;; =============================================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-INCIDENT-NOT-FOUND      (err u101))
(define-constant ERR-INCIDENT-CLOSED         (err u102))
(define-constant ERR-INCIDENT-ACTIVE         (err u103))
(define-constant ERR-ALREADY-COMMANDER       (err u104))
(define-constant ERR-NOT-COMMANDER           (err u105))
(define-constant ERR-RESOURCE-NOT-FOUND      (err u106))
(define-constant ERR-RESOURCE-UNAVAILABLE    (err u107))
(define-constant ERR-PROPOSAL-NOT-FOUND      (err u108))
(define-constant ERR-PROPOSAL-EXPIRED        (err u109))
(define-constant ERR-ALREADY-VOTED           (err u110))
(define-constant ERR-QUORUM-NOT-MET          (err u111))
(define-constant ERR-INVALID-SEVERITY        (err u112))
(define-constant ERR-INVALID-PARAMS          (err u113))
(define-constant ERR-RESPONDER-EXISTS        (err u114))
(define-constant ERR-RESPONDER-NOT-FOUND     (err u115))
(define-constant ERR-STAGING-NOT-FOUND       (err u116))
(define-constant ERR-PROPOSAL-CLOSED         (err u117))
(define-constant ERR-NOT-REGISTERED          (err u118))

;; Severity levels: 1=low, 2=moderate, 3=high, 4=critical, 5=catastrophic
(define-constant SEVERITY-LOW           u1)
(define-constant SEVERITY-MODERATE      u2)
(define-constant SEVERITY-HIGH          u3)
(define-constant SEVERITY-CRITICAL      u4)
(define-constant SEVERITY-CATASTROPHIC  u5)

;; Incident status codes
(define-constant STATUS-OPEN       u1)
(define-constant STATUS-CONTAINED  u2)
(define-constant STATUS-RESOLVED   u3)
(define-constant STATUS-CLOSED     u4)

;; Resource types
(define-constant RTYPE-PERSONNEL   u1)
(define-constant RTYPE-VEHICLE     u2)
(define-constant RTYPE-EQUIPMENT   u3)
(define-constant RTYPE-SUPPLY      u4)
(define-constant RTYPE-FACILITY    u5)

;; Proposal voting window in blocks (~144 blocks ~ 24 hours at ~10 min/block)
(define-constant VOTE-WINDOW-BLOCKS  u144)
;; Fast-track window for critical/catastrophic incidents (~1 hour ~ 6 blocks)
(define-constant FAST-TRACK-BLOCKS   u6)
;; Minimum quorum percentage (51%)
(define-constant QUORUM-THRESHOLD    u51)

;; =============================================================================
;; DATA VARS
;; =============================================================================

(define-data-var incident-nonce    uint u0)
(define-data-var resource-nonce    uint u0)
(define-data-var proposal-nonce    uint u0)
(define-data-var staging-nonce     uint u0)
(define-data-var total-responders  uint u0)

;; Protocol paused flag for emergency governance override
(define-data-var protocol-paused bool false)

;; =============================================================================
;; DATA MAPS
;; =============================================================================

;; Registered incident responders / commanders
(define-map responders
  { responder: principal }
  {
    name:              (string-ascii 64),
    role:              (string-ascii 32),
    active:            bool,
    joined-block:      uint,
    incidents-handled: uint
  }
)

;; Incident records
(define-map incidents
  { incident-id: uint }
  {
    title:          (string-ascii 128),
    description:    (string-ascii 256),
    severity:       uint,
    status:         uint,
    location:       (string-ascii 128),
    incident-type:  (string-ascii 64),
    commander:      principal,
    opened-block:   uint,
    updated-block:  uint,
    closed-block:   (optional uint),
    resource-count: uint,
    proposal-count: uint
  }
)

;; Incident commander index (incident-id -> commander principal)
(define-map incident-commanders
  { incident-id: uint }
  { commander: principal }
)

;; Deputy / co-commanders per incident
(define-map deputy-commanders
  { incident-id: uint, deputy: principal }
  { authorized-block: uint }
)

;; Shared resource pool
(define-map resources
  { resource-id: uint }
  {
    name:             (string-ascii 64),
    resource-type:    uint,
    description:      (string-ascii 128),
    quantity:         uint,
    available:        uint,
    owner:            principal,
    registered-block: uint
  }
)

;; Resource staging orders - assigns pool resources to an incident
(define-map staging-orders
  { staging-id: uint }
  {
    incident-id:    uint,
    resource-id:    uint,
    quantity:       uint,
    requested-by:   principal,
    staged-block:   uint,
    released-block: (optional uint),
    active:         bool,
    notes:          (string-ascii 128)
  }
)

;; Cumulative staged quantity per resource per incident
(define-map resource-incident-staging
  { resource-id: uint, incident-id: uint }
  { staged-quantity: uint }
)

;; Governance proposals for incident-command decisions
(define-map proposals
  { proposal-id: uint }
  {
    incident-id:    uint,
    title:          (string-ascii 128),
    description:    (string-ascii 256),
    proposed-by:    principal,
    created-block:  uint,
    deadline-block: uint,
    fast-track:     bool,
    vote-yes:       uint,
    vote-no:        uint,
    vote-abstain:   uint,
    executed:       bool,
    passed:         bool,
    closed:         bool,
    action-type:    (string-ascii 32)
  }
)

;; Individual vote records
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote:       (string-ascii 8),
    cast-block: uint
  }
)

;; Incident activity log entries
(define-map incident-logs
  { incident-id: uint, log-index: uint }
  {
    actor:        principal,
    action:       (string-ascii 64),
    details:      (string-ascii 256),
    logged-block: uint
  }
)

;; Per-incident log entry counter
(define-map incident-log-counts
  { incident-id: uint }
  { count: uint }
)

;; =============================================================================
;; PRIVATE HELPERS
;; =============================================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-registered-responder (who principal))
  (match (map-get? responders { responder: who })
    entry (get active entry)
    false
  )
)

(define-private (is-incident-commander (incident-id uint) (who principal))
  (match (map-get? incident-commanders { incident-id: incident-id })
    entry (is-eq (get commander entry) who)
    false
  )
)

(define-private (is-deputy-commander (incident-id uint) (who principal))
  (is-some (map-get? deputy-commanders { incident-id: incident-id, deputy: who }))
)

(define-private (can-command (incident-id uint) (who principal))
  (or
    (is-incident-commander incident-id who)
    (is-deputy-commander incident-id who)
    (is-contract-owner)
  )
)

(define-private (valid-severity (s uint))
  (and (>= s u1) (<= s u5))
)

(define-private (valid-resource-type (rt uint))
  (and (>= rt u1) (<= rt u5))
)

(define-private (compute-vote-window (severity uint))
  (if (or (is-eq severity SEVERITY-CRITICAL)
          (is-eq severity SEVERITY-CATASTROPHIC))
    FAST-TRACK-BLOCKS
    VOTE-WINDOW-BLOCKS
  )
)

(define-private (append-incident-log
    (incident-id uint)
    (action  (string-ascii 64))
    (details (string-ascii 256)))
  (let (
    (current-count
      (default-to u0
        (get count (map-get? incident-log-counts { incident-id: incident-id }))))
  )
    (map-set incident-logs
      { incident-id: incident-id, log-index: current-count }
      {
        actor:        tx-sender,
        action:       action,
        details:      details,
        logged-block: stacks-block-height
      }
    )
    (map-set incident-log-counts
      { incident-id: incident-id }
      { count: (+ current-count u1) }
    )
  )
)

(define-private (check-quorum (yes uint) (no uint) (abstain uint))
  (let (
    (total (+ yes (+ no abstain)))
  )
    (if (is-eq total u0)
      false
      (>= (* yes u100) (* total QUORUM-THRESHOLD))
    )
  )
)

;; =============================================================================
;; ADMIN / PROTOCOL FUNCTIONS
;; =============================================================================

;; Pause or unpause the protocol for emergency governance override
(define-public (set-protocol-paused (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set protocol-paused paused)
    (ok paused)
  )
)

;; =============================================================================
;; RESPONDER REGISTRATION
;; =============================================================================

;; Register the caller as a new responder
;; role examples: "responder" | "commander" | "logistics" | "medical"
(define-public (register-responder
    (name (string-ascii 64))
    (role (string-ascii 32)))
  (begin
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? responders { responder: tx-sender })) ERR-RESPONDER-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len role) u0) ERR-INVALID-PARAMS)
    (map-set responders
      { responder: tx-sender }
      {
        name:              name,
        role:              role,
        active:            true,
        joined-block:      stacks-block-height,
        incidents-handled: u0
      }
    )
    (var-set total-responders (+ (var-get total-responders) u1))
    (ok true)
  )
)

;; Update the caller's responder role
(define-public (update-responder-role (new-role (string-ascii 32)))
  (let (
    (entry (unwrap! (map-get? responders { responder: tx-sender }) ERR-RESPONDER-NOT-FOUND))
  )
    (asserts! (get active entry) ERR-NOT-AUTHORIZED)
    (asserts! (> (len new-role) u0) ERR-INVALID-PARAMS)
    (map-set responders
      { responder: tx-sender }
      (merge entry { role: new-role })
    )
    (ok true)
  )
)

;; Deactivate a responder (self or contract owner)
(define-public (deactivate-responder (who principal))
  (let (
    (entry (unwrap! (map-get? responders { responder: who }) ERR-RESPONDER-NOT-FOUND))
  )
    (asserts! (or (is-eq tx-sender who) (is-contract-owner)) ERR-NOT-AUTHORIZED)
    (map-set responders
      { responder: who }
      (merge entry { active: false })
    )
    (ok true)
  )
)

;; Reactivate a responder (contract owner only)
(define-public (reactivate-responder (who principal))
  (let (
    (entry (unwrap! (map-get? responders { responder: who }) ERR-RESPONDER-NOT-FOUND))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set responders
      { responder: who }
      (merge entry { active: true })
    )
    (ok true)
  )
)

;; =============================================================================
;; INCIDENT MANAGEMENT
;; =============================================================================

;; Open a new incident - caller becomes the initial incident commander
(define-public (open-incident
    (title         (string-ascii 128))
    (description   (string-ascii 256))
    (severity      uint)
    (location      (string-ascii 128))
    (incident-type (string-ascii 64)))
  (let (
    (incident-id (+ (var-get incident-nonce) u1))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-responder tx-sender) ERR-NOT-REGISTERED)
    (asserts! (valid-severity severity) ERR-INVALID-SEVERITY)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (var-set incident-nonce incident-id)
    (map-set incidents
      { incident-id: incident-id }
      {
        title:          title,
        description:    description,
        severity:       severity,
        status:         STATUS-OPEN,
        location:       location,
        incident-type:  incident-type,
        commander:      tx-sender,
        opened-block:   stacks-block-height,
        updated-block:  stacks-block-height,
        closed-block:   none,
        resource-count: u0,
        proposal-count: u0
      }
    )
    (map-set incident-commanders
      { incident-id: incident-id }
      { commander: tx-sender }
    )
    (map-set incident-log-counts
      { incident-id: incident-id }
      { count: u0 }
    )
    (append-incident-log incident-id "INCIDENT-OPENED" description)
    (ok incident-id)
  )
)

;; Update incident severity level (commander or deputy)
(define-public (update-incident-severity (incident-id uint) (new-severity uint))
  (let (
    (inc (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (can-command incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (asserts! (valid-severity new-severity) ERR-INVALID-SEVERITY)
    (map-set incidents
      { incident-id: incident-id }
      (merge inc {
        severity:      new-severity,
        updated-block: stacks-block-height
      })
    )
    (append-incident-log incident-id "SEVERITY-UPDATED" "Severity level changed by commander")
    (ok true)
  )
)

;; Advance incident status: open -> contained -> resolved -> closed
(define-public (update-incident-status (incident-id uint) (new-status uint))
  (let (
    (inc (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (can-command incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (asserts! (and (>= new-status u1) (<= new-status u4)) ERR-INVALID-PARAMS)
    (map-set incidents
      { incident-id: incident-id }
      (merge inc {
        status:        new-status,
        updated-block: stacks-block-height,
        closed-block:  (if (is-eq new-status STATUS-CLOSED)
                          (some stacks-block-height)
                          (get closed-block inc))
      })
    )
    (append-incident-log incident-id "STATUS-UPDATED" "Incident status changed by commander")
    (ok true)
  )
)

;; Update incident description / situational notes
(define-public (update-incident-description
    (incident-id     uint)
    (new-description (string-ascii 256)))
  (let (
    (inc (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (can-command incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (map-set incidents
      { incident-id: incident-id }
      (merge inc {
        description:   new-description,
        updated-block: stacks-block-height
      })
    )
    (append-incident-log incident-id "DESCRIPTION-UPDATED" new-description)
    (ok true)
  )
)

;; Transfer incident command to another registered responder
(define-public (transfer-command (incident-id uint) (new-commander principal))
  (let (
    (inc (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (can-command incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts! (is-registered-responder new-commander) ERR-NOT-REGISTERED)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (map-set incident-commanders
      { incident-id: incident-id }
      { commander: new-commander }
    )
    (map-set incidents
      { incident-id: incident-id }
      (merge inc {
        commander:     new-commander,
        updated-block: stacks-block-height
      })
    )
    (append-incident-log incident-id "COMMAND-TRANSFERRED" "Incident command transferred to new commander")
    (ok true)
  )
)

;; Appoint a deputy / co-commander for an incident
(define-public (appoint-deputy (incident-id uint) (deputy principal))
  (let (
    (inc (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-incident-commander incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts! (is-registered-responder deputy) ERR-NOT-REGISTERED)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (map-set deputy-commanders
      { incident-id: incident-id, deputy: deputy }
      { authorized-block: stacks-block-height }
    )
    (append-incident-log incident-id "DEPUTY-APPOINTED" "Deputy commander appointed")
    (ok true)
  )
)

;; Remove a deputy commander
(define-public (remove-deputy (incident-id uint) (deputy principal))
  (begin
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-incident-commander incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts!
      (is-some (map-get? deputy-commanders { incident-id: incident-id, deputy: deputy }))
      ERR-NOT-AUTHORIZED)
    (map-delete deputy-commanders { incident-id: incident-id, deputy: deputy })
    (append-incident-log incident-id "DEPUTY-REMOVED" "Deputy commander authorization revoked")
    (ok true)
  )
)

;; Append a manual situational-awareness log entry (any active responder)
(define-public (add-incident-log
    (incident-id uint)
    (action      (string-ascii 64))
    (details     (string-ascii 256)))
  (let (
    (inc (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-responder tx-sender) ERR-NOT-REGISTERED)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (append-incident-log incident-id action details)
    (ok true)
  )
)

;; =============================================================================
;; RESOURCE POOL MANAGEMENT
;; =============================================================================

;; Register a resource into the shared pool
(define-public (register-resource
    (name          (string-ascii 64))
    (resource-type uint)
    (description   (string-ascii 128))
    (quantity      uint))
  (let (
    (resource-id (+ (var-get resource-nonce) u1))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-responder tx-sender) ERR-NOT-REGISTERED)
    (asserts! (valid-resource-type resource-type) ERR-INVALID-PARAMS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> quantity u0) ERR-INVALID-PARAMS)
    (var-set resource-nonce resource-id)
    (map-set resources
      { resource-id: resource-id }
      {
        name:             name,
        resource-type:    resource-type,
        description:      description,
        quantity:         quantity,
        available:        quantity,
        owner:            tx-sender,
        registered-block: stacks-block-height
      }
    )
    (ok resource-id)
  )
)

;; Adjust total quantity of a resource (owner or admin; add=true to increase, false to decrease)
(define-public (update-resource-quantity
    (resource-id uint)
    (delta-qty   uint)
    (add         bool))
  (let (
    (res (unwrap! (map-get? resources { resource-id: resource-id }) ERR-RESOURCE-NOT-FOUND))
    (new-quantity
      (if add
        (+ (get quantity res) delta-qty)
        (if (>= (get quantity res) delta-qty)
          (- (get quantity res) delta-qty)
          u0)))
    (new-available
      (if add
        (+ (get available res) delta-qty)
        (if (>= (get available res) delta-qty)
          (- (get available res) delta-qty)
          u0)))
  )
    (asserts! (or (is-eq tx-sender (get owner res)) (is-contract-owner)) ERR-NOT-AUTHORIZED)
    (map-set resources
      { resource-id: resource-id }
      (merge res {
        quantity:  new-quantity,
        available: new-available
      })
    )
    (ok true)
  )
)

;; =============================================================================
;; RESOURCE STAGING
;; =============================================================================

;; Assign pool resources to an active incident (commander or deputy)
(define-public (stage-resources
    (incident-id uint)
    (resource-id uint)
    (quantity    uint)
    (notes       (string-ascii 128)))
  (let (
    (inc  (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
    (res  (unwrap! (map-get? resources  { resource-id: resource-id }) ERR-RESOURCE-NOT-FOUND))
    (staging-id (+ (var-get staging-nonce) u1))
    (current-staged
      (default-to u0
        (get staged-quantity
          (map-get? resource-incident-staging
            { resource-id: resource-id, incident-id: incident-id }))))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (can-command incident-id tx-sender) ERR-NOT-COMMANDER)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (asserts! (> quantity u0) ERR-INVALID-PARAMS)
    (asserts! (>= (get available res) quantity) ERR-RESOURCE-UNAVAILABLE)
    (var-set staging-nonce staging-id)
    (map-set staging-orders
      { staging-id: staging-id }
      {
        incident-id:    incident-id,
        resource-id:    resource-id,
        quantity:       quantity,
        requested-by:   tx-sender,
        staged-block:   stacks-block-height,
        released-block: none,
        active:         true,
        notes:          notes
      }
    )
    ;; Reduce available quantity in pool
    (map-set resources
      { resource-id: resource-id }
      (merge res { available: (- (get available res) quantity) })
    )
    ;; Track cumulative staged quantity per resource per incident
    (map-set resource-incident-staging
      { resource-id: resource-id, incident-id: incident-id }
      { staged-quantity: (+ current-staged quantity) }
    )
    ;; Bump incident resource staging counter
    (map-set incidents
      { incident-id: incident-id }
      (merge inc {
        resource-count: (+ (get resource-count inc) u1),
        updated-block:  stacks-block-height
      })
    )
    (append-incident-log incident-id "RESOURCES-STAGED" notes)
    (ok staging-id)
  )
)

;; Return staged resources back to the shared pool
(define-public (release-resources (staging-id uint))
  (let (
    (order (unwrap! (map-get? staging-orders { staging-id: staging-id }) ERR-STAGING-NOT-FOUND))
    (res   (unwrap! (map-get? resources { resource-id: (get resource-id order) }) ERR-RESOURCE-NOT-FOUND))
    (current-staged
      (default-to u0
        (get staged-quantity
          (map-get? resource-incident-staging
            { resource-id: (get resource-id order),
              incident-id: (get incident-id order) }))))
    (release-qty (get quantity order))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (can-command (get incident-id order) tx-sender) ERR-NOT-COMMANDER)
    (asserts! (get active order) ERR-RESOURCE-UNAVAILABLE)
    ;; Mark staging order released
    (map-set staging-orders
      { staging-id: staging-id }
      (merge order {
        active:         false,
        released-block: (some stacks-block-height)
      })
    )
    ;; Return quantity to available pool
    (map-set resources
      { resource-id: (get resource-id order) }
      (merge res {
        available: (+ (get available res) release-qty)
      })
    )
    ;; Reduce tracked staged quantity
    (map-set resource-incident-staging
      { resource-id: (get resource-id order), incident-id: (get incident-id order) }
      { staged-quantity: (if (>= current-staged release-qty)
                            (- current-staged release-qty)
                            u0) }
    )
    (append-incident-log (get incident-id order) "RESOURCES-RELEASED" "Staged resources returned to pool")
    (ok true)
  )
)

;; =============================================================================
;; GOVERNANCE PROPOSALS
;; =============================================================================

;; Create a governance proposal for incident-command decisions
;; action-type examples: "escalate" | "de-escalate" | "reassign" | "release" | "custom"
(define-public (create-proposal
    (incident-id  uint)
    (title        (string-ascii 128))
    (description  (string-ascii 256))
    (action-type  (string-ascii 32)))
  (let (
    (inc         (unwrap! (map-get? incidents { incident-id: incident-id }) ERR-INCIDENT-NOT-FOUND))
    (proposal-id (+ (var-get proposal-nonce) u1))
    (vote-window (compute-vote-window (get severity inc)))
    (deadline    (+ stacks-block-height vote-window))
    (fast-track  (or (is-eq (get severity inc) SEVERITY-CRITICAL)
                     (is-eq (get severity inc) SEVERITY-CATASTROPHIC)))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-responder tx-sender) ERR-NOT-REGISTERED)
    (asserts! (not (is-eq (get status inc) STATUS-CLOSED)) ERR-INCIDENT-CLOSED)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (var-set proposal-nonce proposal-id)
    (map-set proposals
      { proposal-id: proposal-id }
      {
        incident-id:    incident-id,
        title:          title,
        description:    description,
        proposed-by:    tx-sender,
        created-block:  stacks-block-height,
        deadline-block: deadline,
        fast-track:     fast-track,
        vote-yes:       u0,
        vote-no:        u0,
        vote-abstain:   u0,
        executed:       false,
        passed:         false,
        closed:         false,
        action-type:    action-type
      }
    )
    ;; Bump incident proposal counter
    (map-set incidents
      { incident-id: incident-id }
      (merge inc { proposal-count: (+ (get proposal-count inc) u1) })
    )
    (append-incident-log incident-id "PROPOSAL-CREATED" title)
    (ok proposal-id)
  )
)

;; Cast a vote on an open proposal - vote must be "yes", "no", or "abstain"
(define-public (cast-vote (proposal-id uint) (vote (string-ascii 8)))
  (let (
    (prop (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-responder tx-sender) ERR-NOT-REGISTERED)
    (asserts! (not (get closed prop)) ERR-PROPOSAL-CLOSED)
    (asserts! (<= stacks-block-height (get deadline-block prop)) ERR-PROPOSAL-EXPIRED)
    (asserts!
      (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      ERR-ALREADY-VOTED)
    (asserts!
      (or (is-eq vote "yes") (is-eq vote "no") (is-eq vote "abstain"))
      ERR-INVALID-PARAMS)
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote, cast-block: stacks-block-height }
    )
    ;; Update vote tallies
    (map-set proposals
      { proposal-id: proposal-id }
      (if (is-eq vote "yes")
        (merge prop { vote-yes:     (+ (get vote-yes     prop) u1) })
        (if (is-eq vote "no")
          (merge prop { vote-no:    (+ (get vote-no      prop) u1) })
          (merge prop { vote-abstain: (+ (get vote-abstain prop) u1) })
        )
      )
    )
    (ok true)
  )
)

;; Finalize a proposal after its voting deadline has passed
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (prop (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-responder tx-sender) ERR-NOT-REGISTERED)
    (asserts! (not (get closed prop)) ERR-PROPOSAL-CLOSED)
    (asserts! (> stacks-block-height (get deadline-block prop)) ERR-PROPOSAL-NOT-FOUND)
    (let (
      (passed (check-quorum (get vote-yes prop) (get vote-no prop) (get vote-abstain prop)))
    )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge prop {
          executed: true,
          passed:   passed,
          closed:   true
        })
      )
      (append-incident-log
        (get incident-id prop)
        "PROPOSAL-FINALIZED"
        (if passed "Proposal passed and executed" "Proposal failed - quorum not met")
      )
      (ok passed)
    )
  )
)

;; Close a proposal early without execution (incident commander or contract owner)
(define-public (close-proposal-early (proposal-id uint))
  (let (
    (prop (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
    (asserts!
      (or (can-command (get incident-id prop) tx-sender) (is-contract-owner))
      ERR-NOT-AUTHORIZED)
    (asserts! (not (get closed prop)) ERR-PROPOSAL-CLOSED)
    (map-set proposals
      { proposal-id: proposal-id }
      (merge prop { closed: true })
    )
    (append-incident-log (get incident-id prop) "PROPOSAL-CLOSED-EARLY" "Proposal closed by commander")
    (ok true)
  )
)

;; =============================================================================
;; READ-ONLY FUNCTIONS
;; =============================================================================

;; Get full incident record
(define-read-only (get-incident (incident-id uint))
  (map-get? incidents { incident-id: incident-id })
)

;; Get the current incident commander
(define-read-only (get-incident-commander (incident-id uint))
  (map-get? incident-commanders { incident-id: incident-id })
)

;; Check deputy authorization for a given principal on an incident
(define-read-only (get-deputy-info (incident-id uint) (deputy principal))
  (map-get? deputy-commanders { incident-id: incident-id, deputy: deputy })
)

;; Get resource pool entry
(define-read-only (get-resource (resource-id uint))
  (map-get? resources { resource-id: resource-id })
)

;; Get a staging order record
(define-read-only (get-staging-order (staging-id uint))
  (map-get? staging-orders { staging-id: staging-id })
)

;; Get the total staged units of a resource for a specific incident
(define-read-only (get-staged-for-incident (resource-id uint) (incident-id uint))
  (default-to u0
    (get staged-quantity
      (map-get? resource-incident-staging { resource-id: resource-id, incident-id: incident-id })))
)

;; Get a governance proposal record
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get a specific vote cast by a voter on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get responder profile
(define-read-only (get-responder (who principal))
  (map-get? responders { responder: who })
)

;; Get a specific log entry for an incident
(define-read-only (get-log-entry (incident-id uint) (log-index uint))
  (map-get? incident-logs { incident-id: incident-id, log-index: log-index })
)

;; Get the total number of log entries for an incident
(define-read-only (get-log-count (incident-id uint))
  (default-to u0
    (get count (map-get? incident-log-counts { incident-id: incident-id })))
)

;; Get overall protocol state summary
(define-read-only (get-protocol-state)
  {
    paused:           (var-get protocol-paused),
    total-responders: (var-get total-responders),
    incident-count:   (var-get incident-nonce),
    resource-count:   (var-get resource-nonce),
    proposal-count:   (var-get proposal-nonce),
    staging-count:    (var-get staging-nonce)
  }
)

;; Check whether a proposal is still within its voting window
(define-read-only (is-proposal-active (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    prop
      (and
        (not (get closed prop))
        (<= stacks-block-height (get deadline-block prop)))
    false
  )
)

;; Preview whether a proposal currently meets quorum (before finalization)
(define-read-only (check-proposal-quorum (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    prop
      (check-quorum (get vote-yes prop) (get vote-no prop) (get vote-abstain prop))
    false
  )
)

;; Return current Stacks block height (useful for UI deadline calculations)
(define-read-only (get-current-block)
  stacks-block-height
)
