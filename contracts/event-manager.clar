;; Event Manager Contract
;; Manages cultural festival events, vendors, and resources

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u2001))
(define-constant ERR_EVENT_NOT_FOUND (err u2002))
(define-constant ERR_INVALID_EVENT (err u2003))
(define-constant ERR_EVENT_FULL (err u2004))
(define-constant ERR_NOT_REGISTERED (err u2005))
(define-constant ERR_ALREADY_REGISTERED (err u2006))
(define-constant ERR_EVENT_NOT_ACTIVE (err u2007))
(define-constant ERR_INVALID_DATE (err u2008))
(define-constant ERR_INSUFFICIENT_RESOURCES (err u2009))
(define-constant ERR_INVALID_CAPACITY (err u2010))

;; Data Variables
(define-data-var next-event-id uint u1)
(define-data-var next-vendor-id uint u1)
(define-data-var next-performer-id uint u1)
(define-data-var total-events uint u0)
(define-data-var platform-fee-rate uint u5) ;; 5% platform fee

;; Data Maps
(define-map events uint {
  name: (string-utf8 100),
  description: (string-utf8 300),
  organizer: principal,
  start-date: uint,
  end-date: uint,
  location: (string-utf8 100),
  max-capacity: uint,
  current-attendees: uint,
  ticket-price: uint,
  budget-allocated: uint,
  budget-used: uint,
  status: (string-ascii 20), ;; planning, active, ongoing, completed, cancelled
  created-at: uint,
  category: (string-utf8 50)
})

(define-map vendors uint {
  name: (string-utf8 100),
  owner: principal,
  category: (string-utf8 50), ;; food, merchandise, services
  description: (string-utf8 200),
  fee-required: uint,
  is-approved: bool,
  registered-at: uint,
  total-events: uint
})

(define-map performers uint {
  name: (string-utf8 100),
  contact: principal,
  genre: (string-utf8 50),
  description: (string-utf8 200),
  fee-required: uint,
  is-available: bool,
  registered-at: uint,
  performance-count: uint
})

(define-map event-vendors { event-id: uint, vendor-id: uint } {
  assigned-at: uint,
  fee-paid: bool,
  space-allocated: (string-utf8 50),
  status: (string-ascii 20) ;; confirmed, pending, cancelled
})

(define-map event-performers { event-id: uint, performer-id: uint } {
  assigned-at: uint,
  performance-fee: uint,
  time-slot: (string-utf8 100),
  fee-paid: bool,
  status: (string-ascii 20) ;; confirmed, pending, cancelled
})

(define-map event-attendees { event-id: uint, attendee: principal } {
  registered-at: uint,
  ticket-type: (string-utf8 50),
  amount-paid: uint,
  checked-in: bool
})

(define-map event-resources uint {
  sound-equipment: uint,
  lighting-equipment: uint,
  stages: uint,
  security-personnel: uint,
  food-stalls: uint,
  merchandise-booths: uint,
  parking-spaces: uint
})

(define-map event-feedback { event-id: uint, attendee: principal } {
  rating: uint, ;; 1-5 scale
  comment: (string-utf8 200),
  submitted-at: uint
})

;; Private Functions
(define-private (is-event-organizer (event-id uint) (user principal))
  (match (map-get? events event-id)
    event-data (is-eq (get organizer event-data) user)
    false
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u100)
)

(define-private (is-date-valid (start-date uint) (end-date uint))
  (and (> start-date burn-block-height)
       (> end-date start-date))
)

;; Public Functions

;; Event Management
(define-public (create-event (name (string-utf8 100))
                            (description (string-utf8 300))
                            (start-date uint)
                            (end-date uint)
                            (location (string-utf8 100))
                            (max-capacity uint)
                            (ticket-price uint)
                            (budget-allocated uint)
                            (category (string-utf8 50)))
  (let ((event-id (var-get next-event-id))
        (caller tx-sender)
        (current-block burn-block-height))
    ;; Validate dates
    (asserts! (is-date-valid start-date end-date) ERR_INVALID_DATE)
    ;; Validate capacity
    (asserts! (> max-capacity u0) ERR_INVALID_CAPACITY)
    ;; Create event
    (map-set events event-id {
      name: name,
      description: description,
      organizer: caller,
      start-date: start-date,
      end-date: end-date,
      location: location,
      max-capacity: max-capacity,
      current-attendees: u0,
      ticket-price: ticket-price,
      budget-allocated: budget-allocated,
      budget-used: u0,
      status: "planning",
      created-at: current-block,
      category: category
    })
    ;; Initialize resources
    (map-set event-resources event-id {
      sound-equipment: u0,
      lighting-equipment: u0,
      stages: u0,
      security-personnel: u0,
      food-stalls: u0,
      merchandise-booths: u0,
      parking-spaces: u0
    })
    ;; Update counters
    (var-set next-event-id (+ event-id u1))
    (var-set total-events (+ (var-get total-events) u1))
    (ok event-id)
  )
)

(define-public (update-event-status (event-id uint) (new-status (string-ascii 20)))
  (begin
    (asserts! (is-some (map-get? events event-id)) ERR_EVENT_NOT_FOUND)
    (asserts! (is-event-organizer event-id tx-sender) ERR_UNAUTHORIZED)
    (let ((event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND)))
      (map-set events event-id (merge event-data { status: new-status }))
    )
    (ok true)
  )
)

;; Vendor Management
(define-public (register-vendor (name (string-utf8 100))
                               (category (string-utf8 50))
                               (description (string-utf8 200))
                               (fee-required uint))
  (let ((vendor-id (var-get next-vendor-id))
        (caller tx-sender)
        (current-block burn-block-height))
    (map-set vendors vendor-id {
      name: name,
      owner: caller,
      category: category,
      description: description,
      fee-required: fee-required,
      is-approved: false,
      registered-at: current-block,
      total-events: u0
    })
    (var-set next-vendor-id (+ vendor-id u1))
    (ok vendor-id)
  )
)

(define-public (approve-vendor (vendor-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? vendors vendor-id)) ERR_EVENT_NOT_FOUND)
    (let ((vendor-data (unwrap! (map-get? vendors vendor-id) ERR_EVENT_NOT_FOUND)))
      (map-set vendors vendor-id (merge vendor-data { is-approved: true }))
    )
    (ok true)
  )
)

(define-public (assign-vendor-to-event (event-id uint) (vendor-id uint) (space-allocated (string-utf8 50)))
  (begin
    (asserts! (is-some (map-get? events event-id)) ERR_EVENT_NOT_FOUND)
    (asserts! (is-some (map-get? vendors vendor-id)) ERR_EVENT_NOT_FOUND)
    (asserts! (is-event-organizer event-id tx-sender) ERR_UNAUTHORIZED)
    
    (let ((vendor-data (unwrap! (map-get? vendors vendor-id) ERR_EVENT_NOT_FOUND))
          (current-block burn-block-height)
          (assignment-key { event-id: event-id, vendor-id: vendor-id }))
      
      ;; Check if vendor is approved
      (asserts! (get is-approved vendor-data) ERR_UNAUTHORIZED)
      ;; Check if not already assigned
      (asserts! (is-none (map-get? event-vendors assignment-key)) ERR_ALREADY_REGISTERED)
      
      ;; Create assignment
      (map-set event-vendors assignment-key {
        assigned-at: current-block,
        fee-paid: false,
        space-allocated: space-allocated,
        status: "pending"
      })
      
      ;; Update vendor event count
      (map-set vendors vendor-id (merge vendor-data {
        total-events: (+ (get total-events vendor-data) u1)
      }))
      
      (ok true)
    )
  )
)

;; Performer Management
(define-public (register-performer (name (string-utf8 100))
                                  (genre (string-utf8 50))
                                  (description (string-utf8 200))
                                  (fee-required uint))
  (let ((performer-id (var-get next-performer-id))
        (caller tx-sender)
        (current-block burn-block-height))
    (map-set performers performer-id {
      name: name,
      contact: caller,
      genre: genre,
      description: description,
      fee-required: fee-required,
      is-available: true,
      registered-at: current-block,
      performance-count: u0
    })
    (var-set next-performer-id (+ performer-id u1))
    (ok performer-id)
  )
)

(define-public (assign-performer-to-event (event-id uint) 
                                         (performer-id uint) 
                                         (performance-fee uint)
                                         (time-slot (string-utf8 100)))
  (begin
    (asserts! (is-some (map-get? events event-id)) ERR_EVENT_NOT_FOUND)
    (asserts! (is-some (map-get? performers performer-id)) ERR_EVENT_NOT_FOUND)
    (asserts! (is-event-organizer event-id tx-sender) ERR_UNAUTHORIZED)
    
    (let ((performer-data (unwrap! (map-get? performers performer-id) ERR_EVENT_NOT_FOUND))
          (current-block burn-block-height)
          (assignment-key { event-id: event-id, performer-id: performer-id }))
      
      ;; Check if performer is available
      (asserts! (get is-available performer-data) ERR_NOT_REGISTERED)
      ;; Check if not already assigned
      (asserts! (is-none (map-get? event-performers assignment-key)) ERR_ALREADY_REGISTERED)
      
      ;; Create assignment
      (map-set event-performers assignment-key {
        assigned-at: current-block,
        performance-fee: performance-fee,
        time-slot: time-slot,
        fee-paid: false,
        status: "pending"
      })
      
      ;; Update performer count
      (map-set performers performer-id (merge performer-data {
        performance-count: (+ (get performance-count performer-data) u1)
      }))
      
      (ok true)
    )
  )
)

;; Attendee Management
(define-public (register-for-event (event-id uint) (ticket-type (string-utf8 50)))
  (begin
    (asserts! (is-some (map-get? events event-id)) ERR_EVENT_NOT_FOUND)
    
    (let ((event-data (unwrap! (map-get? events event-id) ERR_EVENT_NOT_FOUND))
          (caller tx-sender)
          (current-block burn-block-height)
          (attendee-key { event-id: event-id, attendee: caller }))
      
      ;; Check if event is active for registration
      (asserts! (or (is-eq (get status event-data) "planning") 
                    (is-eq (get status event-data) "active")) ERR_EVENT_NOT_ACTIVE)
      ;; Check capacity
      (asserts! (< (get current-attendees event-data) (get max-capacity event-data)) ERR_EVENT_FULL)
      ;; Check if not already registered
      (asserts! (is-none (map-get? event-attendees attendee-key)) ERR_ALREADY_REGISTERED)
      
      ;; Process ticket payment
      (let ((ticket-price (get ticket-price event-data)))
        (if (> ticket-price u0)
          (try! (stx-transfer? ticket-price caller (get organizer event-data)))
          true
        )
      )
      
      ;; Register attendee
      (map-set event-attendees attendee-key {
        registered-at: current-block,
        ticket-type: ticket-type,
        amount-paid: (get ticket-price event-data),
        checked-in: false
      })
      
      ;; Update event attendee count
      (map-set events event-id (merge event-data {
        current-attendees: (+ (get current-attendees event-data) u1)
      }))
      
      (ok true)
    )
  )
)

;; Resource Management
(define-public (allocate-resources (event-id uint)
                                  (sound-equipment uint)
                                  (lighting-equipment uint)
                                  (stages uint)
                                  (security-personnel uint)
                                  (food-stalls uint)
                                  (merchandise-booths uint)
                                  (parking-spaces uint))
  (begin
    (asserts! (is-some (map-get? events event-id)) ERR_EVENT_NOT_FOUND)
    (asserts! (is-event-organizer event-id tx-sender) ERR_UNAUTHORIZED)
    
    (map-set event-resources event-id {
      sound-equipment: sound-equipment,
      lighting-equipment: lighting-equipment,
      stages: stages,
      security-personnel: security-personnel,
      food-stalls: food-stalls,
      merchandise-booths: merchandise-booths,
      parking-spaces: parking-spaces
    })
    
    (ok true)
  )
)

;; Feedback System
(define-public (submit-feedback (event-id uint) (rating uint) (comment (string-utf8 200)))
  (begin
    (asserts! (is-some (map-get? events event-id)) ERR_EVENT_NOT_FOUND)
    ;; Check if user attended the event
    (let ((attendee-key { event-id: event-id, attendee: tx-sender }))
      (asserts! (is-some (map-get? event-attendees attendee-key)) ERR_NOT_REGISTERED)
    )
    ;; Validate rating
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_EVENT)
    
    (let ((feedback-key { event-id: event-id, attendee: tx-sender })
          (current-block burn-block-height))
      
      (map-set event-feedback feedback-key {
        rating: rating,
        comment: comment,
        submitted-at: current-block
      })
      
      (ok true)
    )
  )
)

;; Read-only Functions
(define-read-only (get-event (event-id uint))
  (map-get? events event-id)
)

(define-read-only (get-vendor (vendor-id uint))
  (map-get? vendors vendor-id)
)

(define-read-only (get-performer (performer-id uint))
  (map-get? performers performer-id)
)

(define-read-only (get-event-vendor-assignment (event-id uint) (vendor-id uint))
  (map-get? event-vendors { event-id: event-id, vendor-id: vendor-id })
)

(define-read-only (get-event-performer-assignment (event-id uint) (performer-id uint))
  (map-get? event-performers { event-id: event-id, performer-id: performer-id })
)

(define-read-only (get-event-attendee (event-id uint) (attendee principal))
  (map-get? event-attendees { event-id: event-id, attendee: attendee })
)

(define-read-only (get-event-resources (event-id uint))
  (map-get? event-resources event-id)
)

(define-read-only (get-event-feedback (event-id uint) (attendee principal))
  (map-get? event-feedback { event-id: event-id, attendee: attendee })
)

(define-read-only (get-total-events)
  (var-get total-events)
)

(define-read-only (get-next-event-id)
  (var-get next-event-id)
)

(define-read-only (get-next-vendor-id)
  (var-get next-vendor-id)
)

(define-read-only (get-next-performer-id)
  (var-get next-performer-id)
)
