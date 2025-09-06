
;; title: installation-manager
;; version: 1.0.0
;; summary: Renewable energy installation coordination and management
;; description: Manages installation sites, certified installers, and project progress tracking

;; constants
(define-constant contract-owner tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_SITE_NOT_FOUND (err u201))
(define-constant ERR_INSTALLER_NOT_FOUND (err u202))
(define-constant ERR_PROJECT_NOT_FOUND (err u203))
(define-constant ERR_INVALID_STATUS (err u204))
(define-constant ERR_ALREADY_ASSIGNED (err u205))
(define-constant ERR_INVALID_MILESTONE (err u206))
(define-constant ERR_PROJECT_COMPLETED (err u207))

;; installation status constants
(define-constant STATUS_SITE_REGISTERED u1)
(define-constant STATUS_INSTALLER_ASSIGNED u2)
(define-constant STATUS_MATERIALS_DELIVERED u3)
(define-constant STATUS_INSTALLATION_STARTED u4)
(define-constant STATUS_INSTALLATION_COMPLETED u5)
(define-constant STATUS_INSPECTED u6)
(define-constant STATUS_COMMISSIONED u7)

;; project types
(define-constant PROJECT_SOLAR_RESIDENTIAL u1)
(define-constant PROJECT_SOLAR_COMMERCIAL u2)
(define-constant PROJECT_WIND_TURBINE u3)
(define-constant PROJECT_BATTERY_STORAGE u4)
(define-constant PROJECT_HYBRID_SYSTEM u5)

;; data vars
(define-data-var site-counter uint u0)
(define-data-var installer-counter uint u0)
(define-data-var project-counter uint u0)

;; data maps

;; Installation sites registry
(define-map sites
  { site-id: uint }
  {
    owner: principal,
    site-name: (string-ascii 64),
    location: (string-ascii 128),
    coordinates: (string-ascii 32), ;; lat,lng format
    project-type: uint,
    capacity-kw: uint,
    grid-connected: bool,
    permits-approved: bool,
    registered-at: uint,
    status: uint
  }
)

;; Certified installers registry
(define-map installers
  { installer-id: uint }
  {
    address: principal,
    company-name: (string-ascii 64),
    certification-level: (string-ascii 32),
    specializations: (list 5 uint), ;; Project types they can handle
    license-number: (string-ascii 32),
    insurance-amount: uint,
    reputation-score: uint,
    total-projects: uint,
    completed-projects: uint,
    is-available: bool,
    registered-at: uint
  }
)

;; Installation projects tracking
(define-map projects
  { project-id: uint }
  {
    site-id: uint,
    installer-id: uint,
    project-manager: principal,
    start-date: uint,
    estimated-completion: uint,
    actual-completion: (optional uint),
    budget: uint, ;; in micro-STX
    current-milestone: uint,
    progress-percentage: uint,
    status: uint,
    quality-score: uint,
    safety-incidents: uint
  }
)

;; Project milestones tracking
(define-map milestones
  { project-id: uint, milestone-id: uint }
  {
    name: (string-ascii 64),
    description: (string-ascii 256),
    target-date: uint,
    completed-date: (optional uint),
    completed-by: (optional principal),
    verification-required: bool,
    verified: bool,
    notes: (optional (string-ascii 512))
  }
)

;; Progress reports
(define-map progress-reports
  { project-id: uint, report-id: uint }
  {
    reporter: principal,
    report-date: uint,
    progress-update: (string-ascii 512),
    issues: (optional (string-ascii 512)),
    photos: (optional (buff 32)), ;; Photo hash
    next-milestone: uint,
    estimated-completion: uint
  }
)

;; Track report counts per project
(define-map project-report-count
  { project-id: uint }
  { count: uint }
)

;; Quality inspections
(define-map inspections
  { project-id: uint }
  {
    inspector: principal,
    inspection-date: uint,
    passed: bool,
    score: uint, ;; 1-100 scale
    findings: (string-ascii 512),
    corrective-actions: (optional (string-ascii 512)),
    reinspection-required: bool
  }
)

;; public functions

;; Register a new installation site
(define-public (register-site
  (site-name (string-ascii 64))
  (location (string-ascii 128))
  (coordinates (string-ascii 32))
  (project-type uint)
  (capacity-kw uint)
  (grid-connected bool)
  (permits-approved bool)
  )
  (let 
    (
      (new-site-id (+ (var-get site-counter) u1))
    )
    (asserts! (> (len site-name) u0) (err u208))
    (asserts! (> (len location) u0) (err u209))
    (asserts! (<= project-type PROJECT_HYBRID_SYSTEM) (err u210))
    (asserts! (> capacity-kw u0) (err u211))
    (map-set sites
      { site-id: new-site-id }
      {
        owner: tx-sender,
        site-name: site-name,
        location: location,
        coordinates: coordinates,
        project-type: project-type,
        capacity-kw: capacity-kw,
        grid-connected: grid-connected,
        permits-approved: permits-approved,
        registered-at: burn-block-height,
        status: STATUS_SITE_REGISTERED
      }
    )
    (var-set site-counter new-site-id)
    (print { event: "site-registered", site-id: new-site-id, owner: tx-sender })
    (ok new-site-id)
  )
)

;; Register a certified installer
(define-public (register-installer
  (company-name (string-ascii 64))
  (certification-level (string-ascii 32))
  (specializations (list 5 uint))
  (license-number (string-ascii 32))
  (insurance-amount uint)
  )
  (let 
    (
      (new-installer-id (+ (var-get installer-counter) u1))
    )
    (asserts! (> (len company-name) u0) (err u212))
    (asserts! (> (len license-number) u0) (err u213))
    (asserts! (> insurance-amount u0) (err u214))
    (map-set installers
      { installer-id: new-installer-id }
      {
        address: tx-sender,
        company-name: company-name,
        certification-level: certification-level,
        specializations: specializations,
        license-number: license-number,
        insurance-amount: insurance-amount,
        reputation-score: u100, ;; Start with neutral score
        total-projects: u0,
        completed-projects: u0,
        is-available: true,
        registered-at: burn-block-height
      }
    )
    (var-set installer-counter new-installer-id)
    (print { event: "installer-registered", installer-id: new-installer-id, company: company-name })
    (ok new-installer-id)
  )
)

;; Create a new installation project
(define-public (create-project
  (site-id uint)
  (installer-id uint)
  (estimated-completion uint)
  (budget uint)
  )
  (let 
    (
      (site (map-get? sites { site-id: site-id }))
      (installer (map-get? installers { installer-id: installer-id }))
      (new-project-id (+ (var-get project-counter) u1))
    )
    (asserts! (is-some site) ERR_SITE_NOT_FOUND)
    (asserts! (is-some installer) ERR_INSTALLER_NOT_FOUND)
    (asserts! (is-eq tx-sender (get owner (unwrap-panic site))) ERR_NOT_AUTHORIZED)
    (asserts! (get is-available (unwrap-panic installer)) (err u215))
    (asserts! (> budget u0) (err u216))
    (map-set projects
      { project-id: new-project-id }
      {
        site-id: site-id,
        installer-id: installer-id,
        project-manager: tx-sender,
        start-date: burn-block-height,
        estimated-completion: estimated-completion,
        actual-completion: none,
        budget: budget,
        current-milestone: u1,
        progress-percentage: u0,
        status: STATUS_INSTALLER_ASSIGNED,
        quality-score: u0,
        safety-incidents: u0
      }
    )
    (map-set project-report-count { project-id: new-project-id } { count: u0 })
    ;; Create initial milestones  
    (unwrap-panic (create-initial-milestones new-project-id))
    ;; Update site status
    (map-set sites
      { site-id: site-id }
      (merge (unwrap-panic site) { status: STATUS_INSTALLER_ASSIGNED })
    )
    (var-set project-counter new-project-id)
    (print { event: "project-created", project-id: new-project-id, site-id: site-id })
    (ok new-project-id)
  )
)

;; Update project progress
(define-public (update-progress
  (project-id uint)
  (progress-percentage uint)
  (milestone-completed uint)
  (status-update (string-ascii 512))
  (issues (optional (string-ascii 512)))
  (photos (optional (buff 32)))
  )
  (let 
    (
      (project (map-get? projects { project-id: project-id }))
      (installer (map-get? installers { installer-id: (get installer-id (unwrap! project ERR_PROJECT_NOT_FOUND)) }))
      (current-count (default-to { count: u0 } (map-get? project-report-count { project-id: project-id })))
      (new-report-id (+ (get count current-count) u1))
    )
    (asserts! (is-some project) ERR_PROJECT_NOT_FOUND)
    (asserts! (or 
      (is-eq tx-sender (get project-manager (unwrap-panic project)))
      (is-eq tx-sender (get address (unwrap-panic installer)))
    ) ERR_NOT_AUTHORIZED)
    (asserts! (<= progress-percentage u100) (err u217))
    (asserts! (< (get status (unwrap-panic project)) STATUS_COMMISSIONED) ERR_PROJECT_COMPLETED)
    ;; Add progress report
    (map-set progress-reports
      { project-id: project-id, report-id: new-report-id }
      {
        reporter: tx-sender,
        report-date: burn-block-height,
        progress-update: status-update,
        issues: issues,
        photos: photos,
        next-milestone: milestone-completed,
        estimated-completion: (get estimated-completion (unwrap-panic project))
      }
    )
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge (unwrap-panic project)
        {
          progress-percentage: progress-percentage,
          current-milestone: milestone-completed
        }
      )
    )
    (map-set project-report-count { project-id: project-id } { count: new-report-id })
    (print { event: "progress-updated", project-id: project-id, progress: progress-percentage })
    (ok new-report-id)
  )
)

;; Complete a milestone
(define-public (complete-milestone
  (project-id uint)
  (milestone-id uint)
  (notes (optional (string-ascii 512)))
  )
  (let 
    (
      (project (map-get? projects { project-id: project-id }))
      (installer (map-get? installers { installer-id: (get installer-id (unwrap! project ERR_PROJECT_NOT_FOUND)) }))
      (milestone (map-get? milestones { project-id: project-id, milestone-id: milestone-id }))
    )
    (asserts! (is-some project) ERR_PROJECT_NOT_FOUND)
    (asserts! (is-some milestone) ERR_INVALID_MILESTONE)
    (asserts! (is-eq tx-sender (get address (unwrap-panic installer))) ERR_NOT_AUTHORIZED)
    (asserts! (is-none (get completed-date (unwrap-panic milestone))) (err u218))
    (map-set milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge (unwrap-panic milestone)
        {
          completed-date: (some burn-block-height),
          completed-by: (some tx-sender),
          notes: notes
        }
      )
    )
    (print { event: "milestone-completed", project-id: project-id, milestone-id: milestone-id })
    (ok true)
  )
)

;; Conduct quality inspection
(define-public (conduct-inspection
  (project-id uint)
  (passed bool)
  (score uint)
  (findings (string-ascii 512))
  (corrective-actions (optional (string-ascii 512)))
  )
  (let 
    (
      (project (map-get? projects { project-id: project-id }))
    )
    (asserts! (is-some project) ERR_PROJECT_NOT_FOUND)
    (asserts! (or 
      (is-eq tx-sender contract-owner)
      (is-eq tx-sender (get project-manager (unwrap-panic project)))
    ) ERR_NOT_AUTHORIZED)
    (asserts! (<= score u100) (err u219))
    (map-set inspections
      { project-id: project-id }
      {
        inspector: tx-sender,
        inspection-date: burn-block-height,
        passed: passed,
        score: score,
        findings: findings,
        corrective-actions: corrective-actions,
        reinspection-required: (not passed)
      }
    )
    ;; Update project quality score and status
    (map-set projects
      { project-id: project-id }
      (merge (unwrap-panic project)
        {
          quality-score: score,
          status: (if passed STATUS_INSPECTED (get status (unwrap-panic project)))
        }
      )
    )
    ;; Update installer reputation and print event
    (begin
      (if passed
        (try! (update-installer-reputation (get installer-id (unwrap-panic project)) true))
        u0
      )
      (print { event: "inspection-completed", project-id: project-id, passed: passed, score: score })
      (ok true)
    )
  )
)

;; read only functions

;; Get site details
(define-read-only (get-site (site-id uint))
  (map-get? sites { site-id: site-id })
)

;; Get installer details
(define-read-only (get-installer (installer-id uint))
  (map-get? installers { installer-id: installer-id })
)

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get milestone details
(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (map-get? milestones { project-id: project-id, milestone-id: milestone-id })
)

;; Get progress report
(define-read-only (get-progress-report (project-id uint) (report-id uint))
  (map-get? progress-reports { project-id: project-id, report-id: report-id })
)

;; Get inspection details
(define-read-only (get-inspection (project-id uint))
  (map-get? inspections { project-id: project-id })
)

;; Get counters
(define-read-only (get-site-counter) (var-get site-counter))
(define-read-only (get-installer-counter) (var-get installer-counter))
(define-read-only (get-project-counter) (var-get project-counter))

;; private functions

;; Create initial project milestones
(define-private (create-initial-milestones (project-id uint))
  (begin
    (map-set milestones
      { project-id: project-id, milestone-id: u1 }
      {
        name: "Materials Delivered",
        description: "All required materials and components delivered to site",
        target-date: (+ burn-block-height u144), ;; ~1 day
        completed-date: none,
        completed-by: none,
        verification-required: true,
        verified: false,
        notes: none
      }
    )
    (map-set milestones
      { project-id: project-id, milestone-id: u2 }
      {
        name: "Installation Started",
        description: "On-site installation work has begun",
        target-date: (+ burn-block-height u288), ;; ~2 days
        completed-date: none,
        completed-by: none,
        verification-required: false,
        verified: false,
        notes: none
      }
    )
    (map-set milestones
      { project-id: project-id, milestone-id: u3 }
      {
        name: "Installation Completed",
        description: "All installation work completed and ready for inspection",
        target-date: (+ burn-block-height u1440), ;; ~10 days
        completed-date: none,
        completed-by: none,
        verification-required: true,
        verified: false,
        notes: none
      }
    )
    (ok true)
  )
)

;; Update installer reputation based on project completion
(define-private (update-installer-reputation (installer-id uint) (successful bool))
  (let 
    (
      (installer (unwrap! (map-get? installers { installer-id: installer-id }) (err u220)))
      (new-total (+ (get total-projects installer) u1))
      (new-completed (if successful
                       (+ (get completed-projects installer) u1)
                       (get completed-projects installer)))
      (new-reputation (if (> new-total u0)
                        (/ (* new-completed u100) new-total)
                        u100))
    )
    (map-set installers
      { installer-id: installer-id }
      (merge installer {
        total-projects: new-total,
        completed-projects: new-completed,
        reputation-score: new-reputation
      })
    )
    (print { event: "installer-reputation-updated", installer-id: installer-id, reputation: new-reputation })
    (ok new-reputation)
  )
)

