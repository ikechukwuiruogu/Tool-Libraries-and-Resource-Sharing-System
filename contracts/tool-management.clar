;; Tool Management Contract
;; Manages tool inventory, metadata, and availability for the tool library system

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-TOOL-NOT-FOUND (err u101))
(define-constant ERR-TOOL-NOT-AVAILABLE (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-TOOL-ALREADY-EXISTS (err u104))

;; Data Variables
(define-data-var next-tool-id uint u1)
(define-data-var total-tools uint u0)

;; Data Maps
(define-map tools
  { tool-id: uint }
  {
    name: (string-ascii 100),
    category: (string-ascii 50),
    description: (string-ascii 500),
    condition: uint,
    value: uint,
    location: (string-ascii 100),
    available: bool,
    maintenance-due: uint,
    total-loans: uint,
    current-borrower: (optional principal),
    created-at: uint,
    updated-at: uint
  }
)

(define-map tool-categories
  { category: (string-ascii 50) }
  {
    total-tools: uint,
    active-tools: uint
  }
)

(define-map user-permissions
  { user: principal }
  {
    can-add-tools: bool,
    can-edit-tools: bool,
    can-delete-tools: bool
  }
)

;; Private Functions
(define-private (is-authorized (user principal))
  (or
    (is-eq user CONTRACT-OWNER)
    (default-to false (get can-add-tools (map-get? user-permissions { user: user })))
  )
)

(define-private (is-valid-condition (condition uint))
  (and (>= condition u1) (<= condition u5))
)

(define-private (is-valid-tool-data (name (string-ascii 100)) (category (string-ascii 50)) (condition uint) (value uint))
  (and
    (> (len name) u0)
    (> (len category) u0)
    (is-valid-condition condition)
    (> value u0)
  )
)

(define-private (update-category-stats (category (string-ascii 50)) (increment bool))
  (let (
    (current-stats (default-to { total-tools: u0, active-tools: u0 }
                               (map-get? tool-categories { category: category })))
    (new-total (if increment
                  (+ (get total-tools current-stats) u1)
                  (- (get total-tools current-stats) u1)))
    (new-active (if increment
                   (+ (get active-tools current-stats) u1)
                   (- (get active-tools current-stats) u1)))
  )
    (map-set tool-categories
      { category: category }
      { total-tools: new-total, active-tools: new-active }
    )
  )
)

;; Public Functions

;; Add a new tool to the library
(define-public (add-tool
  (name (string-ascii 100))
  (category (string-ascii 50))
  (description (string-ascii 500))
  (condition uint)
  (value uint)
  (location (string-ascii 100))
)
  (let (
    (tool-id (var-get next-tool-id))
    (current-block block-height)
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-tool-data name category condition value) ERR-INVALID-INPUT)
    (asserts! (is-none (map-get? tools { tool-id: tool-id })) ERR-TOOL-ALREADY-EXISTS)

    (map-set tools
      { tool-id: tool-id }
      {
        name: name,
        category: category,
        description: description,
        condition: condition,
        value: value,
        location: location,
        available: true,
        maintenance-due: (+ current-block u52560), ;; ~1 year in blocks
        total-loans: u0,
        current-borrower: none,
        created-at: current-block,
        updated-at: current-block
      }
    )

    (update-category-stats category true)
    (var-set next-tool-id (+ tool-id u1))
    (var-set total-tools (+ (var-get total-tools) u1))

    (ok tool-id)
  )
)

;; Update tool information
(define-public (update-tool
  (tool-id uint)
  (name (string-ascii 100))
  (category (string-ascii 50))
  (description (string-ascii 500))
  (condition uint)
  (value uint)
  (location (string-ascii 100))
)
  (let (
    (tool-data (unwrap! (map-get? tools { tool-id: tool-id }) ERR-TOOL-NOT-FOUND))
    (old-category (get category tool-data))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-tool-data name category condition value) ERR-INVALID-INPUT)

    ;; Update category stats if category changed
    (if (not (is-eq old-category category))
      (begin
        (update-category-stats old-category false)
        (update-category-stats category true)
      )
      true
    )

    (map-set tools
      { tool-id: tool-id }
      (merge tool-data {
        name: name,
        category: category,
        description: description,
        condition: condition,
        value: value,
        location: location,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Set tool availability status
(define-public (set-tool-availability (tool-id uint) (available bool))
  (let (
    (tool-data (unwrap! (map-get? tools { tool-id: tool-id }) ERR-TOOL-NOT-FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)

    (map-set tools
      { tool-id: tool-id }
      (merge tool-data {
        available: available,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Set current borrower for a tool
(define-public (set-tool-borrower (tool-id uint) (borrower (optional principal)))
  (let (
    (tool-data (unwrap! (map-get? tools { tool-id: tool-id }) ERR-TOOL-NOT-FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)

    (map-set tools
      { tool-id: tool-id }
      (merge tool-data {
        current-borrower: borrower,
        available: (is-none borrower),
        total-loans: (if (is-some borrower)
                        (+ (get total-loans tool-data) u1)
                        (get total-loans tool-data)),
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Update tool condition
(define-public (update-tool-condition (tool-id uint) (new-condition uint))
  (let (
    (tool-data (unwrap! (map-get? tools { tool-id: tool-id }) ERR-TOOL-NOT-FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-condition new-condition) ERR-INVALID-INPUT)

    (map-set tools
      { tool-id: tool-id }
      (merge tool-data {
        condition: new-condition,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Set maintenance due date
(define-public (set-maintenance-due (tool-id uint) (due-block uint))
  (let (
    (tool-data (unwrap! (map-get? tools { tool-id: tool-id }) ERR-TOOL-NOT-FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> due-block block-height) ERR-INVALID-INPUT)

    (map-set tools
      { tool-id: tool-id }
      (merge tool-data {
        maintenance-due: due-block,
        updated-at: block-height
      })
    )

    (ok true)
  )
)

;; Grant permissions to a user
(define-public (grant-permissions
  (user principal)
  (can-add bool)
  (can-edit bool)
  (can-delete bool)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set user-permissions
      { user: user }
      {
        can-add-tools: can-add,
        can-edit-tools: can-edit,
        can-delete-tools: can-delete
      }
    )

    (ok true)
  )
)

;; Read-only Functions

;; Get tool information
(define-read-only (get-tool (tool-id uint))
  (map-get? tools { tool-id: tool-id })
)

;; Get tool availability
(define-read-only (is-tool-available (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool-data (get available tool-data)
    false
  )
)

;; Get tools by category
(define-read-only (get-category-stats (category (string-ascii 50)))
  (map-get? tool-categories { category: category })
)

;; Get user permissions
(define-read-only (get-user-permissions (user principal))
  (map-get? user-permissions { user: user })
)

;; Get total number of tools
(define-read-only (get-total-tools)
  (var-get total-tools)
)

;; Get next tool ID
(define-read-only (get-next-tool-id)
  (var-get next-tool-id)
)

;; Check if tool needs maintenance
(define-read-only (needs-maintenance (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool-data (<= (get maintenance-due tool-data) block-height)
    false
  )
)

;; Get tools that need maintenance
(define-read-only (get-maintenance-due-count)
  ;; This would require iteration in a real implementation
  ;; For now, return a placeholder
  u0
)

;; Check if user is authorized
(define-read-only (check-authorization (user principal))
  (is-authorized user)
)
