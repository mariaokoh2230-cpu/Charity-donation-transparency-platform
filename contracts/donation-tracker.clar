;; title: donation-tracker
;; version: 1.0.0
;; summary: Tracks charitable donations from donors to final beneficiaries
;; description: Records donor contributions, allocates funds to projects, tracks milestones with evidence, and generates impact reports

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-invalid-amount (err u101))
(define-constant err-project-not-found (err u102))
(define-constant err-milestone-not-found (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-donation-not-found (err u107))

;; data vars
(define-data-var donation-id-nonce uint u0)
(define-data-var project-id-nonce uint u0)
(define-data-var milestone-id-nonce uint u0)
(define-data-var total-donations uint u0)
(define-data-var total-projects uint u0)

;; data maps
(define-map donations
  uint
  {
    donor: principal,
    amount: uint,
    project-id: uint,
    timestamp: uint,
    message: (string-ascii 256)
  }
)

(define-map projects
  uint
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    organization: principal,
    funding-goal: uint,
    current-funding: uint,
    created-at: uint,
    status: (string-ascii 20),
    beneficiary-count: uint
  }
)

(define-map milestones
  uint
  {
    project-id: uint,
    description: (string-ascii 300),
    amount-allocated: uint,
    evidence-url: (string-ascii 256),
    completed: bool,
    completed-at: uint,
    verified-by: (optional principal)
  }
)

(define-map donor-stats
  principal
  {
    total-donated: uint,
    donation-count: uint,
    projects-supported: uint
  }
)

(define-map project-milestones
  { project-id: uint, milestone-index: uint }
  uint
)

;; public functions

;; Create a new charitable project
(define-public (create-project 
    (name (string-ascii 100))
    (description (string-ascii 500))
    (funding-goal uint))
  (let
    (
      (new-project-id (+ (var-get project-id-nonce) u1))
    )
    (asserts! (> funding-goal u0) err-invalid-amount)
    (map-set projects new-project-id
      {
        name: name,
        description: description,
        organization: tx-sender,
        funding-goal: funding-goal,
        current-funding: u0,
        created-at: stacks-block-height,
        status: "active",
        beneficiary-count: u0
      }
    )
    (var-set project-id-nonce new-project-id)
    (var-set total-projects (+ (var-get total-projects) u1))
    (ok new-project-id)
  )
)

;; Make a donation to a project
(define-public (donate (project-id uint) (amount uint) (message (string-ascii 256)))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-project-not-found))
      (new-donation-id (+ (var-get donation-id-nonce) u1))
      (donor-data (default-to 
        { total-donated: u0, donation-count: u0, projects-supported: u0 }
        (map-get? donor-stats tx-sender)
      ))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (is-eq (get status project) "active") err-invalid-status)
    
    ;; Record donation
    (map-set donations new-donation-id
      {
        donor: tx-sender,
        amount: amount,
        project-id: project-id,
        timestamp: stacks-block-height,
        message: message
      }
    )
    
    ;; Update project funding
    (map-set projects project-id
      (merge project { current-funding: (+ (get current-funding project) amount) })
    )
    
    ;; Update donor stats
    (map-set donor-stats tx-sender
      {
        total-donated: (+ (get total-donated donor-data) amount),
        donation-count: (+ (get donation-count donor-data) u1),
        projects-supported: (+ (get projects-supported donor-data) u1)
      }
    )
    
    (var-set donation-id-nonce new-donation-id)
    (var-set total-donations (+ (var-get total-donations) amount))
    (ok new-donation-id)
  )
)

;; Create a milestone for a project
(define-public (create-milestone
    (project-id uint)
    (description (string-ascii 300))
    (amount-allocated uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-project-not-found))
      (new-milestone-id (+ (var-get milestone-id-nonce) u1))
    )
    (asserts! (is-eq (get organization project) tx-sender) err-not-authorized)
    (asserts! (> amount-allocated u0) err-invalid-amount)
    (asserts! (<= amount-allocated (get current-funding project)) err-insufficient-funds)
    
    (map-set milestones new-milestone-id
      {
        project-id: project-id,
        description: description,
        amount-allocated: amount-allocated,
        evidence-url: "",
        completed: false,
        completed-at: u0,
        verified-by: none
      }
    )
    
    (var-set milestone-id-nonce new-milestone-id)
    (ok new-milestone-id)
  )
)

;; Complete a milestone with evidence
(define-public (complete-milestone
    (milestone-id uint)
    (evidence-url (string-ascii 256)))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-milestone-not-found))
      (project (unwrap! (map-get? projects (get project-id milestone)) err-project-not-found))
    )
    (asserts! (is-eq (get organization project) tx-sender) err-not-authorized)
    (asserts! (not (get completed milestone)) err-invalid-status)
    
    (map-set milestones milestone-id
      (merge milestone 
        {
          completed: true,
          completed-at: stacks-block-height,
          evidence-url: evidence-url,
          verified-by: (some tx-sender)
        }
      )
    )
    (ok true)
  )
)

;; Update project status
(define-public (update-project-status (project-id uint) (new-status (string-ascii 20)))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-project-not-found))
    )
    (asserts! (is-eq (get organization project) tx-sender) err-not-authorized)
    
    (map-set projects project-id
      (merge project { status: new-status })
    )
    (ok true)
  )
)

;; Update beneficiary count for impact reporting
(define-public (update-beneficiary-count (project-id uint) (count uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-project-not-found))
    )
    (asserts! (is-eq (get organization project) tx-sender) err-not-authorized)
    
    (map-set projects project-id
      (merge project { beneficiary-count: count })
    )
    (ok true)
  )
)

;; read only functions

;; Get donation details
(define-read-only (get-donation (donation-id uint))
  (map-get? donations donation-id)
)

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects project-id)
)

;; Get milestone details
(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones milestone-id)
)

;; Get donor statistics
(define-read-only (get-donor-stats (donor principal))
  (map-get? donor-stats donor)
)

;; Get project funding percentage
(define-read-only (get-funding-percentage (project-id uint))
  (match (map-get? projects project-id)
    project 
      (ok (/ (* (get current-funding project) u100) (get funding-goal project)))
    err-project-not-found
  )
)

;; Get total platform statistics
(define-read-only (get-platform-stats)
  {
    total-donations: (var-get total-donations),
    total-projects: (var-get total-projects),
    donation-count: (var-get donation-id-nonce),
    milestone-count: (var-get milestone-id-nonce)
  }
)

;; Check if project has reached funding goal
(define-read-only (is-fully-funded (project-id uint))
  (match (map-get? projects project-id)
    project
      (ok (>= (get current-funding project) (get funding-goal project)))
    err-project-not-found
  )
)

;; Get project impact ratio (beneficiaries per donation amount)
(define-read-only (get-impact-ratio (project-id uint))
  (match (map-get? projects project-id)
    project
      (if (> (get current-funding project) u0)
        (ok (/ (get beneficiary-count project) (get current-funding project)))
        (ok u0)
      )
    err-project-not-found
  )
)

