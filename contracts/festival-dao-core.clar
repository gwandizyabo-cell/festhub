;; Festival DAO Core Contract
;; Cultural Festival DAO for community event planning and governance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_NOT_MEMBER (err u1002))
(define-constant ERR_INVALID_PROPOSAL (err u1003))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u1004))
(define-constant ERR_VOTING_ENDED (err u1005))
(define-constant ERR_ALREADY_VOTED (err u1006))
(define-constant ERR_INSUFFICIENT_FUNDS (err u1007))
(define-constant ERR_PROPOSAL_NOT_APPROVED (err u1008))
(define-constant ERR_INVALID_AMOUNT (err u1009))
(define-constant ERR_MEMBER_EXISTS (err u1010))

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var dao-treasury uint u0)
(define-data-var total-members uint u0)
(define-data-var min-voting-period uint u1440) ;; 1440 blocks (~1 day)
(define-data-var proposal-threshold uint u100) ;; Minimum STX to create proposal

;; Data Maps
(define-map members principal {
  joined-at: uint,
  reputation: uint,
  total-votes: uint,
  is-active: bool
})

(define-map proposals uint {
  proposer: principal,
  title: (string-utf8 100),
  description: (string-utf8 500),
  funding-amount: uint,
  voting-end-block: uint,
  yes-votes: uint,
  no-votes: uint,
  total-voters: uint,
  status: (string-ascii 20), ;; pending, active, approved, rejected, executed
  created-at: uint,
  execution-block: (optional uint)
})

(define-map votes { proposal-id: uint, voter: principal } {
  vote: bool, ;; true for yes, false for no
  voted-at: uint,
  voting-power: uint
})

(define-map proposal-funding uint {
  allocated: uint,
  disbursed: uint,
  milestones-completed: uint,
  total-milestones: uint
})

(define-map member-contributions principal uint)

;; Private Functions
(define-private (get-voting-power (member principal))
  (let ((member-data (unwrap! (map-get? members member) u0)))
    (+ u1 (/ (get reputation member-data) u10))
  )
)

(define-private (is-proposal-approved (proposal-id uint))
  (let ((proposal (unwrap! (map-get? proposals proposal-id) false)))
    (> (get yes-votes proposal) (get no-votes proposal))
  )
)

(define-private (calculate-quorum (total-voters uint))
  (let ((required-voters (/ (var-get total-members) u3)))
    (>= total-voters required-voters)
  )
)

;; Public Functions

;; Member Management
(define-public (join-dao)
  (let ((caller tx-sender)
        (current-block burn-block-height))
    (asserts! (is-none (map-get? members caller)) ERR_MEMBER_EXISTS)
    (map-set members caller {
      joined-at: current-block,
      reputation: u0,
      total-votes: u0,
      is-active: true
    })
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

(define-public (update-member-status (member principal) (active bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? members member)) ERR_NOT_MEMBER)
    (let ((member-data (unwrap! (map-get? members member) ERR_NOT_MEMBER)))
      (map-set members member (merge member-data { is-active: active }))
    )
    (ok true)
  )
)

;; Proposal Management
(define-public (create-proposal (title (string-utf8 100)) 
                               (description (string-utf8 500)) 
                               (funding-amount uint))
  (let ((caller tx-sender)
        (proposal-id (var-get next-proposal-id))
        (current-block burn-block-height)
        (voting-end (+ current-block (var-get min-voting-period))))
    ;; Check if caller is a member
    (asserts! (is-some (map-get? members caller)) ERR_NOT_MEMBER)
    ;; Check if member is active
    (let ((member-data (unwrap! (map-get? members caller) ERR_NOT_MEMBER)))
      (asserts! (get is-active member-data) ERR_NOT_MEMBER)
    )
    ;; Check minimum funding amount
    (asserts! (> funding-amount u0) ERR_INVALID_AMOUNT)
    ;; Create proposal
    (map-set proposals proposal-id {
      proposer: caller,
      title: title,
      description: description,
      funding-amount: funding-amount,
      voting-end-block: voting-end,
      yes-votes: u0,
      no-votes: u0,
      total-voters: u0,
      status: "pending",
      created-at: current-block,
      execution-block: none
    })
    ;; Initialize funding tracking
    (map-set proposal-funding proposal-id {
      allocated: u0,
      disbursed: u0,
      milestones-completed: u0,
      total-milestones: u3 ;; Default 3 milestones
    })
    ;; Update next proposal ID
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Voting System
(define-public (cast-vote (proposal-id uint) (vote bool))
  (let ((caller tx-sender)
        (current-block burn-block-height))
    ;; Check if caller is a member
    (asserts! (is-some (map-get? members caller)) ERR_NOT_MEMBER)
    ;; Check if proposal exists
    (asserts! (is-some (map-get? proposals proposal-id)) ERR_PROPOSAL_NOT_FOUND)
    
    (let ((proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
          (member-data (unwrap! (map-get? members caller) ERR_NOT_MEMBER))
          (vote-key { proposal-id: proposal-id, voter: caller }))
      
      ;; Check if voting period is still active
      (asserts! (< current-block (get voting-end-block proposal)) ERR_VOTING_ENDED)
      ;; Check if member is active
      (asserts! (get is-active member-data) ERR_NOT_MEMBER)
      ;; Check if already voted
      (asserts! (is-none (map-get? votes vote-key)) ERR_ALREADY_VOTED)
      
      (let ((voting-power (get-voting-power caller))
            (new-yes-votes (if vote (+ (get yes-votes proposal) voting-power) (get yes-votes proposal)))
            (new-no-votes (if vote (get no-votes proposal) (+ (get no-votes proposal) voting-power)))
            (new-total-voters (+ (get total-voters proposal) u1)))
        
        ;; Record the vote
        (map-set votes vote-key {
          vote: vote,
          voted-at: current-block,
          voting-power: voting-power
        })
        
        ;; Update proposal with new vote counts
        (map-set proposals proposal-id (merge proposal {
          yes-votes: new-yes-votes,
          no-votes: new-no-votes,
          total-voters: new-total-voters
        }))
        
        ;; Update member vote count and reputation
        (map-set members caller (merge member-data {
          total-votes: (+ (get total-votes member-data) u1),
          reputation: (+ (get reputation member-data) u1)
        }))
        
        (ok true)
      )
    )
  )
)

;; Treasury Management
(define-public (contribute-to-treasury (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set dao-treasury (+ (var-get dao-treasury) amount))
    ;; Track member contributions
    (let ((current-contribution (default-to u0 (map-get? member-contributions tx-sender))))
      (map-set member-contributions tx-sender (+ current-contribution amount))
    )
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let ((current-block burn-block-height))
    (asserts! (is-some (map-get? proposals proposal-id)) ERR_PROPOSAL_NOT_FOUND)
    
    (let ((proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND)))
      ;; Check if voting period has ended
      (asserts! (>= current-block (get voting-end-block proposal)) ERR_VOTING_ENDED)
      ;; Check if proposal is still pending
      (asserts! (is-eq (get status proposal) "pending") ERR_INVALID_PROPOSAL)
      
      (let ((approved (is-proposal-approved proposal-id))
            (has-quorum (calculate-quorum (get total-voters proposal))))
        
        (let ((new-status (if (and approved has-quorum) "approved" "rejected")))
          ;; Update proposal status
          (map-set proposals proposal-id (merge proposal {
            status: new-status,
            execution-block: (if (is-eq new-status "approved") (some current-block) none)
          }))
          
          ;; If approved, allocate funding
          (if (is-eq new-status "approved")
            (let ((funding-data (unwrap! (map-get? proposal-funding proposal-id) ERR_PROPOSAL_NOT_FOUND)))
              (map-set proposal-funding proposal-id (merge funding-data {
                allocated: (get funding-amount proposal)
              }))
            )
            true
          )
          
          (ok new-status)
        )
      )
    )
  )
)

(define-public (disburse-funds (proposal-id uint) (milestone uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? proposals proposal-id)) ERR_PROPOSAL_NOT_FOUND)
    
    (let ((proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
          (funding-data (unwrap! (map-get? proposal-funding proposal-id) ERR_PROPOSAL_NOT_FOUND)))
      
      ;; Check if proposal is approved
      (asserts! (is-eq (get status proposal) "approved") ERR_PROPOSAL_NOT_APPROVED)
      ;; Check if milestone is valid
      (asserts! (<= milestone (get total-milestones funding-data)) ERR_INVALID_AMOUNT)
      
      (let ((milestone-amount (/ (get allocated funding-data) (get total-milestones funding-data)))
            (current-treasury (var-get dao-treasury)))
        
        ;; Check if treasury has sufficient funds
        (asserts! (>= current-treasury milestone-amount) ERR_INSUFFICIENT_FUNDS)
        
        ;; Transfer funds to proposal creator
        (try! (as-contract (stx-transfer? milestone-amount tx-sender (get proposer proposal))))
        
        ;; Update treasury and funding tracking
        (var-set dao-treasury (- current-treasury milestone-amount))
        (map-set proposal-funding proposal-id (merge funding-data {
          disbursed: (+ (get disbursed funding-data) milestone-amount),
          milestones-completed: (+ (get milestones-completed funding-data) u1)
        }))
        
        (ok milestone-amount)
      )
    )
  )
)

;; Read-only Functions
(define-read-only (get-member (member principal))
  (map-get? members member)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-treasury-balance)
  (var-get dao-treasury)
)

(define-read-only (get-total-members)
  (var-get total-members)
)

(define-read-only (get-proposal-funding (proposal-id uint))
  (map-get? proposal-funding proposal-id)
)

(define-read-only (get-member-contribution (member principal))
  (default-to u0 (map-get? member-contributions member))
)

(define-read-only (get-next-proposal-id)
  (var-get next-proposal-id)
)
