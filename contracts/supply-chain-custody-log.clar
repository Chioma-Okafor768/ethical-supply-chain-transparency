;; title: supply-chain-custody-log
;; version: 1.0.0
;; summary: Records custody chain of products with cryptographic proof
;; description: Manages every transfer of goods between suppliers, manufacturers,
;;              distributors, and retailers with proof of custody and condition.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-transfer (err u105))
(define-constant err-invalid-temperature (err u106))

;; data vars
(define-data-var batch-nonce uint u0)
(define-data-var transfer-nonce uint u0)
(define-data-var checkpoint-nonce uint u0)

;; data maps
(define-map batches
  { batch-id: uint }
  {
    product-name: (string-ascii 100),
    origin: (string-ascii 100),
    current-custodian: principal,
    status: (string-ascii 20),
    created-at: uint,
    updated-at: uint,
    quantity: uint,
    unit: (string-ascii 20)
  }
)

(define-map transfers
  { transfer-id: uint }
  {
    batch-id: uint,
    from-custodian: principal,
    to-custodian: principal,
    transfer-type: (string-ascii 50),
    location: (string-ascii 200),
    gps-coordinates: (string-ascii 100),
    timestamp: uint,
    condition-notes: (string-ascii 500),
    signature-hash: (buff 32)
  }
)

(define-map quality-checkpoints
  { checkpoint-id: uint }
  {
    batch-id: uint,
    inspector: principal,
    checkpoint-type: (string-ascii 50),
    passed: bool,
    temperature: int,
    humidity: uint,
    notes: (string-ascii 500),
    timestamp: uint,
    compliance-doc-hash: (buff 32)
  }
)

(define-map authorized-participants
  { participant: principal }
  { 
    role: (string-ascii 30),
    organization: (string-ascii 100),
    authorized: bool,
    authorized-at: uint
  }
)

(define-map batch-transfer-history
  { batch-id: uint, index: uint }
  { transfer-id: uint }
)

(define-map batch-checkpoint-history
  { batch-id: uint, index: uint }
  { checkpoint-id: uint }
)

(define-map batch-transfer-count
  { batch-id: uint }
  { count: uint }
)

(define-map batch-checkpoint-count
  { batch-id: uint }
  { count: uint }
)

;; private functions
(define-private (is-authorized (participant principal))
  (match (map-get? authorized-participants { participant: participant })
    auth-data (get authorized auth-data)
    false
  )
)

;; public functions
(define-public (authorize-participant (participant principal) (role (string-ascii 30)) (organization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-participants
      { participant: participant }
      {
        role: role,
        organization: organization,
        authorized: true,
        authorized-at: stacks-block-height
      }
    ))
  )
)

(define-public (revoke-participant (participant principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? authorized-participants { participant: participant })
      auth-data
        (ok (map-set authorized-participants
          { participant: participant }
          (merge auth-data { authorized: false })
        ))
      err-not-found
    )
  )
)

(define-public (register-batch 
  (product-name (string-ascii 100))
  (origin (string-ascii 100))
  (quantity uint)
  (unit (string-ascii 20))
)
  (let
    (
      (batch-id (var-get batch-nonce))
    )
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (map-set batches
      { batch-id: batch-id }
      {
        product-name: product-name,
        origin: origin,
        current-custodian: tx-sender,
        status: "registered",
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        quantity: quantity,
        unit: unit
      }
    )
    (map-set batch-transfer-count { batch-id: batch-id } { count: u0 })
    (map-set batch-checkpoint-count { batch-id: batch-id } { count: u0 })
    (var-set batch-nonce (+ batch-id u1))
    (ok batch-id)
  )
)

(define-public (transfer-custody
  (batch-id uint)
  (to-custodian principal)
  (transfer-type (string-ascii 50))
  (location (string-ascii 200))
  (gps-coordinates (string-ascii 100))
  (condition-notes (string-ascii 500))
  (signature-hash (buff 32))
)
  (let
    (
      (transfer-id (var-get transfer-nonce))
      (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
      (transfer-count-data (unwrap! (map-get? batch-transfer-count { batch-id: batch-id }) err-not-found))
      (current-count (get count transfer-count-data))
    )
    (asserts! (is-eq (get current-custodian batch-data) tx-sender) err-unauthorized)
    (asserts! (is-authorized to-custodian) err-unauthorized)
    (map-set transfers
      { transfer-id: transfer-id }
      {
        batch-id: batch-id,
        from-custodian: tx-sender,
        to-custodian: to-custodian,
        transfer-type: transfer-type,
        location: location,
        gps-coordinates: gps-coordinates,
        timestamp: stacks-block-height,
        condition-notes: condition-notes,
        signature-hash: signature-hash
      }
    )
    (map-set batch-transfer-history
      { batch-id: batch-id, index: current-count }
      { transfer-id: transfer-id }
    )
    (map-set batch-transfer-count
      { batch-id: batch-id }
      { count: (+ current-count u1) }
    )
    (map-set batches
      { batch-id: batch-id }
      (merge batch-data {
        current-custodian: to-custodian,
        status: "in-transit",
        updated-at: stacks-block-height
      })
    )
    (var-set transfer-nonce (+ transfer-id u1))
    (ok transfer-id)
  )
)

(define-public (record-quality-checkpoint
  (batch-id uint)
  (checkpoint-type (string-ascii 50))
  (passed bool)
  (temperature int)
  (humidity uint)
  (notes (string-ascii 500))
  (compliance-doc-hash (buff 32))
)
  (let
    (
      (checkpoint-id (var-get checkpoint-nonce))
      (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
      (checkpoint-count-data (unwrap! (map-get? batch-checkpoint-count { batch-id: batch-id }) err-not-found))
      (current-count (get count checkpoint-count-data))
    )
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (and (>= temperature -50) (<= temperature 100)) err-invalid-temperature)
    (map-set quality-checkpoints
      { checkpoint-id: checkpoint-id }
      {
        batch-id: batch-id,
        inspector: tx-sender,
        checkpoint-type: checkpoint-type,
        passed: passed,
        temperature: temperature,
        humidity: humidity,
        notes: notes,
        timestamp: stacks-block-height,
        compliance-doc-hash: compliance-doc-hash
      }
    )
    (map-set batch-checkpoint-history
      { batch-id: batch-id, index: current-count }
      { checkpoint-id: checkpoint-id }
    )
    (map-set batch-checkpoint-count
      { batch-id: batch-id }
      { count: (+ current-count u1) }
    )
    (map-set batches
      { batch-id: batch-id }
      (merge batch-data {
        status: (if passed "passed-qc" "failed-qc"),
        updated-at: stacks-block-height
      })
    )
    (var-set checkpoint-nonce (+ checkpoint-id u1))
    (ok checkpoint-id)
  )
)

(define-public (update-batch-status (batch-id uint) (new-status (string-ascii 20)))
  (let
    (
      (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
    )
    (asserts! (is-eq (get current-custodian batch-data) tx-sender) err-unauthorized)
    (ok (map-set batches
      { batch-id: batch-id }
      (merge batch-data {
        status: new-status,
        updated-at: stacks-block-height
      })
    ))
  )
)

;; read only functions
(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

(define-read-only (get-transfer (transfer-id uint))
  (map-get? transfers { transfer-id: transfer-id })
)

(define-read-only (get-checkpoint (checkpoint-id uint))
  (map-get? quality-checkpoints { checkpoint-id: checkpoint-id })
)

(define-read-only (get-participant-info (participant principal))
  (map-get? authorized-participants { participant: participant })
)

(define-read-only (get-batch-transfer-by-index (batch-id uint) (index uint))
  (match (map-get? batch-transfer-history { batch-id: batch-id, index: index })
    history-data (map-get? transfers { transfer-id: (get transfer-id history-data) })
    none
  )
)

(define-read-only (get-batch-checkpoint-by-index (batch-id uint) (index uint))
  (match (map-get? batch-checkpoint-history { batch-id: batch-id, index: index })
    history-data (map-get? quality-checkpoints { checkpoint-id: (get checkpoint-id history-data) })
    none
  )
)

(define-read-only (get-batch-transfer-count (batch-id uint))
  (default-to { count: u0 } (map-get? batch-transfer-count { batch-id: batch-id }))
)

(define-read-only (get-batch-checkpoint-count (batch-id uint))
  (default-to { count: u0 } (map-get? batch-checkpoint-count { batch-id: batch-id }))
)

(define-read-only (get-current-batch-nonce)
  (var-get batch-nonce)
)

(define-read-only (get-current-transfer-nonce)
  (var-get transfer-nonce)
)

(define-read-only (get-current-checkpoint-nonce)
  (var-get checkpoint-nonce)
)

