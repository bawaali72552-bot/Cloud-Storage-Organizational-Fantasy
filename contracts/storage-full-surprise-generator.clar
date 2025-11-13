;; storage-full-surprise-generator
;; Predicts and records the shock factor when storage mysteriously fills up
;; Tracks the journey from "I barely store anything" to "How is 2TB full?!"

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-capacity (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-already-initialized (err u204))
(define-constant err-invalid-surprise (err u205))
(define-constant err-insufficient-space (err u206))

;; Storage thresholds (in bytes)
(define-constant storage-critical u95) ;; 95% full
(define-constant storage-warning u80)  ;; 80% full
(define-constant storage-comfortable u50) ;; 50% full

;; Surprise level constants
(define-constant surprise-extreme u90)
(define-constant surprise-high u70)
(define-constant surprise-moderate u50)
(define-constant surprise-low u30)

;; Data Variables
(define-data-var total-storage-monitored uint u0)
(define-data-var total-surprise-events uint u0)
(define-data-var total-users uint u0)
(define-data-var event-counter uint u0)

;; Data Maps
(define-map user-storage
  { owner: principal }
  {
    total-capacity: uint,
    used-space: uint,
    available-space: uint,
    last-checked: uint,
    initialized: bool,
    file-count: uint,
    surprise-count: uint
  }
)

(define-map surprise-events
  { event-id: uint }
  {
    user: principal,
    storage-used: uint,
    surprise-level: uint,
    timestamp: uint,
    trigger-reason: (string-ascii 100),
    predicted: bool
  }
)

(define-map storage-snapshots
  { user: principal, snapshot-id: uint }
  {
    used-space: uint,
    file-count: uint,
    timestamp: uint,
    growth-rate: uint
  }
)

(define-map file-categories
  { user: principal, category: (string-ascii 50) }
  {
    category-size: uint,
    file-count: uint,
    last-updated: uint
  }
)

(define-map prediction-history
  { prediction-id: uint }
  {
    user: principal,
    predicted-full-date: uint,
    confidence-level: uint,
    actual-full-date: uint,
    accuracy: uint
  }
)

;; Private Functions

(define-private (calculate-usage-percentage (used uint) (total uint))
  (if (> total u0)
    (/ (* used u100) total)
    u0
  )
)

(define-private (calculate-surprise-level (usage-percent uint) (file-count uint))
  (let
    (
      (base-surprise (if (>= usage-percent storage-critical)
        surprise-extreme
        (if (>= usage-percent storage-warning)
          surprise-high
          surprise-moderate
        )
      ))
      (file-multiplier (if (> file-count u1000) u10 u5))
    )
    (if (> (+ base-surprise file-multiplier) u100)
      u100
      (+ base-surprise file-multiplier)
    )
  )
)

(define-private (calculate-growth-rate (old-used uint) (new-used uint) (time-diff uint))
  (if (and (> new-used old-used) (> time-diff u0))
    (/ (- new-used old-used) time-diff)
    u0
  )
)

(define-private (predict-days-until-full (current-used uint) (total-capacity uint) (growth-rate uint))
  (if (and (> growth-rate u0) (> total-capacity current-used))
    (/ (- total-capacity current-used) growth-rate)
    u0
  )
)

;; Public Functions

;; Initialize storage tracking for a user
(define-public (initialize-storage (total-capacity uint))
  (let
    (
      (existing (map-get? user-storage { owner: tx-sender }))
    )
    (asserts! (> total-capacity u0) err-invalid-capacity)
    (asserts! (is-none existing) err-already-initialized)
    
    (map-set user-storage
      { owner: tx-sender }
      {
        total-capacity: total-capacity,
        used-space: u0,
        available-space: total-capacity,
        last-checked: stacks-block-height,
        initialized: true,
        file-count: u0,
        surprise-count: u0
      }
    )
    
    (var-set total-users (+ (var-get total-users) u1))
    (var-set total-storage-monitored (+ (var-get total-storage-monitored) total-capacity))
    
    (ok true)
  )
)

;; Update storage usage
(define-public (update-storage-usage (used-space uint) (file-count uint))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: tx-sender }) err-not-found))
      (total-cap (get total-capacity storage-data))
      (new-available (if (>= total-cap used-space) (- total-cap used-space) u0))
    )
    (asserts! (<= used-space total-cap) err-insufficient-space)
    
    (map-set user-storage
      { owner: tx-sender }
      (merge storage-data {
        used-space: used-space,
        available-space: new-available,
        last-checked: stacks-block-height,
        file-count: file-count
      })
    )
    
    (ok {
      usage-percent: (calculate-usage-percentage used-space total-cap),
      available: new-available
    })
  )
)

;; Record a surprise event when user realizes storage is full
(define-public (record-surprise-event (current-used uint) (surprise-level uint) (reason (string-ascii 100)))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: tx-sender }) err-not-found))
      (event-id (+ (var-get event-counter) u1))
    )
    (asserts! (<= surprise-level u100) err-invalid-surprise)
    
    (map-set surprise-events
      { event-id: event-id }
      {
        user: tx-sender,
        storage-used: current-used,
        surprise-level: surprise-level,
        timestamp: stacks-block-height,
        trigger-reason: reason,
        predicted: false
      }
    )
    
    (map-set user-storage
      { owner: tx-sender }
      (merge storage-data {
        surprise-count: (+ (get surprise-count storage-data) u1)
      })
    )
    
    (var-set event-counter event-id)
    (var-set total-surprise-events (+ (var-get total-surprise-events) u1))
    
    (ok event-id)
  )
)

;; Create a storage snapshot for trend analysis
(define-public (create-snapshot (snapshot-id uint))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: tx-sender }) err-not-found))
      (previous-snapshot (map-get? storage-snapshots { user: tx-sender, snapshot-id: (- snapshot-id u1) }))
    )
    (let
      (
        (growth-rate (match previous-snapshot
          prev-snap
          (calculate-growth-rate 
            (get used-space prev-snap) 
            (get used-space storage-data)
            (- stacks-block-height (get timestamp prev-snap))
          )
          u0
        ))
      )
      (map-set storage-snapshots
        { user: tx-sender, snapshot-id: snapshot-id }
        {
          used-space: (get used-space storage-data),
          file-count: (get file-count storage-data),
          timestamp: stacks-block-height,
          growth-rate: growth-rate
        }
      )
      
      (ok {
        snapshot-id: snapshot-id,
        growth-rate: growth-rate
      })
    )
  )
)

;; Track file category storage
(define-public (update-category-storage (category (string-ascii 50)) (size uint) (count uint))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: tx-sender }) err-not-found))
    )
    (map-set file-categories
      { user: tx-sender, category: category }
      {
        category-size: size,
        file-count: count,
        last-updated: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Generate storage prediction
(define-public (generate-prediction (prediction-id uint) (predicted-full-date uint) (confidence uint))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: tx-sender }) err-not-found))
    )
    (asserts! (<= confidence u100) err-invalid-surprise)
    
    (map-set prediction-history
      { prediction-id: prediction-id }
      {
        user: tx-sender,
        predicted-full-date: predicted-full-date,
        confidence-level: confidence,
        actual-full-date: u0,
        accuracy: u0
      }
    )
    
    (ok prediction-id)
  )
)

;; Read-only Functions

(define-read-only (get-user-storage (user principal))
  (ok (map-get? user-storage { owner: user }))
)

(define-read-only (get-surprise-event (event-id uint))
  (ok (map-get? surprise-events { event-id: event-id }))
)

(define-read-only (get-storage-snapshot (user principal) (snapshot-id uint))
  (ok (map-get? storage-snapshots { user: user, snapshot-id: snapshot-id }))
)

(define-read-only (get-category-storage (user principal) (category (string-ascii 50)))
  (ok (map-get? file-categories { user: user, category: category }))
)

(define-read-only (get-prediction (prediction-id uint))
  (ok (map-get? prediction-history { prediction-id: prediction-id }))
)

(define-read-only (get-storage-stats)
  (ok {
    total-monitored: (var-get total-storage-monitored),
    total-events: (var-get total-surprise-events),
    total-users: (var-get total-users)
  })
)

(define-read-only (calculate-current-usage (user principal))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: user }) err-not-found))
    )
    (ok {
      usage-percent: (calculate-usage-percentage (get used-space storage-data) (get total-capacity storage-data)),
      bytes-used: (get used-space storage-data),
      bytes-available: (get available-space storage-data)
    })
  )
)

(define-read-only (predict-surprise-level (user principal))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: user }) err-not-found))
      (usage-percent (calculate-usage-percentage (get used-space storage-data) (get total-capacity storage-data)))
    )
    (ok {
      surprise-level: (calculate-surprise-level usage-percent (get file-count storage-data)),
      storage-status: (if (>= usage-percent storage-critical)
        "critical"
        (if (>= usage-percent storage-warning)
          "warning"
          "comfortable"
        )
      )
    })
  )
)

(define-read-only (get-total-surprise-events)
  (ok (var-get total-surprise-events))
)

(define-read-only (estimate-time-to-full (user principal) (growth-rate uint))
  (let
    (
      (storage-data (unwrap! (map-get? user-storage { owner: user }) err-not-found))
      (days-remaining (predict-days-until-full 
        (get used-space storage-data)
        (get total-capacity storage-data)
        growth-rate
      ))
    )
    (ok {
      days-until-full: days-remaining,
      will-be-full: (> days-remaining u0)
    })
  )
)

;; title: storage-full-surprise-generator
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

