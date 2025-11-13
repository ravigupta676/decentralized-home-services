;; title: home-service-coordinator
;; version: 1.0.0
;; summary: Manages service provider verification, project matching, payment escrow, and quality assurance
;; description: Decentralized home services platform with verified contractors and milestone-based payments

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-params (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-milestone-not-ready (err u107))

;; Provider status
(define-constant status-pending u0)
(define-constant status-verified u1)
(define-constant status-suspended u2)

;; Project status
(define-constant project-open u0)
(define-constant project-assigned u1)
(define-constant project-in-progress u2)
(define-constant project-completed u3)
(define-constant project-disputed u4)
(define-constant project-cancelled u5)

;; Milestone status
(define-constant milestone-pending u0)
(define-constant milestone-completed u1)
(define-constant milestone-approved u2)
(define-constant milestone-rejected u3)

;; data vars
(define-data-var provider-count uint u0)
(define-data-var project-count uint u0)
(define-data-var review-count uint u0)
(define-data-var dispute-count uint u0)

;; data maps

;; Service provider registry
(define-map providers
  principal
  {
    provider-id: uint,
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    insurance-verified: bool,
    specializations: (string-ascii 200),
    verification-status: uint,
    total-projects: uint,
    rating: uint,
    registered-at: uint
  }
)

;; Project registry
(define-map projects
  uint
  {
    project-id: uint,
    homeowner: principal,
    provider: (optional principal),
    title: (string-ascii 100),
    description: (string-ascii 300),
    budget: uint,
    escrow-balance: uint,
    status: uint,
    created-at: uint,
    completed-at: (optional uint)
  }
)

;; Project milestones
(define-map milestones
  { project-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    amount: uint,
    status: uint,
    completed-at: (optional uint),
    approved-at: (optional uint)
  }
)

;; Reviews and ratings
(define-map reviews
  uint
  {
    review-id: uint,
    project-id: uint,
    reviewer: principal,
    provider: principal,
    rating: uint,
    comment: (string-ascii 300),
    created-at: uint
  }
)

;; Dispute records
(define-map disputes
  uint
  {
    dispute-id: uint,
    project-id: uint,
    filed-by: principal,
    reason: (string-ascii 300),
    status: uint,
    resolution: (optional (string-ascii 300)),
    filed-at: uint,
    resolved-at: (optional uint)
  }
)

;; Proposals
(define-map proposals
  { project-id: uint, provider: principal }
  {
    proposed-amount: uint,
    timeline: uint,
    description: (string-ascii 300),
    submitted-at: uint
  }
)

;; Escrow tracking
(define-map escrow
  uint
  {
    project-id: uint,
    total-amount: uint,
    released-amount: uint,
    locked: bool
  }
)

;; public functions

;; Register as service provider
(define-public (register-provider (name (string-ascii 100)) (license-number (string-ascii 50)) (specializations (string-ascii 200)))
  (let
    (
      (provider-id (+ (var-get provider-count) u1))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? providers caller)) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-params)
    (asserts! (> (len license-number) u0) err-invalid-params)
    (map-set providers
      caller
      {
        provider-id: provider-id,
        name: name,
        license-number: license-number,
        insurance-verified: false,
        specializations: specializations,
        verification-status: status-pending,
        total-projects: u0,
        rating: u0,
        registered-at: burn-block-height
      }
    )
    (var-set provider-count provider-id)
    (ok provider-id)
  )
)

;; Verify provider (owner only)
(define-public (verify-provider (provider principal) (insurance-verified bool))
  (let
    (
      (provider-data (unwrap! (map-get? providers provider) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set providers
      provider
      (merge provider-data {
        verification-status: status-verified,
        insurance-verified: insurance-verified
      })
    )
    (ok true)
  )
)

;; Create project
(define-public (create-project (title (string-ascii 100)) (description (string-ascii 300)) (budget uint))
  (let
    (
      (project-id (+ (var-get project-count) u1))
      (caller tx-sender)
    )
    (asserts! (> budget u0) err-invalid-params)
    (asserts! (> (len title) u0) err-invalid-params)
    (map-set projects
      project-id
      {
        project-id: project-id,
        homeowner: caller,
        provider: none,
        title: title,
        description: description,
        budget: budget,
        escrow-balance: u0,
        status: project-open,
        created-at: burn-block-height,
        completed-at: none
      }
    )
    (var-set project-count project-id)
    (ok project-id)
  )
)

;; Submit proposal
(define-public (submit-proposal (project-id uint) (proposed-amount uint) (timeline uint) (description (string-ascii 300)))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (provider-data (unwrap! (map-get? providers tx-sender) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get verification-status provider-data) status-verified) err-unauthorized)
    (asserts! (is-eq (get status project-data) project-open) err-invalid-status)
    (asserts! (> proposed-amount u0) err-invalid-params)
    (map-set proposals
      { project-id: project-id, provider: caller }
      {
        proposed-amount: proposed-amount,
        timeline: timeline,
        description: description,
        submitted-at: burn-block-height
      }
    )
    (ok true)
  )
)

;; Accept proposal and assign project
(define-public (accept-proposal (project-id uint) (provider principal))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (proposal-data (unwrap! (map-get? proposals { project-id: project-id, provider: provider }) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get homeowner project-data)) err-unauthorized)
    (asserts! (is-eq (get status project-data) project-open) err-invalid-status)
    (map-set projects
      project-id
      (merge project-data {
        provider: (some provider),
        status: project-assigned,
        budget: (get proposed-amount proposal-data)
      })
    )
    (ok true)
  )
)

;; Fund escrow
(define-public (fund-escrow (project-id uint) (amount uint))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get homeowner project-data)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-params)
    (map-set projects
      project-id
      (merge project-data { escrow-balance: (+ (get escrow-balance project-data) amount) })
    )
    (map-set escrow
      project-id
      {
        project-id: project-id,
        total-amount: (+ (get escrow-balance project-data) amount),
        released-amount: u0,
        locked: true
      }
    )
    (ok true)
  )
)

;; Create milestone
(define-public (create-milestone (project-id uint) (milestone-id uint) (description (string-ascii 200)) (amount uint))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get homeowner project-data)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-params)
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      {
        description: description,
        amount: amount,
        status: milestone-pending,
        completed-at: none,
        approved-at: none
      }
    )
    (ok true)
  )
)

;; Complete milestone
(define-public (complete-milestone (project-id uint) (milestone-id uint))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (milestone-data (unwrap! (map-get? milestones { project-id: project-id, milestone-id: milestone-id }) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (some caller) (get provider project-data)) err-unauthorized)
    (asserts! (is-eq (get status milestone-data) milestone-pending) err-invalid-status)
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone-data {
        status: milestone-completed,
        completed-at: (some burn-block-height)
      })
    )
    (ok true)
  )
)

;; Approve milestone and release payment
(define-public (approve-milestone (project-id uint) (milestone-id uint))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (milestone-data (unwrap! (map-get? milestones { project-id: project-id, milestone-id: milestone-id }) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get homeowner project-data)) err-unauthorized)
    (asserts! (is-eq (get status milestone-data) milestone-completed) err-invalid-status)
    (asserts! (>= (get escrow-balance project-data) (get amount milestone-data)) err-insufficient-funds)
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone-data {
        status: milestone-approved,
        approved-at: (some burn-block-height)
      })
    )
    (map-set projects
      project-id
      (merge project-data {
        escrow-balance: (- (get escrow-balance project-data) (get amount milestone-data))
      })
    )
    (ok true)
  )
)

;; Complete project
(define-public (complete-project (project-id uint))
  (let
    (
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (caller tx-sender)
      (provider-principal (unwrap! (get provider project-data) err-not-found))
      (provider-data (unwrap! (map-get? providers provider-principal) err-not-found))
    )
    (asserts! (is-eq caller (get homeowner project-data)) err-unauthorized)
    (map-set projects
      project-id
      (merge project-data {
        status: project-completed,
        completed-at: (some burn-block-height)
      })
    )
    (map-set providers
      provider-principal
      (merge provider-data { total-projects: (+ (get total-projects provider-data) u1) })
    )
    (ok true)
  )
)

;; Submit review
(define-public (submit-review (project-id uint) (provider principal) (rating uint) (comment (string-ascii 300)))
  (let
    (
      (review-id (+ (var-get review-count) u1))
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (provider-data (unwrap! (map-get? providers provider) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get homeowner project-data)) err-unauthorized)
    (asserts! (is-eq (get status project-data) project-completed) err-invalid-status)
    (asserts! (<= rating u100) err-invalid-params)
    (map-set reviews
      review-id
      {
        review-id: review-id,
        project-id: project-id,
        reviewer: caller,
        provider: provider,
        rating: rating,
        comment: comment,
        created-at: burn-block-height
      }
    )
    ;; Update provider rating (simplified average)
    (let
      (
        (total-projects (get total-projects provider-data))
        (current-rating (get rating provider-data))
        (new-rating (if (is-eq total-projects u0)
          rating
          (/ (+ (* current-rating total-projects) rating) (+ total-projects u1))
        ))
      )
      (map-set providers
        provider
        (merge provider-data { rating: new-rating })
      )
    )
    (var-set review-count review-id)
    (ok review-id)
  )
)

;; File dispute
(define-public (file-dispute (project-id uint) (reason (string-ascii 300)))
  (let
    (
      (dispute-id (+ (var-get dispute-count) u1))
      (project-data (unwrap! (map-get? projects project-id) err-not-found))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller (get homeowner project-data)) (is-eq (some caller) (get provider project-data))) err-unauthorized)
    (map-set disputes
      dispute-id
      {
        dispute-id: dispute-id,
        project-id: project-id,
        filed-by: caller,
        reason: reason,
        status: u0,
        resolution: none,
        filed-at: burn-block-height,
        resolved-at: none
      }
    )
    (map-set projects
      project-id
      (merge project-data { status: project-disputed })
    )
    (var-set dispute-count dispute-id)
    (ok dispute-id)
  )
)

;; Resolve dispute (owner only)
(define-public (resolve-dispute (dispute-id uint) (resolution (string-ascii 300)))
  (let
    (
      (dispute-data (unwrap! (map-get? disputes dispute-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set disputes
      dispute-id
      (merge dispute-data {
        status: u1,
        resolution: (some resolution),
        resolved-at: (some burn-block-height)
      })
    )
    (ok true)
  )
)

;; read only functions

(define-read-only (get-provider (provider principal))
  (ok (map-get? providers provider))
)

(define-read-only (get-project (project-id uint))
  (ok (map-get? projects project-id))
)

(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (ok (map-get? milestones { project-id: project-id, milestone-id: milestone-id }))
)

(define-read-only (get-proposal (project-id uint) (provider principal))
  (ok (map-get? proposals { project-id: project-id, provider: provider }))
)

(define-read-only (get-review (review-id uint))
  (ok (map-get? reviews review-id))
)

(define-read-only (get-dispute (dispute-id uint))
  (ok (map-get? disputes dispute-id))
)

(define-read-only (get-escrow (project-id uint))
  (ok (map-get? escrow project-id))
)

(define-read-only (get-platform-stats)
  (ok {
    total-providers: (var-get provider-count),
    total-projects: (var-get project-count),
    total-reviews: (var-get review-count),
    total-disputes: (var-get dispute-count)
  })
)

