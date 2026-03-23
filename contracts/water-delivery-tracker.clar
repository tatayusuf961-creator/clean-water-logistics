;; Clean Water Delivery Logistics Tracker
;; Prevents water diversion through blockchain-based delivery verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-volume (err u105))
(define-constant err-delivery-locked (err u106))
(define-constant err-checkpoint-failed (err u107))
(define-constant err-time-expired (err u108))
(define-constant err-not-completed (err u109))
(define-constant err-already-confirmed (err u110))
(define-constant err-volume-mismatch (err u111))
(define-constant err-invalid-checkpoint (err u112))

;; Data Variables
(define-data-var delivery-nonce uint u0)
(define-data-var truck-nonce uint u0)
(define-data-var checkpoint-nonce uint u0)
(define-data-var token-nonce uint u0)
(define-data-var total-deliveries-completed uint u0)
(define-data-var total-water-delivered uint u0)

;; Truck registration data
(define-map trucks
  { truck-id: uint }
  {
    operator: principal,
    license-plate: (string-ascii 20),
    capacity-liters: uint,
    active: bool,
    total-deliveries: uint,
    reputation-score: uint,
    registered-at: uint
  }
)

;; Delivery manifest data
(define-map deliveries
  { delivery-id: uint }
  {
    truck-id: uint,
    operator: principal,
    source-location: (string-ascii 100),
    destination-location: (string-ascii 100),
    recipient: principal,
    expected-volume-liters: uint,
    actual-volume-liters: uint,
    seal-code: (string-ascii 64),
    status: (string-ascii 20),
    created-at: uint,
    started-at: uint,
    completed-at: uint,
    confirmed-by-recipient: bool,
    checkpoint-count: uint,
    quality-rating: uint
  }
)

;; Checkpoint verification data
(define-map checkpoints
  { checkpoint-id: uint }
  {
    delivery-id: uint,
    checkpoint-type: (string-ascii 20),
    location: (string-ascii 100),
    volume-reading: uint,
    timestamp: uint,
    verified-by: principal,
    seal-intact: bool,
    notes: (string-ascii 200)
  }
)

;; Delivery completion tokens
(define-map delivery-tokens
  { token-id: uint }
  {
    delivery-id: uint,
    recipient: principal,
    volume-delivered: uint,
    quality-score: uint,
    issued-at: uint,
    verified: bool
  }
)

;; Truck operator authorization
(define-map authorized-operators
  { operator: principal }
  { authorized: bool, authorized-at: uint }
)

;; Recipient registration
(define-map registered-recipients
  { recipient: principal }
  { location: (string-ascii 100), total-received: uint, registered-at: uint }
)

;; Delivery to checkpoint mapping
(define-map delivery-checkpoint-list
  { delivery-id: uint, index: uint }
  { checkpoint-id: uint }
)

;; Read-only functions

(define-read-only (get-truck (truck-id uint))
  (map-get? trucks { truck-id: truck-id })
)

(define-read-only (get-delivery (delivery-id uint))
  (map-get? deliveries { delivery-id: delivery-id })
)

(define-read-only (get-checkpoint (checkpoint-id uint))
  (map-get? checkpoints { checkpoint-id: checkpoint-id })
)

(define-read-only (get-delivery-token (token-id uint))
  (map-get? delivery-tokens { token-id: token-id })
)

(define-read-only (is-operator-authorized (operator principal))
  (default-to false (get authorized (map-get? authorized-operators { operator: operator })))
)

(define-read-only (is-recipient-registered (recipient principal))
  (is-some (map-get? registered-recipients { recipient: recipient }))
)

(define-read-only (get-total-deliveries)
  (var-get total-deliveries-completed)
)

(define-read-only (get-total-water-delivered)
  (var-get total-water-delivered)
)

(define-read-only (get-delivery-checkpoint (delivery-id uint) (index uint))
  (map-get? delivery-checkpoint-list { delivery-id: delivery-id, index: index })
)

(define-read-only (get-recipient-info (recipient principal))
  (map-get? registered-recipients { recipient: recipient })
)

;; Public functions

;; Register a new water truck
(define-public (register-truck (license-plate (string-ascii 20)) (capacity-liters uint))
  (let
    (
      (new-truck-id (+ (var-get truck-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> capacity-liters u0) err-invalid-volume)
    
    (map-set trucks
      { truck-id: new-truck-id }
      {
        operator: tx-sender,
        license-plate: license-plate,
        capacity-liters: capacity-liters,
        active: true,
        total-deliveries: u0,
        reputation-score: u100,
        registered-at: stacks-block-height
      }
    )
    (var-set truck-nonce new-truck-id)
    (ok new-truck-id)
  )
)

;; Authorize a truck operator
(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-operators
      { operator: operator }
      { authorized: true, authorized-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Register a water recipient
(define-public (register-recipient (location (string-ascii 100)))
  (begin
    (asserts! (not (is-recipient-registered tx-sender)) err-already-exists)
    (map-set registered-recipients
      { recipient: tx-sender }
      { location: location, total-received: u0, registered-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Create a new delivery manifest
(define-public (create-delivery 
    (truck-id uint)
    (source-location (string-ascii 100))
    (destination-location (string-ascii 100))
    (recipient principal)
    (expected-volume-liters uint)
    (seal-code (string-ascii 64))
  )
  (let
    (
      (new-delivery-id (+ (var-get delivery-nonce) u1))
      (truck-data (unwrap! (map-get? trucks { truck-id: truck-id }) err-not-found))
    )
    (asserts! (is-operator-authorized tx-sender) err-unauthorized)
    (asserts! (get active truck-data) err-invalid-status)
    (asserts! (> expected-volume-liters u0) err-invalid-volume)
    (asserts! (<= expected-volume-liters (get capacity-liters truck-data)) err-invalid-volume)
    (asserts! (is-recipient-registered recipient) err-not-found)
    
    (map-set deliveries
      { delivery-id: new-delivery-id }
      {
        truck-id: truck-id,
        operator: tx-sender,
        source-location: source-location,
        destination-location: destination-location,
        recipient: recipient,
        expected-volume-liters: expected-volume-liters,
        actual-volume-liters: u0,
        seal-code: seal-code,
        status: "pending",
        created-at: stacks-block-height,
        started-at: u0,
        completed-at: u0,
        confirmed-by-recipient: false,
        checkpoint-count: u0,
        quality-rating: u0
      }
    )
    (var-set delivery-nonce new-delivery-id)
    (ok new-delivery-id)
  )
)

;; Start a delivery (loading phase)
(define-public (start-delivery (delivery-id uint))
  (let
    (
      (delivery-data (unwrap! (map-get? deliveries { delivery-id: delivery-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator delivery-data)) err-unauthorized)
    (asserts! (is-eq (get status delivery-data) "pending") err-invalid-status)
    
    (map-set deliveries
      { delivery-id: delivery-id }
      (merge delivery-data { status: "in-transit", started-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Record a checkpoint during delivery
(define-public (record-checkpoint
    (delivery-id uint)
    (checkpoint-type (string-ascii 20))
    (location (string-ascii 100))
    (volume-reading uint)
    (seal-intact bool)
    (notes (string-ascii 200))
  )
  (let
    (
      (delivery-data (unwrap! (map-get? deliveries { delivery-id: delivery-id }) err-not-found))
      (new-checkpoint-id (+ (var-get checkpoint-nonce) u1))
      (current-checkpoint-count (get checkpoint-count delivery-data))
    )
    (asserts! (is-eq tx-sender (get operator delivery-data)) err-unauthorized)
    (asserts! (is-eq (get status delivery-data) "in-transit") err-invalid-status)
    (asserts! seal-intact err-checkpoint-failed)
    
    (map-set checkpoints
      { checkpoint-id: new-checkpoint-id }
      {
        delivery-id: delivery-id,
        checkpoint-type: checkpoint-type,
        location: location,
        volume-reading: volume-reading,
        timestamp: stacks-block-height,
        verified-by: tx-sender,
        seal-intact: seal-intact,
        notes: notes
      }
    )
    
    (map-set delivery-checkpoint-list
      { delivery-id: delivery-id, index: current-checkpoint-count }
      { checkpoint-id: new-checkpoint-id }
    )
    
    (map-set deliveries
      { delivery-id: delivery-id }
      (merge delivery-data { checkpoint-count: (+ current-checkpoint-count u1) })
    )
    
    (var-set checkpoint-nonce new-checkpoint-id)
    (ok new-checkpoint-id)
  )
)

;; Complete delivery (unloading phase)
(define-public (complete-delivery (delivery-id uint) (actual-volume-liters uint) (quality-rating uint))
  (let
    (
      (delivery-data (unwrap! (map-get? deliveries { delivery-id: delivery-id }) err-not-found))
      (truck-data (unwrap! (map-get? trucks { truck-id: (get truck-id delivery-data) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator delivery-data)) err-unauthorized)
    (asserts! (is-eq (get status delivery-data) "in-transit") err-invalid-status)
    (asserts! (> actual-volume-liters u0) err-invalid-volume)
    (asserts! (<= quality-rating u100) err-invalid-checkpoint)
    
    (map-set deliveries
      { delivery-id: delivery-id }
      (merge delivery-data 
        { 
          status: "completed",
          actual-volume-liters: actual-volume-liters,
          completed-at: stacks-block-height,
          quality-rating: quality-rating
        }
      )
    )
    
    (map-set trucks
      { truck-id: (get truck-id delivery-data) }
      (merge truck-data { total-deliveries: (+ (get total-deliveries truck-data) u1) })
    )
    
    (var-set total-deliveries-completed (+ (var-get total-deliveries-completed) u1))
    (ok true)
  )
)

;; Recipient confirms delivery and mints token
(define-public (confirm-delivery (delivery-id uint))
  (let
    (
      (delivery-data (unwrap! (map-get? deliveries { delivery-id: delivery-id }) err-not-found))
      (recipient-data (unwrap! (map-get? registered-recipients { recipient: tx-sender }) err-not-found))
      (new-token-id (+ (var-get token-nonce) u1))
    )
    (asserts! (is-eq tx-sender (get recipient delivery-data)) err-unauthorized)
    (asserts! (is-eq (get status delivery-data) "completed") err-not-completed)
    (asserts! (not (get confirmed-by-recipient delivery-data)) err-already-confirmed)
    
    (map-set deliveries
      { delivery-id: delivery-id }
      (merge delivery-data { confirmed-by-recipient: true })
    )
    
    (map-set delivery-tokens
      { token-id: new-token-id }
      {
        delivery-id: delivery-id,
        recipient: tx-sender,
        volume-delivered: (get actual-volume-liters delivery-data),
        quality-score: (get quality-rating delivery-data),
        issued-at: stacks-block-height,
        verified: true
      }
    )
    
    (map-set registered-recipients
      { recipient: tx-sender }
      (merge recipient-data 
        { total-received: (+ (get total-received recipient-data) (get actual-volume-liters delivery-data)) }
      )
    )
    
    (var-set token-nonce new-token-id)
    (var-set total-water-delivered (+ (var-get total-water-delivered) (get actual-volume-liters delivery-data)))
    (ok new-token-id)
  )
)

;; Update truck status
(define-public (update-truck-status (truck-id uint) (active bool))
  (let
    (
      (truck-data (unwrap! (map-get? trucks { truck-id: truck-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set trucks
      { truck-id: truck-id }
      (merge truck-data { active: active })
    )
    (ok true)
  )
)

;; Deauthorize operator
(define-public (deauthorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-operators
      { operator: operator }
      { authorized: false, authorized-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Update truck operator
(define-public (update-truck-operator (truck-id uint) (new-operator principal))
  (let
    (
      (truck-data (unwrap! (map-get? trucks { truck-id: truck-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-operator-authorized new-operator) err-unauthorized)
    (map-set trucks
      { truck-id: truck-id }
      (merge truck-data { operator: new-operator })
    )
    (ok true)
  )
)

;; Update truck reputation score
(define-public (update-reputation-score (truck-id uint) (new-score uint))
  (let
    (
      (truck-data (unwrap! (map-get? trucks { truck-id: truck-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-score u100) err-invalid-checkpoint)
    (map-set trucks
      { truck-id: truck-id }
      (merge truck-data { reputation-score: new-score })
    )
    (ok true)
  )
)

;; title: water-delivery-tracker
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

