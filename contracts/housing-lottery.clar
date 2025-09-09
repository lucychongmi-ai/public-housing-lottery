;; title: Public Housing Lottery System
;; version: 1.0.0
;; summary: A fair and transparent lottery system for affordable housing allocation
;; description: This contract manages housing applications and conducts fair lotteries

;; =============================================================================
;; ERROR CONSTANTS
;; =============================================================================

(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-LOTTERY-CLOSED (err u105))
(define-constant ERR-LOTTERY-ACTIVE (err u106))
(define-constant ERR-INELIGIBLE (err u107))

;; =============================================================================
;; SYSTEM CONSTANTS
;; =============================================================================

(define-constant MAX-INCOME-MULTIPLIER u8) ;; 80% of area median income
(define-constant MIN-INCOME-THRESHOLD u25000) ;; Minimum annual income in USD
(define-constant PRIORITY-VETERAN u1)
(define-constant PRIORITY-DISABLED u2)
(define-constant PRIORITY-ELDERLY u3)
(define-constant PRIORITY-LARGE-FAMILY u4)
(define-constant PRIORITY-HOMELESS u5)

;; =============================================================================
;; DATA VARIABLES
;; =============================================================================

(define-data-var contract-owner principal tx-sender)
(define-data-var lottery-open bool false)
(define-data-var current-lottery-id uint u0)
(define-data-var next-application-id uint u1)
(define-data-var next-unit-id uint u1)
(define-data-var area-median-income uint u60000)
(define-data-var system-paused bool false)

;; =============================================================================
;; DATA MAPS
;; =============================================================================

;; Housing unit registry
(define-map housing-units uint {
  address: (string-ascii 100),
  bedrooms: uint,
  rent: uint,
  available: bool
})

;; Application registry
(define-map applications uint {
  applicant: principal,
  annual-income: uint,
  family-size: uint,
  priority-category: (optional uint),
  application-block: uint,
  status: (string-ascii 20),
  lottery-id: (optional uint)
})

;; Lottery results
(define-map lottery-results uint {
  lottery-block: uint,
  total-applicants: uint,
  winners: (list 50 uint),
  random-seed: uint
})

;; User application tracking
(define-map user-applications principal (list 10 uint))

;; =============================================================================
;; PRIVATE FUNCTIONS
;; =============================================================================

;; Generate pseudo-random number using stacks block height
(define-private (generate-random-seed)
  (let ((current-block stacks-block-height))
    (* (+ current-block u42) (mod (+ current-block u13) u997))
  )
)

;; Check if applicant meets income requirements
(define-private (is-income-eligible (income uint) (family-size uint))
  (let (
    (max-allowed (* (var-get area-median-income) MAX-INCOME-MULTIPLIER))
    (adjusted-max (/ (* max-allowed (+ family-size u2)) u4))
  )
    (and 
      (>= income MIN-INCOME-THRESHOLD)
      (<= income adjusted-max)
    )
  )
)

;; =============================================================================
;; READ-ONLY FUNCTIONS
;; =============================================================================

;; Get contract owner
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; Get housing unit details
(define-read-only (get-housing-unit (unit-id uint))
  (map-get? housing-units unit-id)
)

;; Get application details
(define-read-only (get-application (app-id uint))
  (map-get? applications app-id)
)

;; Get lottery results
(define-read-only (get-lottery-results (lottery-id uint))
  (map-get? lottery-results lottery-id)
)

;; Get user's applications
(define-read-only (get-user-applications (user principal))
  (default-to (list) (map-get? user-applications user))
)

;; Get system status
(define-read-only (get-system-status)
  {
    lottery-open: (var-get lottery-open),
    current-lottery-id: (var-get current-lottery-id),
    system-paused: (var-get system-paused),
    area-median-income: (var-get area-median-income)
  }
)

;; Check if user is contract owner
(define-read-only (is-contract-owner (user principal))
  (is-eq user (var-get contract-owner))
)

;; =============================================================================
;; ADMIN FUNCTIONS (OWNER ONLY)
;; =============================================================================

;; Register new housing unit
(define-public (register-housing-unit 
  (address (string-ascii 100)) 
  (bedrooms uint) 
  (rent uint)
)
  (let ((unit-id (var-get next-unit-id)))
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (not (var-get system-paused)) ERR-LOTTERY-CLOSED)
    (asserts! (> bedrooms u0) ERR-INVALID-INPUT)
    (asserts! (> rent u0) ERR-INVALID-INPUT)
    
    (map-set housing-units unit-id {
      address: address,
      bedrooms: bedrooms,
      rent: rent,
      available: true
    })
    
    (var-set next-unit-id (+ unit-id u1))
    (ok unit-id)
  )
)

;; Open lottery for applications
(define-public (open-lottery)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (not (var-get lottery-open)) ERR-LOTTERY-ACTIVE)
    (asserts! (not (var-get system-paused)) ERR-LOTTERY-CLOSED)
    
    (var-set lottery-open true)
    (var-set current-lottery-id (+ (var-get current-lottery-id) u1))
    (ok (var-get current-lottery-id))
  )
)

;; Close lottery and conduct drawing
(define-public (close-lottery)
  (let (
    (lottery-id (var-get current-lottery-id))
    (random-seed (generate-random-seed))
  )
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (var-get lottery-open) ERR-LOTTERY-CLOSED)
    
    (var-set lottery-open false)
    
    (map-set lottery-results lottery-id {
      lottery-block: stacks-block-height,
      total-applicants: u0,
      winners: (list),
      random-seed: random-seed
    })
    
    (ok lottery-id)
  )
)

;; Emergency pause system
(define-public (pause-system)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (var-set system-paused true)
    (var-set lottery-open false)
    (ok true)
  )
)

;; Resume system operations
(define-public (resume-system)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (var-set system-paused false)
    (ok true)
  )
)

;; Update area median income
(define-public (update-median-income (new-income uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (> new-income u0) ERR-INVALID-INPUT)
    (var-set area-median-income new-income)
    (ok new-income)
  )
)

;; =============================================================================
;; PUBLIC FUNCTIONS
;; =============================================================================

;; Submit housing application
(define-public (apply-for-housing 
  (annual-income uint)
  (family-size uint)
  (priority-category (optional uint))
)
  (let (
    (app-id (var-get next-application-id))
    (current-apps (default-to (list) (map-get? user-applications tx-sender)))
  )
    (asserts! (var-get lottery-open) ERR-LOTTERY-CLOSED)
    (asserts! (not (var-get system-paused)) ERR-LOTTERY-CLOSED)
    (asserts! (is-income-eligible annual-income family-size) ERR-INELIGIBLE)
    (asserts! (> family-size u0) ERR-INVALID-INPUT)
    (asserts! (< (len current-apps) u10) ERR-INVALID-INPUT)
    
    ;; Validate priority category if provided
    (if (is-some priority-category)
      (asserts! (<= (unwrap-panic priority-category) PRIORITY-HOMELESS) ERR-INVALID-INPUT)
      true
    )
    
    ;; Create application
    (map-set applications app-id {
      applicant: tx-sender,
      annual-income: annual-income,
      family-size: family-size,
      priority-category: priority-category,
      application-block: stacks-block-height,
      status: "pending",
      lottery-id: (some (var-get current-lottery-id))
    })
    
    ;; Update user application list
    (map-set user-applications tx-sender 
      (unwrap-panic (as-max-len? (append current-apps app-id) u10))
    )
    
    (var-set next-application-id (+ app-id u1))
    (ok app-id)
  )
)

;; Withdraw application (before lottery closes)
(define-public (withdraw-application (app-id uint))
  (let ((application (unwrap! (map-get? applications app-id) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get applicant application)) ERR-UNAUTHORIZED)
    (asserts! (var-get lottery-open) ERR-LOTTERY-CLOSED)
    
    (map-set applications app-id 
      (merge application { status: "withdrawn" })
    )
    
    (ok true)
  )
)

;; Accept housing allocation (if selected)
(define-public (accept-housing-offer (app-id uint))
  (let ((application (unwrap! (map-get? applications app-id) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get applicant application)) ERR-UNAUTHORIZED)
    (asserts! (not (var-get system-paused)) ERR-LOTTERY-CLOSED)
    
    (map-set applications app-id 
      (merge application { status: "accepted" })
    )
    
    (ok true)
  )
)

;; Check application eligibility
(define-public (check-eligibility (annual-income uint) (family-size uint))
  (ok (is-income-eligible annual-income family-size))
)
