;; Care Scheduling Contract
;; Coordinates childcare scheduling among cooperative members with fair workload distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-provider-not-found (err u101))
(define-constant err-session-not-found (err u102))
(define-constant err-invalid-hours (err u103))
(define-constant err-session-conflict (err u104))
(define-constant err-already-registered (err u105))
(define-constant err-insufficient-qualification (err u106))
(define-constant err-session-already-completed (err u107))
(define-constant err-invalid-status (err u108))

;; Data Variables
(define-data-var next-provider-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var total-providers uint u0)

;; Data Maps

;; Provider information
(define-map providers
  principal
  {
    provider-id: uint,
    name: (string-ascii 50),
    qualification-level: uint,
    hours-provided: uint,
    hours-received: uint,
    active: bool,
    emergency-available: bool,
    registered-at: uint
  }
)

;; Care sessions
(define-map care-sessions
  uint
  {
    session-id: uint,
    provider: principal,
    recipient: principal,
    scheduled-date: uint,
    duration-hours: uint,
    session-type: (string-ascii 20),
    status: (string-ascii 20),
    created-at: uint,
    completed-at: (optional uint)
  }
)

;; Provider qualifications tracking
(define-map provider-qualifications
  principal
  {
    first-aid-certified: bool,
    cpr-certified: bool,
    background-check: bool,
    experience-years: uint,
    special-needs-training: bool
  }
)

;; Emergency care availability by date
(define-map emergency-availability
  { provider: principal, date: uint }
  { available: bool, max-hours: uint }
)

;; Session scheduling conflicts tracker
(define-map provider-schedule
  { provider: principal, date: uint }
  { hours-scheduled: uint, sessions: (list 10 uint) }
)

;; Read-only functions

(define-read-only (get-provider (account principal))
  (map-get? providers account)
)

(define-read-only (get-session (session-id uint))
  (map-get? care-sessions session-id)
)

(define-read-only (get-provider-qualifications (provider principal))
  (map-get? provider-qualifications provider)
)

(define-read-only (get-provider-hours-balance (provider principal))
  (match (map-get? providers provider)
    provider-data
      (ok {
        provided: (get hours-provided provider-data),
        received: (get hours-received provider-data),
        balance: (- (get hours-provided provider-data) (get hours-received provider-data))
      })
    err-provider-not-found
  )
)

(define-read-only (get-emergency-availability (provider principal) (date uint))
  (map-get? emergency-availability { provider: provider, date: date })
)

(define-read-only (get-provider-schedule (provider principal) (date uint))
  (map-get? provider-schedule { provider: provider, date: date })
)

(define-read-only (get-total-providers)
  (ok (var-get total-providers))
)

(define-read-only (is-provider-qualified (provider principal) (min-level uint))
  (match (map-get? providers provider)
    provider-data
      (ok (>= (get qualification-level provider-data) min-level))
    err-provider-not-found
  )
)

;; Public functions

;; Register as a care provider
(define-public (register-provider 
  (name (string-ascii 50))
  (qualification-level uint)
  (emergency-available bool)
)
  (let
    (
      (provider-id (var-get next-provider-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? providers caller)) err-already-registered)
    
    (map-set providers caller {
      provider-id: provider-id,
      name: name,
      qualification-level: qualification-level,
      hours-provided: u0,
      hours-received: u0,
      active: true,
      emergency-available: emergency-available,
      registered-at: stacks-block-height
    })
    
    (var-set next-provider-id (+ provider-id u1))
    (var-set total-providers (+ (var-get total-providers) u1))
    
    (ok provider-id)
  )
)

;; Update provider qualifications
(define-public (update-qualifications
  (first-aid bool)
  (cpr bool)
  (background-check bool)
  (experience-years uint)
  (special-needs bool)
)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? providers caller)) err-provider-not-found)
    
    (map-set provider-qualifications caller {
      first-aid-certified: first-aid,
      cpr-certified: cpr,
      background-check: background-check,
      experience-years: experience-years,
      special-needs-training: special-needs
    })
    
    (ok true)
  )
)

;; Schedule a care session
(define-public (schedule-session
  (provider principal)
  (recipient principal)
  (scheduled-date uint)
  (duration-hours uint)
  (session-type (string-ascii 20))
)
  (let
    (
      (session-id (var-get next-session-id))
      (caller tx-sender)
    )
    (asserts! (> duration-hours u0) err-invalid-hours)
    (asserts! (is-some (map-get? providers provider)) err-provider-not-found)
    (asserts! (is-some (map-get? providers recipient)) err-provider-not-found)
    
    ;; Create the session
    (map-set care-sessions session-id {
      session-id: session-id,
      provider: provider,
      recipient: recipient,
      scheduled-date: scheduled-date,
      duration-hours: duration-hours,
      session-type: session-type,
      status: "scheduled",
      created-at: stacks-block-height,
      completed-at: none
    })
    
    ;; Update provider schedule
    (match (map-get? provider-schedule { provider: provider, date: scheduled-date })
      existing-schedule
        (map-set provider-schedule 
          { provider: provider, date: scheduled-date }
          {
            hours-scheduled: (+ (get hours-scheduled existing-schedule) duration-hours),
            sessions: (unwrap-panic (as-max-len? 
              (append (get sessions existing-schedule) session-id) 
              u10))
          }
        )
      (map-set provider-schedule 
        { provider: provider, date: scheduled-date }
        {
          hours-scheduled: duration-hours,
          sessions: (list session-id)
        }
      )
    )
    
    (var-set next-session-id (+ session-id u1))
    (ok session-id)
  )
)

;; Complete a care session and update hours
(define-public (complete-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? care-sessions session-id) err-session-not-found))
      (provider-account (get provider session))
      (recipient-account (get recipient session))
      (hours (get duration-hours session))
    )
    (asserts! (is-eq (get status session) "scheduled") err-session-already-completed)
    
    ;; Update session status
    (map-set care-sessions session-id
      (merge session {
        status: "completed",
        completed-at: (some stacks-block-height)
      })
    )
    
    ;; Update provider hours
    (match (map-get? providers provider-account)
      provider-data
        (map-set providers provider-account
          (merge provider-data {
            hours-provided: (+ (get hours-provided provider-data) hours)
          })
        )
      false
    )
    
    ;; Update recipient hours
    (match (map-get? providers recipient-account)
      recipient-data
        (map-set providers recipient-account
          (merge recipient-data {
            hours-received: (+ (get hours-received recipient-data) hours)
          })
        )
      false
    )
    
    (ok true)
  )
)

;; Cancel a care session
(define-public (cancel-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? care-sessions session-id) err-session-not-found))
      (caller tx-sender)
    )
    (asserts! 
      (or 
        (is-eq caller (get provider session))
        (is-eq caller (get recipient session))
      )
      err-not-authorized
    )
    (asserts! (is-eq (get status session) "scheduled") err-invalid-status)
    
    (map-set care-sessions session-id
      (merge session { status: "cancelled" })
    )
    
    (ok true)
  )
)

;; Set emergency availability
(define-public (set-emergency-availability
  (date uint)
  (available bool)
  (max-hours uint)
)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? providers caller)) err-provider-not-found)
    
    (map-set emergency-availability
      { provider: caller, date: date }
      { available: available, max-hours: max-hours }
    )
    
    (ok true)
  )
)

;; Update provider active status
(define-public (update-active-status (active bool))
  (let
    (
      (caller tx-sender)
      (provider-data (unwrap! (map-get? providers caller) err-provider-not-found))
    )
    (map-set providers caller
      (merge provider-data { active: active })
    )
    (ok true)
  )
)

;; title: care-scheduling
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

