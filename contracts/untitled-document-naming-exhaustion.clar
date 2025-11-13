;; untitled-document-naming-exhaustion
;; Tracks the progressive decay of human creativity in file naming conventions
;; Documents the journey from "Quarterly Report Q4 2024" to "asdfasdf"

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-score (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-name (err u105))

;; Creativity score thresholds
(define-constant creativity-excellent u90)
(define-constant creativity-good u70)
(define-constant creativity-mediocre u50)
(define-constant creativity-poor u30)
(define-constant creativity-exhausted u10)

;; Data Variables
(define-data-var document-counter uint u0)
(define-data-var total-creativity-score uint u0)
(define-data-var total-documents uint u0)

;; Data Maps
(define-map documents
  { document-id: uint }
  {
    owner: principal,
    original-name: (string-ascii 256),
    current-name: (string-ascii 256),
    creativity-score: uint,
    decay-count: uint,
    created-at: uint,
    last-updated: uint,
    category: (string-ascii 50)
  }
)

(define-map user-documents
  { owner: principal }
  {
    total-documents: uint,
    average-creativity: uint,
    total-decay-events: uint,
    last-document-id: uint
  }
)

(define-map naming-patterns
  { pattern-id: uint }
  {
    pattern-name: (string-ascii 100),
    occurrence-count: uint,
    average-creativity: uint
  }
)

(define-map document-history
  { document-id: uint, version: uint }
  {
    name: (string-ascii 256),
    creativity-score: uint,
    timestamp: uint,
    change-reason: (string-ascii 100)
  }
)

;; Private Functions
(define-private (calculate-creativity-level (score uint))
  (if (>= score creativity-excellent)
    "excellent"
    (if (>= score creativity-good)
      "good"
      (if (>= score creativity-mediocre)
        "mediocre"
        (if (>= score creativity-poor)
          "poor"
          "exhausted"
        )
      )
    )
  )
)

(define-private (calculate-decay-severity (old-score uint) (new-score uint))
  (if (>= old-score new-score)
    (- old-score new-score)
    u0
  )
)

(define-private (update-user-stats (owner principal) (creativity uint))
  (let
    (
      (user-data (default-to 
        { total-documents: u0, average-creativity: u0, total-decay-events: u0, last-document-id: u0 }
        (map-get? user-documents { owner: owner })
      ))
      (new-total (+ (get total-documents user-data) u1))
      (current-avg (get average-creativity user-data))
      (new-avg (/ (+ (* current-avg (get total-documents user-data)) creativity) new-total))
    )
    (map-set user-documents
      { owner: owner }
      {
        total-documents: new-total,
        average-creativity: new-avg,
        total-decay-events: (get total-decay-events user-data),
        last-document-id: (var-get document-counter)
      }
    )
  )
)

;; Public Functions

;; Register a new document with initial creativity score
(define-public (register-document (name (string-ascii 256)) (creativity uint) (category (string-ascii 50)))
  (let
    (
      (document-id (+ (var-get document-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (<= creativity u100) err-invalid-score)
    (asserts! (> (len name) u0) err-invalid-name)
    
    (map-set documents
      { document-id: document-id }
      {
        owner: tx-sender,
        original-name: name,
        current-name: name,
        creativity-score: creativity,
        decay-count: u0,
        created-at: current-block,
        last-updated: current-block,
        category: category
      }
    )
    
    (map-set document-history
      { document-id: document-id, version: u0 }
      {
        name: name,
        creativity-score: creativity,
        timestamp: current-block,
        change-reason: "initial"
      }
    )
    
    (var-set document-counter document-id)
    (var-set total-documents (+ (var-get total-documents) u1))
    (var-set total-creativity-score (+ (var-get total-creativity-score) creativity))
    (update-user-stats tx-sender creativity)
    
    (ok document-id)
  )
)

;; Update document name tracking creativity decay
(define-public (update-document-name (document-id uint) (new-name (string-ascii 256)) (new-creativity uint) (reason (string-ascii 100)))
  (let
    (
      (document (unwrap! (map-get? documents { document-id: document-id }) err-not-found))
      (old-creativity (get creativity-score document))
      (decay-amount (calculate-decay-severity old-creativity new-creativity))
      (new-decay-count (+ (get decay-count document) u1))
    )
    (asserts! (is-eq tx-sender (get owner document)) err-unauthorized)
    (asserts! (<= new-creativity u100) err-invalid-score)
    (asserts! (> (len new-name) u0) err-invalid-name)
    
    (map-set documents
      { document-id: document-id }
      (merge document {
        current-name: new-name,
        creativity-score: new-creativity,
        decay-count: new-decay-count,
        last-updated: stacks-block-height
      })
    )
    
    (map-set document-history
      { document-id: document-id, version: new-decay-count }
      {
        name: new-name,
        creativity-score: new-creativity,
        timestamp: stacks-block-height,
        change-reason: reason
      }
    )
    
    ;; Update user decay events if creativity decreased
    (if (> decay-amount u0)
      (let
        (
          (user-data (unwrap! (map-get? user-documents { owner: tx-sender }) err-not-found))
        )
        (map-set user-documents
          { owner: tx-sender }
          (merge user-data {
            total-decay-events: (+ (get total-decay-events user-data) u1)
          })
        )
      )
      true
    )
    
    (ok { decay-amount: decay-amount, new-score: new-creativity })
  )
)

;; Record a naming pattern observation
(define-public (record-naming-pattern (pattern-id uint) (pattern-name (string-ascii 100)) (creativity uint))
  (let
    (
      (existing-pattern (map-get? naming-patterns { pattern-id: pattern-id }))
    )
    (asserts! (<= creativity u100) err-invalid-score)
    
    (match existing-pattern
      pattern
      (let
        (
          (current-count (get occurrence-count pattern))
          (current-avg (get average-creativity pattern))
          (new-count (+ current-count u1))
          (new-avg (/ (+ (* current-avg current-count) creativity) new-count))
        )
        (map-set naming-patterns
          { pattern-id: pattern-id }
          {
            pattern-name: pattern-name,
            occurrence-count: new-count,
            average-creativity: new-avg
          }
        )
      )
      (map-set naming-patterns
        { pattern-id: pattern-id }
        {
          pattern-name: pattern-name,
          occurrence-count: u1,
          average-creativity: creativity
        }
      )
    )
    
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-document (document-id uint))
  (ok (map-get? documents { document-id: document-id }))
)

(define-read-only (get-document-history (document-id uint) (version uint))
  (ok (map-get? document-history { document-id: document-id, version: version }))
)

(define-read-only (get-user-stats (owner principal))
  (ok (map-get? user-documents { owner: owner }))
)

(define-read-only (get-naming-pattern (pattern-id uint))
  (ok (map-get? naming-patterns { pattern-id: pattern-id }))
)

(define-read-only (get-total-documents)
  (ok (var-get total-documents))
)

(define-read-only (get-average-creativity)
  (let
    (
      (total-docs (var-get total-documents))
    )
    (if (> total-docs u0)
      (ok (/ (var-get total-creativity-score) total-docs))
      (ok u0)
    )
  )
)

(define-read-only (get-creativity-level (score uint))
  (ok (calculate-creativity-level score))
)

(define-read-only (get-document-owner (document-id uint))
  (ok (get owner (unwrap! (map-get? documents { document-id: document-id }) err-not-found)))
)

(define-read-only (calculate-user-entropy (owner principal))
  (let
    (
      (user-data (unwrap! (map-get? user-documents { owner: owner }) err-not-found))
      (avg-creativity (get average-creativity user-data))
      (decay-events (get total-decay-events user-data))
    )
    (ok {
      entropy-score: (if (> avg-creativity u0) (/ (* decay-events u100) avg-creativity) u0),
      level: (calculate-creativity-level avg-creativity)
    })
  )
)

;; title: untitled-document-naming-exhaustion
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

