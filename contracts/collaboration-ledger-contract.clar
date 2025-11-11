;; title: collaboration-ledger-contract
;; version: 1.0.0
;; summary: Smart contract to maintain an immutable record of project milestones, participation, and performance
;; description: This contract provides a comprehensive ledger system for tracking project milestones,
;; team participation metrics, and performance indicators in distributed team environments.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_MILESTONE_NOT_FOUND (err u201))
(define-constant ERR_MILESTONE_ALREADY_EXISTS (err u202))
(define-constant ERR_INVALID_STATUS (err u203))
(define-constant ERR_PARTICIPANT_NOT_FOUND (err u204))
(define-constant ERR_ALREADY_PARTICIPATED (err u205))
(define-constant ERR_INVALID_SCORE (err u206))

;; Milestone status constants
(define-constant MILESTONE_PLANNED u0)
(define-constant MILESTONE_IN_PROGRESS u1)
(define-constant MILESTONE_COMPLETED u2)
(define-constant MILESTONE_VERIFIED u3)

;; Participation level constants
(define-constant PARTICIPATION_MINIMAL u1)
(define-constant PARTICIPATION_MODERATE u2)
(define-constant PARTICIPATION_SIGNIFICANT u3)
(define-constant PARTICIPATION_EXTENSIVE u4)

;; Data Variables
(define-data-var milestone-id-counter uint u0)
(define-data-var project-counter uint u0)
(define-data-var total-milestones-completed uint u0)
(define-data-var total-participants uint u0)

;; Data Maps

;; Project information
(define-map projects
  { project-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    owner: principal,
    created-at: uint,
    total-milestones: uint,
    completed-milestones: uint,
    active: bool
  }
)

;; Milestone tracking
(define-map milestones
  { milestone-id: uint }
  {
    project-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    creator: principal,
    status: uint,
    target-date: uint,
    completion-date: (optional uint),
    created-at: uint,
    participants-count: uint,
    total-contribution-hours: uint
  }
)

;; Participant performance tracking
(define-map participant-performance
  { participant: principal }
  {
    total-milestones-participated: uint,
    total-milestones-completed: uint,
    total-contribution-hours: uint,
    average-performance-score: uint,
    projects-involved: uint,
    reputation-points: uint
  }
)

;; Milestone participation records
(define-map milestone-participants
  { milestone-id: uint, participant: principal }
  {
    participation-level: uint,
    contribution-hours: uint,
    performance-score: uint,
    joined-at: uint,
    notes: (string-ascii 200)
  }
)

;; Project participation tracking
(define-map project-participants
  { project-id: uint, participant: principal }
  {
    role: (string-ascii 50),
    joined-at: uint,
    milestones-contributed: uint,
    active: bool
  }
)

;; Performance metrics by milestone
(define-map milestone-metrics
  { milestone-id: uint }
  {
    average-performance: uint,
    total-participants: uint,
    completion-rate: uint,
    efficiency-score: uint
  }
)

;; Public Functions

;; Create a new project
(define-public (create-project (name (string-ascii 100)) (description (string-ascii 500)))
  (let
    (
      (new-project-id (+ (var-get project-counter) u1))
      (current-time stacks-block-height)
    )
    (map-set projects
      { project-id: new-project-id }
      {
        name: name,
        description: description,
        owner: tx-sender,
        created-at: current-time,
        total-milestones: u0,
        completed-milestones: u0,
        active: true
      }
    )
    (var-set project-counter new-project-id)
    (ok new-project-id)
  )
)

;; Create a new milestone
(define-public (create-milestone 
    (project-id uint)
    (title (string-ascii 100))
    (description (string-ascii 500))
    (target-date uint))
  (let
    (
      (new-milestone-id (+ (var-get milestone-id-counter) u1))
      (current-time stacks-block-height)
      (project (unwrap! (map-get? projects { project-id: project-id }) ERR_MILESTONE_NOT_FOUND))
    )
    (asserts! (is-eq (get owner project) tx-sender) ERR_UNAUTHORIZED)
    
    (map-set milestones
      { milestone-id: new-milestone-id }
      {
        project-id: project-id,
        title: title,
        description: description,
        creator: tx-sender,
        status: MILESTONE_PLANNED,
        target-date: target-date,
        completion-date: none,
        created-at: current-time,
        participants-count: u0,
        total-contribution-hours: u0
      }
    )
    
    (map-set projects
      { project-id: project-id }
      (merge project { total-milestones: (+ (get total-milestones project) u1) })
    )
    
    (var-set milestone-id-counter new-milestone-id)
    (ok new-milestone-id)
  )
)

;; Start milestone
(define-public (start-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR_MILESTONE_NOT_FOUND))
    )
    (asserts! (is-eq (get creator milestone) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status milestone) MILESTONE_PLANNED) ERR_INVALID_STATUS)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone { status: MILESTONE_IN_PROGRESS })
    )
    (ok true)
  )
)

;; Record participant contribution to milestone
(define-public (record-participation
    (milestone-id uint)
    (participant principal)
    (participation-level uint)
    (contribution-hours uint)
    (performance-score uint)
    (notes (string-ascii 200)))
  (let
    (
      (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR_MILESTONE_NOT_FOUND))
      (current-time stacks-block-height)
    )
    (asserts! (is-eq (get creator milestone) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (and (>= performance-score u0) (<= performance-score u100)) ERR_INVALID_SCORE)
    
    (map-set milestone-participants
      { milestone-id: milestone-id, participant: participant }
      {
        participation-level: participation-level,
        contribution-hours: contribution-hours,
        performance-score: performance-score,
        joined-at: current-time,
        notes: notes
      }
    )
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone {
        participants-count: (+ (get participants-count milestone) u1),
        total-contribution-hours: (+ (get total-contribution-hours milestone) contribution-hours)
      })
    )
    
    (update-participant-stats participant contribution-hours performance-score)
    (ok true)
  )
)

;; Complete milestone
(define-public (complete-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR_MILESTONE_NOT_FOUND))
      (current-time stacks-block-height)
      (project (unwrap! (map-get? projects { project-id: (get project-id milestone) }) ERR_MILESTONE_NOT_FOUND))
    )
    (asserts! (is-eq (get creator milestone) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status milestone) MILESTONE_IN_PROGRESS) ERR_INVALID_STATUS)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone { 
        status: MILESTONE_COMPLETED,
        completion-date: (some current-time)
      })
    )
    
    (map-set projects
      { project-id: (get project-id milestone) }
      (merge project { 
        completed-milestones: (+ (get completed-milestones project) u1) 
      })
    )
    
    (var-set total-milestones-completed (+ (var-get total-milestones-completed) u1))
    (ok true)
  )
)

;; Add participant to project
(define-public (add-project-participant 
    (project-id uint)
    (participant principal)
    (role (string-ascii 50)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) ERR_MILESTONE_NOT_FOUND))
      (current-time stacks-block-height)
    )
    (asserts! (is-eq (get owner project) tx-sender) ERR_UNAUTHORIZED)
    
    (map-set project-participants
      { project-id: project-id, participant: participant }
      {
        role: role,
        joined-at: current-time,
        milestones-contributed: u0,
        active: true
      }
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get milestone details
(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

;; Get participant performance
(define-read-only (get-participant-performance (participant principal))
  (map-get? participant-performance { participant: participant })
)

;; Get milestone participation details
(define-read-only (get-milestone-participation (milestone-id uint) (participant principal))
  (map-get? milestone-participants { milestone-id: milestone-id, participant: participant })
)

;; Get project participant details
(define-read-only (get-project-participant (project-id uint) (participant principal))
  (map-get? project-participants { project-id: project-id, participant: participant })
)

;; Get total milestones count
(define-read-only (get-total-milestones)
  (var-get milestone-id-counter)
)

;; Get total completed milestones
(define-read-only (get-total-completed-milestones)
  (var-get total-milestones-completed)
)

;; Get milestone metrics
(define-read-only (get-milestone-metrics (milestone-id uint))
  (map-get? milestone-metrics { milestone-id: milestone-id })
)

;; Get participant reputation
(define-read-only (get-reputation (participant principal))
  (default-to u0
    (get reputation-points (map-get? participant-performance { participant: participant }))
  )
)

;; Private Functions

;; Update participant statistics
(define-private (update-participant-stats (participant principal) (hours uint) (score uint))
  (let
    (
      (current-stats (default-to
        {
          total-milestones-participated: u0,
          total-milestones-completed: u0,
          total-contribution-hours: u0,
          average-performance-score: u0,
          projects-involved: u0,
          reputation-points: u0
        }
        (map-get? participant-performance { participant: participant })
      ))
      (new-total-milestones (+ (get total-milestones-participated current-stats) u1))
      (new-total-hours (+ (get total-contribution-hours current-stats) hours))
      (current-avg (get average-performance-score current-stats))
      (new-avg (/ (+ (* current-avg (get total-milestones-participated current-stats)) score) new-total-milestones))
    )
    (map-set participant-performance
      { participant: participant }
      (merge current-stats {
        total-milestones-participated: new-total-milestones,
        total-contribution-hours: new-total-hours,
        average-performance-score: new-avg,
        reputation-points: (+ (get reputation-points current-stats) (/ score u10))
      })
    )
  )
)

