;; Child Development Contract
;; Tracks child development progress and coordinates educational activities within the cooperative

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u200))
(define-constant err-child-not-found (err u201))
(define-constant err-milestone-not-found (err u202))
(define-constant err-activity-not-found (err u203))
(define-constant err-resource-not-found (err u204))
(define-constant err-already-registered (err u205))
(define-constant err-invalid-age (err u206))
(define-constant err-parent-not-found (err u207))
(define-constant err-duplicate-milestone (err u208))

;; Data Variables
(define-data-var next-child-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var next-activity-id uint u1)
(define-data-var next-resource-id uint u1)
(define-data-var total-children uint u0)

;; Data Maps

;; Child profile information
(define-map children
  uint
  {
    child-id: uint,
    parent: principal,
    name: (string-ascii 50),
    birth-date: uint,
    age-months: uint,
    special-needs: bool,
    registered-at: uint,
    active: bool
  }
)

;; Parent to children mapping
(define-map parent-children
  principal
  { child-ids: (list 10 uint) }
)

;; Developmental milestones
(define-map milestones
  uint
  {
    milestone-id: uint,
    child-id: uint,
    category: (string-ascii 30),
    description: (string-ascii 100),
    achieved: bool,
    achieved-at: (optional uint),
    expected-age-months: uint,
    notes: (string-ascii 200),
    recorded-by: principal,
    recorded-at: uint
  }
)

;; Educational activities
(define-map activities
  uint
  {
    activity-id: uint,
    title: (string-ascii 50),
    description: (string-ascii 150),
    age-range-min: uint,
    age-range-max: uint,
    category: (string-ascii 30),
    created-by: principal,
    created-at: uint,
    participant-count: uint
  }
)

;; Child activity participation
(define-map child-activities
  { child-id: uint, activity-id: uint }
  {
    participated-at: uint,
    notes: (string-ascii 150),
    rating: uint
  }
)

;; Learning resources
(define-map resources
  uint
  {
    resource-id: uint,
    title: (string-ascii 50),
    resource-type: (string-ascii 30),
    description: (string-ascii 150),
    age-appropriate-min: uint,
    age-appropriate-max: uint,
    available: bool,
    owner: principal,
    created-at: uint
  }
)

;; Parent education programs
(define-map parent-education
  principal
  {
    programs-completed: (list 20 uint),
    total-hours: uint,
    specializations: (list 5 (string-ascii 30)),
    last-updated: uint
  }
)

;; Support service connections
(define-map support-services
  uint
  {
    child-id: uint,
    service-type: (string-ascii 50),
    provider: (string-ascii 100),
    start-date: uint,
    active: bool,
    notes: (string-ascii 200)
  }
)

;; Read-only functions

(define-read-only (get-child (child-id uint))
  (map-get? children child-id)
)

(define-read-only (get-parent-children (parent principal))
  (map-get? parent-children parent)
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones milestone-id)
)

(define-read-only (get-activity (activity-id uint))
  (map-get? activities activity-id)
)

(define-read-only (get-resource (resource-id uint))
  (map-get? resources resource-id)
)

(define-read-only (get-child-activity (child-id uint) (activity-id uint))
  (map-get? child-activities { child-id: child-id, activity-id: activity-id })
)

(define-read-only (get-parent-education (parent principal))
  (map-get? parent-education parent)
)

(define-read-only (get-support-service (child-id uint))
  (map-get? support-services child-id)
)

(define-read-only (get-total-children)
  (ok (var-get total-children))
)

;; Public functions

;; Register a child in the cooperative
(define-public (register-child
  (name (string-ascii 50))
  (birth-date uint)
  (age-months uint)
  (special-needs bool)
)
  (let
    (
      (child-id (var-get next-child-id))
      (parent tx-sender)
    )
    (asserts! (> age-months u0) err-invalid-age)
    
    ;; Create child record
    (map-set children child-id {
      child-id: child-id,
      parent: parent,
      name: name,
      birth-date: birth-date,
      age-months: age-months,
      special-needs: special-needs,
      registered-at: stacks-block-height,
      active: true
    })
    
    ;; Update parent's children list
    (match (map-get? parent-children parent)
      existing
        (map-set parent-children parent {
          child-ids: (unwrap-panic (as-max-len? 
            (append (get child-ids existing) child-id) 
            u10))
        })
      (map-set parent-children parent {
        child-ids: (list child-id)
      })
    )
    
    (var-set next-child-id (+ child-id u1))
    (var-set total-children (+ (var-get total-children) u1))
    
    (ok child-id)
  )
)

;; Record a developmental milestone
(define-public (record-milestone
  (child-id uint)
  (category (string-ascii 30))
  (description (string-ascii 100))
  (achieved bool)
  (expected-age-months uint)
  (notes (string-ascii 200))
)
  (let
    (
      (milestone-id (var-get next-milestone-id))
      (caller tx-sender)
      (child-data (unwrap! (map-get? children child-id) err-child-not-found))
    )
    (asserts! (is-eq caller (get parent child-data)) err-not-authorized)
    
    (map-set milestones milestone-id {
      milestone-id: milestone-id,
      child-id: child-id,
      category: category,
      description: description,
      achieved: achieved,
      achieved-at: (if achieved (some stacks-block-height) none),
      expected-age-months: expected-age-months,
      notes: notes,
      recorded-by: caller,
      recorded-at: stacks-block-height
    })
    
    (var-set next-milestone-id (+ milestone-id u1))
    (ok milestone-id)
  )
)

;; Update milestone achievement
(define-public (update-milestone-achievement
  (milestone-id uint)
  (achieved bool)
)
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-milestone-not-found))
      (child-data (unwrap! (map-get? children (get child-id milestone)) err-child-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get parent child-data)) err-not-authorized)
    
    (map-set milestones milestone-id
      (merge milestone {
        achieved: achieved,
        achieved-at: (if achieved (some stacks-block-height) none)
      })
    )
    
    (ok true)
  )
)

;; Create an educational activity
(define-public (create-activity
  (title (string-ascii 50))
  (description (string-ascii 150))
  (age-range-min uint)
  (age-range-max uint)
  (category (string-ascii 30))
)
  (let
    (
      (activity-id (var-get next-activity-id))
      (caller tx-sender)
    )
    (map-set activities activity-id {
      activity-id: activity-id,
      title: title,
      description: description,
      age-range-min: age-range-min,
      age-range-max: age-range-max,
      category: category,
      created-by: caller,
      created-at: stacks-block-height,
      participant-count: u0
    })
    
    (var-set next-activity-id (+ activity-id u1))
    (ok activity-id)
  )
)

;; Record child participation in activity
(define-public (record-activity-participation
  (child-id uint)
  (activity-id uint)
  (notes (string-ascii 150))
  (rating uint)
)
  (let
    (
      (caller tx-sender)
      (child-data (unwrap! (map-get? children child-id) err-child-not-found))
      (activity-data (unwrap! (map-get? activities activity-id) err-activity-not-found))
    )
    (asserts! (is-eq caller (get parent child-data)) err-not-authorized)
    
    (map-set child-activities 
      { child-id: child-id, activity-id: activity-id }
      {
        participated-at: stacks-block-height,
        notes: notes,
        rating: rating
      }
    )
    
    ;; Increment participant count
    (map-set activities activity-id
      (merge activity-data {
        participant-count: (+ (get participant-count activity-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Add a learning resource
(define-public (add-resource
  (title (string-ascii 50))
  (resource-type (string-ascii 30))
  (description (string-ascii 150))
  (age-appropriate-min uint)
  (age-appropriate-max uint)
)
  (let
    (
      (resource-id (var-get next-resource-id))
      (caller tx-sender)
    )
    (map-set resources resource-id {
      resource-id: resource-id,
      title: title,
      resource-type: resource-type,
      description: description,
      age-appropriate-min: age-appropriate-min,
      age-appropriate-max: age-appropriate-max,
      available: true,
      owner: caller,
      created-at: stacks-block-height
    })
    
    (var-set next-resource-id (+ resource-id u1))
    (ok resource-id)
  )
)

;; Update resource availability
(define-public (update-resource-availability
  (resource-id uint)
  (available bool)
)
  (let
    (
      (resource (unwrap! (map-get? resources resource-id) err-resource-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get owner resource)) err-not-authorized)
    
    (map-set resources resource-id
      (merge resource { available: available })
    )
    
    (ok true)
  )
)

;; Record parent education completion
(define-public (record-parent-education
  (program-id uint)
  (hours uint)
  (specialization (string-ascii 30))
)
  (let
    (
      (caller tx-sender)
    )
    (match (map-get? parent-education caller)
      existing
        (map-set parent-education caller {
          programs-completed: (unwrap-panic (as-max-len? 
            (append (get programs-completed existing) program-id) 
            u20)),
          total-hours: (+ (get total-hours existing) hours),
          specializations: (unwrap-panic (as-max-len? 
            (append (get specializations existing) specialization) 
            u5)),
          last-updated: stacks-block-height
        })
      (map-set parent-education caller {
        programs-completed: (list program-id),
        total-hours: hours,
        specializations: (list specialization),
        last-updated: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Connect child to support services
(define-public (add-support-service
  (child-id uint)
  (service-type (string-ascii 50))
  (provider (string-ascii 100))
  (start-date uint)
  (notes (string-ascii 200))
)
  (let
    (
      (caller tx-sender)
      (child-data (unwrap! (map-get? children child-id) err-child-not-found))
    )
    (asserts! (is-eq caller (get parent child-data)) err-not-authorized)
    
    (map-set support-services child-id {
      child-id: child-id,
      service-type: service-type,
      provider: provider,
      start-date: start-date,
      active: true,
      notes: notes
    })
    
    (ok true)
  )
)

;; Update child age
(define-public (update-child-age (child-id uint) (age-months uint))
  (let
    (
      (caller tx-sender)
      (child-data (unwrap! (map-get? children child-id) err-child-not-found))
    )
    (asserts! (is-eq caller (get parent child-data)) err-not-authorized)
    (asserts! (> age-months u0) err-invalid-age)
    
    (map-set children child-id
      (merge child-data { age-months: age-months })
    )
    
    (ok true)
  )
)

;; title: child-development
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

