;; title: task-verification-contract
;; version: 1.0.0
;; summary: Smart contract to record completed tasks and verify contributions across team members
;; description: This contract provides a decentralized system for tracking task completion,
;; verifying contributions, and maintaining an immutable record of team member activities
;; in remote work environments.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_TASK_NOT_FOUND (err u101))
(define-constant ERR_TASK_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_ALREADY_VERIFIED (err u104))
(define-constant ERR_NOT_ASSIGNED (err u105))
(define-constant ERR_INVALID_PRIORITY (err u106))

;; Task status constants
(define-constant STATUS_PENDING u0)
(define-constant STATUS_IN_PROGRESS u1)
(define-constant STATUS_COMPLETED u2)
(define-constant STATUS_VERIFIED u3)

;; Priority levels
(define-constant PRIORITY_LOW u1)
(define-constant PRIORITY_MEDIUM u2)
(define-constant PRIORITY_HIGH u3)
(define-constant PRIORITY_CRITICAL u4)

;; Data Variables
(define-data-var task-id-counter uint u0)
(define-data-var total-tasks-completed uint u0)
(define-data-var total-contributors uint u0)

;; Data Maps

;; Main task storage
(define-map tasks
  { task-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    assignee: principal,
    creator: principal,
    status: uint,
    priority: uint,
    created-at: uint,
    started-at: (optional uint),
    completed-at: (optional uint),
    verified-at: (optional uint),
    verifier: (optional principal),
    estimated-hours: uint,
    actual-hours: (optional uint)
  }
)

;; Track contributor statistics
(define-map contributor-stats
  { contributor: principal }
  {
    tasks-assigned: uint,
    tasks-completed: uint,
    tasks-verified: uint,
    total-hours-worked: uint,
    reputation-score: uint
  }
)

;; Track task assignments
(define-map task-assignments
  { task-id: uint, contributor: principal }
  { assigned: bool }
)

;; Track task verification history
(define-map verification-history
  { task-id: uint }
  {
    verified-by: principal,
    verification-timestamp: uint,
    verification-notes: (string-ascii 200)
  }
)

;; Public Functions

;; Create a new task
(define-public (create-task 
    (title (string-ascii 100)) 
    (description (string-ascii 500))
    (assignee principal)
    (priority uint)
    (estimated-hours uint))
  (let
    (
      (new-task-id (+ (var-get task-id-counter) u1))
      (current-time stacks-block-height)
    )
    (asserts! (or (is-eq priority PRIORITY_LOW) 
                  (is-eq priority PRIORITY_MEDIUM) 
                  (is-eq priority PRIORITY_HIGH) 
                  (is-eq priority PRIORITY_CRITICAL)) ERR_INVALID_PRIORITY)
    
    (map-set tasks
      { task-id: new-task-id }
      {
        title: title,
        description: description,
        assignee: assignee,
        creator: tx-sender,
        status: STATUS_PENDING,
        priority: priority,
        created-at: current-time,
        started-at: none,
        completed-at: none,
        verified-at: none,
        verifier: none,
        estimated-hours: estimated-hours,
        actual-hours: none
      }
    )
    
    (map-set task-assignments
      { task-id: new-task-id, contributor: assignee }
      { assigned: true }
    )
    
    (update-contributor-assignments assignee)
    (var-set task-id-counter new-task-id)
    (ok new-task-id)
  )
)

;; Start working on a task
(define-public (start-task (task-id uint))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) ERR_TASK_NOT_FOUND))
      (current-time stacks-block-height)
    )
    (asserts! (is-eq (get assignee task) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status task) STATUS_PENDING) ERR_INVALID_STATUS)
    
    (map-set tasks
      { task-id: task-id }
      (merge task { 
        status: STATUS_IN_PROGRESS, 
        started-at: (some current-time) 
      })
    )
    (ok true)
  )
)

;; Complete a task
(define-public (complete-task (task-id uint) (actual-hours uint))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) ERR_TASK_NOT_FOUND))
      (current-time stacks-block-height)
    )
    (asserts! (is-eq (get assignee task) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status task) STATUS_IN_PROGRESS) ERR_INVALID_STATUS)
    
    (map-set tasks
      { task-id: task-id }
      (merge task { 
        status: STATUS_COMPLETED, 
        completed-at: (some current-time),
        actual-hours: (some actual-hours)
      })
    )
    
    (update-contributor-completions tx-sender actual-hours)
    (var-set total-tasks-completed (+ (var-get total-tasks-completed) u1))
    (ok true)
  )
)

;; Verify a completed task
(define-public (verify-task (task-id uint) (notes (string-ascii 200)))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) ERR_TASK_NOT_FOUND))
      (current-time stacks-block-height)
    )
    (asserts! (not (is-eq (get assignee task) tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status task) STATUS_COMPLETED) ERR_INVALID_STATUS)
    
    (map-set tasks
      { task-id: task-id }
      (merge task { 
        status: STATUS_VERIFIED, 
        verified-at: (some current-time),
        verifier: (some tx-sender)
      })
    )
    
    (map-set verification-history
      { task-id: task-id }
      {
        verified-by: tx-sender,
        verification-timestamp: current-time,
        verification-notes: notes
      }
    )
    
    (update-contributor-verifications (get assignee task))
    (ok true)
  )
)

;; Read-Only Functions

;; Get task details
(define-read-only (get-task (task-id uint))
  (map-get? tasks { task-id: task-id })
)

;; Get contributor statistics
(define-read-only (get-contributor-stats (contributor principal))
  (map-get? contributor-stats { contributor: contributor })
)

;; Get verification history
(define-read-only (get-verification-history (task-id uint))
  (map-get? verification-history { task-id: task-id })
)

;; Check if task is assigned to contributor
(define-read-only (is-task-assigned (task-id uint) (contributor principal))
  (default-to false 
    (get assigned (map-get? task-assignments { task-id: task-id, contributor: contributor }))
  )
)

;; Get total tasks count
(define-read-only (get-total-tasks)
  (var-get task-id-counter)
)

;; Get total completed tasks
(define-read-only (get-total-completed-tasks)
  (var-get total-tasks-completed)
)

;; Get contributor reputation score
(define-read-only (get-reputation-score (contributor principal))
  (default-to u0
    (get reputation-score (map-get? contributor-stats { contributor: contributor }))
  )
)

;; Private Functions

;; Update contributor assignment count
(define-private (update-contributor-assignments (contributor principal))
  (let
    (
      (current-stats (default-to 
        { tasks-assigned: u0, tasks-completed: u0, tasks-verified: u0, total-hours-worked: u0, reputation-score: u0 }
        (map-get? contributor-stats { contributor: contributor })
      ))
    )
    (map-set contributor-stats
      { contributor: contributor }
      (merge current-stats { 
        tasks-assigned: (+ (get tasks-assigned current-stats) u1) 
      })
    )
  )
)

;; Update contributor completion statistics
(define-private (update-contributor-completions (contributor principal) (hours uint))
  (let
    (
      (current-stats (default-to 
        { tasks-assigned: u0, tasks-completed: u0, tasks-verified: u0, total-hours-worked: u0, reputation-score: u0 }
        (map-get? contributor-stats { contributor: contributor })
      ))
    )
    (map-set contributor-stats
      { contributor: contributor }
      (merge current-stats { 
        tasks-completed: (+ (get tasks-completed current-stats) u1),
        total-hours-worked: (+ (get total-hours-worked current-stats) hours),
        reputation-score: (+ (get reputation-score current-stats) u10)
      })
    )
  )
)

;; Update contributor verification count
(define-private (update-contributor-verifications (contributor principal))
  (let
    (
      (current-stats (default-to 
        { tasks-assigned: u0, tasks-completed: u0, tasks-verified: u0, total-hours-worked: u0, reputation-score: u0 }
        (map-get? contributor-stats { contributor: contributor })
      ))
    )
    (map-set contributor-stats
      { contributor: contributor }
      (merge current-stats { 
        tasks-verified: (+ (get tasks-verified current-stats) u1),
        reputation-score: (+ (get reputation-score current-stats) u20)
      })
    )
  )
)

