;; Multi-Signature Treasury Management Contract
;; A comprehensive treasury management system with proposal-based governance

;; ===========================================
;; TIME MANAGEMENT FUNCTIONS
;; ===========================================

(define-public (advance-time)
  ;; Allow any signer to advance the time counter
  ;; This simulates block progression in absence of block-height
  (begin
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (var-set current-block-counter (+ (var-get current-block-counter) u1))
    (ok (var-get current-block-counter))
  )
)

;; ===========================================
;; CONSTANTS AND ERROR CODES
;; ===========================================

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_SIGNER (err u101))
(define-constant ERR_ALREADY_SIGNER (err u102))
(define-constant ERR_NOT_ENOUGH_SIGNERS (err u103))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u104))
(define-constant ERR_ALREADY_VOTED (err u105))
(define-constant ERR_PROPOSAL_EXPIRED (err u106))
(define-constant ERR_PROPOSAL_ALREADY_EXECUTED (err u107))
(define-constant ERR_INSUFFICIENT_APPROVALS (err u108))
(define-constant ERR_TRANSFER_FAILED (err u109))
(define-constant ERR_INVALID_THRESHOLD (err u110))
(define-constant ERR_INVALID_AMOUNT (err u111))

;; Time constants (in transaction counts - simulating blocks)
(define-constant PROPOSAL_DURATION u100) ;; 100 transactions as duration
(define-constant MIN_SIGNERS u3)
(define-constant MAX_SIGNERS u20)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

(define-data-var proposal-counter uint u0)
(define-data-var signature-threshold uint u2)
(define-data-var total-signers uint u1)
(define-data-var current-block-counter uint u0)

;; ===========================================
;; DATA MAPS
;; ===========================================

;; Track authorized signers
(define-map signers principal bool)

;; Store proposal details
(define-map proposals 
  uint 
  {
    proposer: principal,
    proposal-type: (string-ascii 20),
    recipient: (optional principal),
    amount: uint,
    description: (string-ascii 500),
    created-at: uint,
    expires-at: uint,
    executed: bool,
    approvals: uint,
    rejections: uint,
    new-signer: (optional principal),
    remove-signer: (optional principal),
    new-threshold: (optional uint)
  }
)

;; Track votes for each proposal
(define-map proposal-votes 
  { proposal-id: uint, voter: principal }
  { approved: bool, timestamp: uint }
)

;; Track signer list for enumeration
(define-map signer-list uint principal)

;; ===========================================
;; INITIALIZATION
;; ===========================================

;; Initialize contract with deployer as first signer
(map-set signers CONTRACT_OWNER true)
(map-set signer-list u1 CONTRACT_OWNER)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

(define-private (is-signer (user principal))
  (default-to false (map-get? signers user))
)

(define-private (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

(define-private (get-current-time)
  ;; Increment and return current block counter to simulate time progression
  (let ((current (+ (var-get current-block-counter) u1)))
    (var-set current-block-counter current)
    current
  )
)

(define-private (get-current-block-read-only)
  ;; Read-only version that doesn't increment counter
  (var-get current-block-counter)
)

(define-private (is-proposal-active (proposal { proposer: principal, proposal-type: (string-ascii 20), recipient: (optional principal), amount: uint, description: (string-ascii 500), created-at: uint, expires-at: uint, executed: bool, approvals: uint, rejections: uint, new-signer: (optional principal), remove-signer: (optional principal), new-threshold: (optional uint) }))
  (and 
    (< (get-current-block-read-only) (get expires-at proposal))
    (not (get executed proposal))
  )
)

(define-private (meets-approval-threshold (approvals uint))
  (>= approvals (var-get signature-threshold))
)

;; ===========================================
;; SIGNER MANAGEMENT FUNCTIONS
;; ===========================================

(define-public (add-signer (new-signer principal))
  (let (
    (current-time (get-current-time))
    (proposal-id (+ (var-get proposal-counter) u1))
  )
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (not (is-signer new-signer)) ERR_ALREADY_SIGNER)
    (asserts! (< (var-get total-signers) MAX_SIGNERS) ERR_NOT_AUTHORIZED)
    
    (var-set proposal-counter proposal-id)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      proposal-type: "add-signer",
      recipient: none,
      amount: u0,
      description: "Add new signer to treasury",
      created-at: current-time,
      expires-at: (+ current-time PROPOSAL_DURATION),
      executed: false,
      approvals: u1,
      rejections: u0,
      new-signer: (some new-signer),
      remove-signer: none,
      new-threshold: none
    })
    
    ;; Auto-vote approve from proposer
    (map-set proposal-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { approved: true, timestamp: current-time }
    )
    
    (ok proposal-id)
  )
)

(define-public (remove-signer (target-signer principal))
  (let (
    (current-time (get-current-time))
    (proposal-id (+ (var-get proposal-counter) u1))
  )
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (is-signer target-signer) ERR_INVALID_SIGNER)
    (asserts! (> (var-get total-signers) MIN_SIGNERS) ERR_NOT_ENOUGH_SIGNERS)
    (asserts! (not (is-eq target-signer tx-sender)) ERR_NOT_AUTHORIZED)
    
    (var-set proposal-counter proposal-id)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      proposal-type: "remove-signer",
      recipient: none,
      amount: u0,
      description: "Remove signer from treasury",
      created-at: current-time,
      expires-at: (+ current-time PROPOSAL_DURATION),
      executed: false,
      approvals: u1,
      rejections: u0,
      new-signer: none,
      remove-signer: (some target-signer),
      new-threshold: none
    })
    
    ;; Auto-vote approve from proposer
    (map-set proposal-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { approved: true, timestamp: current-time }
    )
    
    (ok proposal-id)
  )
)

(define-public (change-threshold (new-threshold uint))
  (let (
    (current-time (get-current-time))
    (proposal-id (+ (var-get proposal-counter) u1))
  )
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (and (>= new-threshold u1) (<= new-threshold (var-get total-signers))) ERR_INVALID_THRESHOLD)
    
    (var-set proposal-counter proposal-id)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      proposal-type: "change-threshold",
      recipient: none,
      amount: u0,
      description: "Change signature threshold",
      created-at: current-time,
      expires-at: (+ current-time PROPOSAL_DURATION),
      executed: false,
      approvals: u1,
      rejections: u0,
      new-signer: none,
      remove-signer: none,
      new-threshold: (some new-threshold)
    })
    
    ;; Auto-vote approve from proposer
    (map-set proposal-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { approved: true, timestamp: current-time }
    )
    
    (ok proposal-id)
  )
)

;; ===========================================
;; TREASURY MANAGEMENT FUNCTIONS
;; ===========================================

(define-public (propose-transfer (recipient principal) (amount uint) (description (string-ascii 500)))
  (let (
    (current-time (get-current-time))
    (proposal-id (+ (var-get proposal-counter) u1))
  )
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (var-set proposal-counter proposal-id)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      proposal-type: "transfer",
      recipient: (some recipient),
      amount: amount,
      description: description,
      created-at: current-time,
      expires-at: (+ current-time PROPOSAL_DURATION),
      executed: false,
      approvals: u1,
      rejections: u0,
      new-signer: none,
      remove-signer: none,
      new-threshold: none
    })
    
    ;; Auto-vote approve from proposer
    (map-set proposal-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { approved: true, timestamp: current-time }
    )
    
    (ok proposal-id)
  )
)

(define-public (vote-proposal (proposal-id uint) (approve bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (current-time (get-current-time))
  )
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (not (has-voted proposal-id tx-sender)) ERR_ALREADY_VOTED)
    (asserts! (is-proposal-active proposal) ERR_PROPOSAL_EXPIRED)
    
    ;; Record the vote
    (map-set proposal-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { approved: approve, timestamp: current-time }
    )
    
    ;; Update proposal vote counts
    (map-set proposals proposal-id
      (merge proposal {
        approvals: (if approve 
                     (+ (get approvals proposal) u1)
                     (get approvals proposal)),
        rejections: (if approve
                      (get rejections proposal)
                      (+ (get rejections proposal) u1))
      })
    )
    
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (proposal-type (get proposal-type proposal))
  )
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (not (get executed proposal)) ERR_PROPOSAL_ALREADY_EXECUTED)
    (asserts! (meets-approval-threshold (get approvals proposal)) ERR_INSUFFICIENT_APPROVALS)
    
    ;; Mark as executed first
    (map-set proposals proposal-id (merge proposal { executed: true }))
    
    ;; Execute based on proposal type
    (if (is-eq proposal-type "transfer")
      (execute-transfer proposal)
      (if (is-eq proposal-type "add-signer")
        (execute-add-signer proposal)
        (if (is-eq proposal-type "remove-signer")
          (execute-remove-signer proposal)
          (if (is-eq proposal-type "change-threshold")
            (execute-change-threshold proposal)
            (ok true)
          )
        )
      )
    )
  )
)

(define-private (execute-transfer (proposal { proposer: principal, proposal-type: (string-ascii 20), recipient: (optional principal), amount: uint, description: (string-ascii 500), created-at: uint, expires-at: uint, executed: bool, approvals: uint, rejections: uint, new-signer: (optional principal), remove-signer: (optional principal), new-threshold: (optional uint) }))
  (let (
    (recipient (unwrap! (get recipient proposal) ERR_TRANSFER_FAILED))
    (amount (get amount proposal))
  )
    (as-contract (stx-transfer? amount tx-sender recipient))
  )
)

(define-private (execute-add-signer (proposal { proposer: principal, proposal-type: (string-ascii 20), recipient: (optional principal), amount: uint, description: (string-ascii 500), created-at: uint, expires-at: uint, executed: bool, approvals: uint, rejections: uint, new-signer: (optional principal), remove-signer: (optional principal), new-threshold: (optional uint) }))
  (let (
    (new-signer (unwrap! (get new-signer proposal) ERR_INVALID_SIGNER))
    (new-total (+ (var-get total-signers) u1))
  )
    (map-set signers new-signer true)
    (map-set signer-list new-total new-signer)
    (var-set total-signers new-total)
    (ok true)
  )
)

(define-private (execute-remove-signer (proposal { proposer: principal, proposal-type: (string-ascii 20), recipient: (optional principal), amount: uint, description: (string-ascii 500), created-at: uint, expires-at: uint, executed: bool, approvals: uint, rejections: uint, new-signer: (optional principal), remove-signer: (optional principal), new-threshold: (optional uint) }))
  (let (
    (target-signer (unwrap! (get remove-signer proposal) ERR_INVALID_SIGNER))
  )
    (map-delete signers target-signer)
    (var-set total-signers (- (var-get total-signers) u1))
    ;; Adjust threshold if necessary
    (if (> (var-get signature-threshold) (var-get total-signers))
      (var-set signature-threshold (var-get total-signers))
      true
    )
    (ok true)
  )
)

(define-private (execute-change-threshold (proposal { proposer: principal, proposal-type: (string-ascii 20), recipient: (optional principal), amount: uint, description: (string-ascii 500), created-at: uint, expires-at: uint, executed: bool, approvals: uint, rejections: uint, new-signer: (optional principal), remove-signer: (optional principal), new-threshold: (optional uint) }))
  (let (
    (new-threshold (unwrap! (get new-threshold proposal) ERR_INVALID_THRESHOLD))
  )
    (var-set signature-threshold new-threshold)
    (ok true)
  )
)

;; ===========================================
;; DEPOSIT FUNCTION
;; ===========================================

(define-public (deposit (amount uint))
  (stx-transfer? amount tx-sender (as-contract tx-sender))
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

(define-read-only (get-treasury-balance)
  (stx-get-balance (as-contract tx-sender))
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (is-authorized-signer (user principal))
  (is-signer user)
)

(define-read-only (get-signature-threshold)
  (var-get signature-threshold)
)

(define-read-only (get-total-signers)
  (var-get total-signers)
)

(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

(define-read-only (get-signer-at-index (index uint))
  (map-get? signer-list index)
)

(define-read-only (get-current-block)
  (get-current-block-read-only)
)

(define-read-only (check-proposal-status (proposal-id uint))
  (let ((proposal (map-get? proposals proposal-id)))
    (match proposal
      proposal-data {
        proposal-exists: true,
        active: (is-proposal-active proposal-data),
        current-time: (get-current-block-read-only),
        expires-at: (get expires-at proposal-data),
        executed: (get executed proposal-data),
        approvals: (get approvals proposal-data),
        needs-approvals: (var-get signature-threshold)
      }
      { proposal-exists: false, active: false, current-time: (get-current-block-read-only), expires-at: u0, executed: false, approvals: u0, needs-approvals: (var-get signature-threshold) }
    )
  )
)

;; ===========================================
;; EMERGENCY FUNCTIONS
;; ===========================================

(define-public (emergency-pause)
  (begin
    (asserts! (is-signer tx-sender) ERR_NOT_AUTHORIZED)
    ;; In a real implementation, you might want to add a pause mechanism
    ;; For now, this is a placeholder for emergency functionality
    (ok true)
  )
)