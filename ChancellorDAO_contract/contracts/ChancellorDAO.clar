;; ChancellorDAO
;; Governs institutional rule-making, administrative policy adoption,
;; and academic governance workflows on-chain.
;;
;; -- Roles --
;;   Chancellor    : supreme admin, can appoint/remove deans and members
;;   Dean          : faculty-level admin, can sponsor proposals
;;   Member        : voting member (faculty, staff, or elected rep)
;;
;; -- Proposal Types --
;;   0 : RULE        - new or amended institutional rule
;;   1 : POLICY      - administrative policy adoption
;;   2 : ACADEMIC    - academic governance action (curriculum, degrees, etc.)
;;   3 : EMERGENCY   - fast-track resolution (shorter voting window)
;;
;; -- Lifecycle --
;;   draft -> active -> (passed | rejected | cancelled) -> (executed | expired)

;; =============================================================================
;; Constants
;; =============================================================================

(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-NOT-FOUND              (err u101))
(define-constant ERR-ALREADY-EXISTS         (err u102))
(define-constant ERR-INVALID-PARAM          (err u103))
(define-constant ERR-BAD-STATE              (err u104))
(define-constant ERR-VOTING-OPEN            (err u105))
(define-constant ERR-VOTING-CLOSED          (err u106))
(define-constant ERR-ALREADY-VOTED          (err u107))
(define-constant ERR-QUORUM-NOT-MET         (err u108))
(define-constant ERR-EXEC-WINDOW-CLOSED     (err u109))
(define-constant ERR-SELF-ACTION            (err u110))

;; Proposal states
(define-constant STATE-DRAFT      u0)
(define-constant STATE-ACTIVE     u1)
(define-constant STATE-PASSED     u2)
(define-constant STATE-REJECTED   u3)
(define-constant STATE-CANCELLED  u4)
(define-constant STATE-EXECUTED   u5)
(define-constant STATE-EXPIRED    u6)

;; Proposal types
(define-constant TYPE-RULE      u0)
(define-constant TYPE-POLICY    u1)
(define-constant TYPE-ACADEMIC  u2)
(define-constant TYPE-EMERGENCY u3)

;; Voting durations (in Stacks blocks, ~10 min/block)
;; Standard  : ~7 days  = 1008 blocks
;; Emergency : ~1 day   = 144 blocks
(define-constant VOTING-DURATION-STANDARD  u1008)
(define-constant VOTING-DURATION-EMERGENCY u144)

;; Execution window after passing: ~3 days = 432 blocks
(define-constant EXECUTION-WINDOW u432)

;; Quorum: minimum votes-for as a percentage of total members (basis points)
;; Standard  : 33% of members (3300 bp)
;; Emergency : 50% of members (5000 bp)
(define-constant QUORUM-STANDARD-BP  u3300)
(define-constant QUORUM-EMERGENCY-BP u5000)

;; Approval threshold: votes-for / (votes-for + votes-against) in basis points
;; Standard  : 51%
;; Emergency : 66%
(define-constant APPROVAL-STANDARD-BP  u5100)
(define-constant APPROVAL-EMERGENCY-BP u6600)

(define-constant BASIS-POINTS u10000)

;; =============================================================================
;; Data Variables
;; =============================================================================

(define-data-var chancellor    principal tx-sender)
(define-data-var proposal-count uint     u0)
(define-data-var member-count   uint     u0)

;; =============================================================================
;; Data Maps
;; =============================================================================

;; Role tracking
(define-map deans   principal bool)
(define-map members principal bool)

;; Member index for enumeration / quorum calculation
(define-map member-index uint principal)

;; Proposals
(define-map proposals
  uint
  {
    proposer      : principal,
    proposal-type : uint,
    title         : (string-ascii 128),
    content       : (string-ascii 1024),
    state         : uint,
    created-at    : uint,
    vote-start    : uint,
    vote-end      : uint,
    exec-deadline : uint,
    votes-for     : uint,
    votes-against : uint,
    votes-abstain : uint,
    executed-by   : (optional principal)
  }
)

;; Vote receipts: (proposal-id, voter) -> vote (u0=for, u1=against, u2=abstain)
(define-map vote-receipts
  { proposal-id: uint, voter: principal }
  { vote: uint, cast-at: uint }
)

;; Amendments: link a new proposal to its predecessor RULE proposal
(define-map amendments
  uint   ;; new proposal-id
  uint   ;; predecessor proposal-id
)

;; Execution notes: on-chain record of what was actioned when a proposal executed
(define-map execution-notes
  uint              ;; proposal-id
  (string-ascii 512)
)

;; =============================================================================
;; Read-Only Helpers
;; =============================================================================

(define-read-only (get-chancellor)
  (var-get chancellor)
)

(define-read-only (is-chancellor (addr principal))
  (is-eq addr (var-get chancellor))
)

(define-read-only (is-dean (addr principal))
  (default-to false (map-get? deans addr))
)

(define-read-only (is-member (addr principal))
  (default-to false (map-get? members addr))
)

(define-read-only (is-governance-actor (addr principal))
  (or (is-chancellor addr) (is-dean addr) (is-member addr))
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote-receipt (proposal-id uint) (voter principal))
  (map-get? vote-receipts { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

(define-read-only (get-member-count)
  (var-get member-count)
)

(define-read-only (get-amendment-predecessor (proposal-id uint))
  (map-get? amendments proposal-id)
)

(define-read-only (get-execution-note (proposal-id uint))
  (map-get? execution-notes proposal-id)
)

;; Return the member principal stored at a given index (for off-chain enumeration).
(define-read-only (get-member-at-index (idx uint))
  (map-get? member-index idx)
)

;; Compute whether a proposal has reached quorum and the approval threshold.
;; Returns a descriptive tuple.
(define-read-only (check-outcome (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (let
        (
          (vfor       (get votes-for      proposal))
          (vagainst   (get votes-against  proposal))
          (total-cast (+ vfor vagainst))
          (ptype      (get proposal-type  proposal))
          (q-bp       (if (is-eq ptype TYPE-EMERGENCY)
                          QUORUM-EMERGENCY-BP
                          QUORUM-STANDARD-BP))
          (a-bp       (if (is-eq ptype TYPE-EMERGENCY)
                          APPROVAL-EMERGENCY-BP
                          APPROVAL-STANDARD-BP))
          (mcount       (var-get member-count))
          (quorum-votes (/ (* mcount q-bp) BASIS-POINTS))
          (quorum-met   (>= vfor quorum-votes))
          (approval-met (if (> total-cast u0)
                            (>= (* vfor BASIS-POINTS) (* total-cast a-bp))
                            false))
        )
        (ok {
          votes-for     : vfor,
          votes-against : vagainst,
          votes-abstain : (get votes-abstain proposal),
          quorum-needed : quorum-votes,
          quorum-met    : quorum-met,
          approval-met  : approval-met,
          would-pass    : (and quorum-met approval-met)
        })
      )
    ERR-NOT-FOUND
  )
)

;; Return a snapshot of up to 10 sequential proposals starting from offset.
(define-read-only (get-proposals-page (offset uint))
  (let
    (
      (total (var-get proposal-count))
      (p0  (map-get? proposals (+ offset u0)))
      (p1  (map-get? proposals (+ offset u1)))
      (p2  (map-get? proposals (+ offset u2)))
      (p3  (map-get? proposals (+ offset u3)))
      (p4  (map-get? proposals (+ offset u4)))
      (p5  (map-get? proposals (+ offset u5)))
      (p6  (map-get? proposals (+ offset u6)))
      (p7  (map-get? proposals (+ offset u7)))
      (p8  (map-get? proposals (+ offset u8)))
      (p9  (map-get? proposals (+ offset u9)))
    )
    { total: total, page: (list p0 p1 p2 p3 p4 p5 p6 p7 p8 p9) }
  )
)

;; =============================================================================
;; Private Helpers
;; =============================================================================

(define-private (voting-duration-for (ptype uint))
  (if (is-eq ptype TYPE-EMERGENCY)
      VOTING-DURATION-EMERGENCY
      VOTING-DURATION-STANDARD)
)

(define-private (assert-chancellor)
  (if (is-chancellor tx-sender)
      (ok true)
      ERR-NOT-AUTHORIZED)
)

(define-private (assert-chancellor-or-dean)
  (if (or (is-chancellor tx-sender) (is-dean tx-sender))
      (ok true)
      ERR-NOT-AUTHORIZED)
)

(define-private (assert-governance-actor)
  (if (is-governance-actor tx-sender)
      (ok true)
      ERR-NOT-AUTHORIZED)
)

;; =============================================================================
;; Chancellor Management
;; =============================================================================

;; Transfer chancellorship to a new principal.
;; Only the current chancellor may call this.
(define-public (transfer-chancellorship (new-chancellor principal))
  (begin
    (try! (assert-chancellor))
    (asserts! (not (is-eq new-chancellor tx-sender)) ERR-SELF-ACTION)
    (var-set chancellor new-chancellor)
    (print {
      event : "chancellorship-transferred",
      from  : tx-sender,
      to    : new-chancellor,
      block : stacks-block-height
    })
    (ok true)
  )
)

;; =============================================================================
;; Dean Management
;; =============================================================================

;; Appoint a dean. Only the chancellor may call this.
(define-public (appoint-dean (addr principal))
  (begin
    (try! (assert-chancellor))
    (asserts! (not (is-eq addr tx-sender)) ERR-SELF-ACTION)
    (asserts! (not (is-dean addr)) ERR-ALREADY-EXISTS)
    (map-set deans addr true)
    (print { event: "dean-appointed", addr: addr, by: tx-sender, block: stacks-block-height })
    (ok true)
  )
)

;; Remove a dean. Only the chancellor may call this.
(define-public (remove-dean (addr principal))
  (begin
    (try! (assert-chancellor))
    (asserts! (is-dean addr) ERR-NOT-FOUND)
    (map-delete deans addr)
    (print { event: "dean-removed", addr: addr, by: tx-sender, block: stacks-block-height })
    (ok true)
  )
)

;; =============================================================================
;; Member Management
;; =============================================================================

;; Add a voting member. The chancellor or any dean may call this.
(define-public (add-member (addr principal))
  (begin
    (try! (assert-chancellor-or-dean))
    (asserts! (not (is-member addr)) ERR-ALREADY-EXISTS)
    (let ((idx (var-get member-count)))
      (map-set members      addr true)
      (map-set member-index idx   addr)
      (var-set member-count (+ idx u1))
      (print { event: "member-added", addr: addr, index: idx, by: tx-sender, block: stacks-block-height })
      (ok true)
    )
  )
)

;; Remove a voting member. The chancellor or any dean may call this.
;; Note: historical member-index entries are not reclaimed to preserve audit trails.
(define-public (remove-member (addr principal))
  (begin
    (try! (assert-chancellor-or-dean))
    (asserts! (is-member addr) ERR-NOT-FOUND)
    (map-delete members addr)
    (var-set member-count (- (var-get member-count) u1))
    (print { event: "member-removed", addr: addr, by: tx-sender, block: stacks-block-height })
    (ok true)
  )
)

;; =============================================================================
;; Proposal Submission
;; =============================================================================

;; Submit a new governance proposal.
;; Any governance actor (member, dean, or chancellor) may submit.
;; The proposal starts in DRAFT state; call activate-proposal to open voting.
(define-public (submit-proposal
    (proposal-type uint)
    (title         (string-ascii 128))
    (content       (string-ascii 1024))
  )
  (begin
    (try! (assert-governance-actor))
    (asserts! (<= proposal-type TYPE-EMERGENCY) ERR-INVALID-PARAM)
    (asserts! (> (len title)   u0) ERR-INVALID-PARAM)
    (asserts! (> (len content) u0) ERR-INVALID-PARAM)
    (let ((pid (var-get proposal-count)))
      (map-set proposals pid
        {
          proposer      : tx-sender,
          proposal-type : proposal-type,
          title         : title,
          content       : content,
          state         : STATE-DRAFT,
          created-at    : stacks-block-height,
          vote-start    : u0,
          vote-end      : u0,
          exec-deadline : u0,
          votes-for     : u0,
          votes-against : u0,
          votes-abstain : u0,
          executed-by   : none
        }
      )
      (var-set proposal-count (+ pid u1))
      (print {
        event         : "proposal-submitted",
        proposal-id   : pid,
        proposal-type : proposal-type,
        proposer      : tx-sender,
        block         : stacks-block-height
      })
      (ok pid)
    )
  )
)

;; Submit an amendment to an existing PASSED or EXECUTED RULE proposal.
;; The new proposal is linked to its predecessor via the amendments map.
(define-public (submit-amendment
    (predecessor-id uint)
    (title          (string-ascii 128))
    (content        (string-ascii 1024))
  )
  (begin
    (try! (assert-governance-actor))
    (match (map-get? proposals predecessor-id)
      pred
        (begin
          (asserts! (is-eq (get proposal-type pred) TYPE-RULE) ERR-INVALID-PARAM)
          (asserts!
            (or (is-eq (get state pred) STATE-PASSED)
                (is-eq (get state pred) STATE-EXECUTED))
            ERR-BAD-STATE)
          (asserts! (> (len title)   u0) ERR-INVALID-PARAM)
          (asserts! (> (len content) u0) ERR-INVALID-PARAM)
          (let ((new-pid (var-get proposal-count)))
            (map-set proposals new-pid
              {
                proposer      : tx-sender,
                proposal-type : TYPE-RULE,
                title         : title,
                content       : content,
                state         : STATE-DRAFT,
                created-at    : stacks-block-height,
                vote-start    : u0,
                vote-end      : u0,
                exec-deadline : u0,
                votes-for     : u0,
                votes-against : u0,
                votes-abstain : u0,
                executed-by   : none
              }
            )
            (map-set amendments new-pid predecessor-id)
            (var-set proposal-count (+ new-pid u1))
            (print {
              event          : "amendment-submitted",
              proposal-id    : new-pid,
              predecessor-id : predecessor-id,
              proposer       : tx-sender,
              block          : stacks-block-height
            })
            (ok new-pid)
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; =============================================================================
;; Proposal Lifecycle - Activation and Cancellation
;; =============================================================================

;; Move a DRAFT proposal to ACTIVE (open the voting window).
;; The proposer, any dean, or the chancellor may activate.
(define-public (activate-proposal (proposal-id uint))
  (begin
    (match (map-get? proposals proposal-id)
      proposal
        (begin
          (asserts! (is-eq (get state proposal) STATE-DRAFT) ERR-BAD-STATE)
          (asserts!
            (or (is-eq tx-sender (get proposer proposal))
                (is-dean tx-sender)
                (is-chancellor tx-sender))
            ERR-NOT-AUTHORIZED)
          (let
            (
              (duration (voting-duration-for (get proposal-type proposal)))
              (vstart   stacks-block-height)
              (vend     (+ stacks-block-height duration))
            )
            (map-set proposals proposal-id
              (merge proposal
                {
                  state      : STATE-ACTIVE,
                  vote-start : vstart,
                  vote-end   : vend
                }
              )
            )
            (print {
              event       : "proposal-activated",
              proposal-id : proposal-id,
              vote-start  : vstart,
              vote-end    : vend,
              block       : stacks-block-height
            })
            (ok true)
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; Cancel a DRAFT or ACTIVE proposal.
;; The proposer, any dean, or the chancellor may cancel.
(define-public (cancel-proposal (proposal-id uint))
  (begin
    (match (map-get? proposals proposal-id)
      proposal
        (begin
          (asserts!
            (or (is-eq tx-sender (get proposer proposal))
                (is-dean tx-sender)
                (is-chancellor tx-sender))
            ERR-NOT-AUTHORIZED)
          (asserts!
            (or (is-eq (get state proposal) STATE-DRAFT)
                (is-eq (get state proposal) STATE-ACTIVE))
            ERR-BAD-STATE)
          (map-set proposals proposal-id
            (merge proposal { state: STATE-CANCELLED })
          )
          (print { event: "proposal-cancelled", proposal-id: proposal-id, by: tx-sender, block: stacks-block-height })
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; =============================================================================
;; Voting
;; =============================================================================

;; Cast a vote on an ACTIVE proposal.
;;   vote-value: u0 = FOR | u1 = AGAINST | u2 = ABSTAIN
;; All governance actors (members, deans, chancellor) may vote.
;; Each address may only vote once per proposal.
(define-public (cast-vote (proposal-id uint) (vote-value uint))
  (begin
    (asserts! (is-governance-actor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= vote-value u2) ERR-INVALID-PARAM)
    (asserts!
      (is-none (map-get? vote-receipts { proposal-id: proposal-id, voter: tx-sender }))
      ERR-ALREADY-VOTED)
    (match (map-get? proposals proposal-id)
      proposal
        (begin
          (asserts! (is-eq (get state proposal) STATE-ACTIVE) ERR-BAD-STATE)
          (asserts! (<= stacks-block-height (get vote-end proposal)) ERR-VOTING-CLOSED)
          ;; Record receipt
          (map-set vote-receipts
            { proposal-id: proposal-id, voter: tx-sender }
            { vote: vote-value, cast-at: stacks-block-height }
          )
          ;; Tally
          (map-set proposals proposal-id
            (if (is-eq vote-value u0)
              (merge proposal { votes-for:     (+ (get votes-for     proposal) u1) })
              (if (is-eq vote-value u1)
                (merge proposal { votes-against: (+ (get votes-against proposal) u1) })
                (merge proposal { votes-abstain: (+ (get votes-abstain proposal) u1) })
              )
            )
          )
          (print {
            event       : "vote-cast",
            proposal-id : proposal-id,
            voter       : tx-sender,
            vote        : vote-value,
            block       : stacks-block-height
          })
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; =============================================================================
;; Tallying / Finalizing
;; =============================================================================

;; Finalize voting after the voting window closes.
;; Transitions the proposal to PASSED or REJECTED based on quorum and approval.
;; Anyone may call this to progress the lifecycle.
(define-public (finalize-proposal (proposal-id uint))
  (begin
    (match (map-get? proposals proposal-id)
      proposal
        (begin
          (asserts! (is-eq (get state proposal) STATE-ACTIVE) ERR-BAD-STATE)
          (asserts! (> stacks-block-height (get vote-end proposal)) ERR-VOTING-OPEN)
          (let
            (
              (vfor       (get votes-for      proposal))
              (vagainst   (get votes-against  proposal))
              (total-cast (+ vfor vagainst))
              (ptype      (get proposal-type  proposal))
              (q-bp       (if (is-eq ptype TYPE-EMERGENCY)
                              QUORUM-EMERGENCY-BP
                              QUORUM-STANDARD-BP))
              (a-bp       (if (is-eq ptype TYPE-EMERGENCY)
                              APPROVAL-EMERGENCY-BP
                              APPROVAL-STANDARD-BP))
              (mcount       (var-get member-count))
              (quorum-votes (/ (* mcount q-bp) BASIS-POINTS))
              (quorum-met   (>= vfor quorum-votes))
              (approval-met (if (> total-cast u0)
                                (>= (* vfor BASIS-POINTS) (* total-cast a-bp))
                                false))
              (passes       (and quorum-met approval-met))
              (new-state    (if passes STATE-PASSED STATE-REJECTED))
              (exec-deadline (if passes
                                 (+ stacks-block-height EXECUTION-WINDOW)
                                 u0))
            )
            (map-set proposals proposal-id
              (merge proposal
                {
                  state         : new-state,
                  exec-deadline : exec-deadline
                }
              )
            )
            (print {
              event        : "proposal-finalized",
              proposal-id  : proposal-id,
              state        : new-state,
              quorum-met   : quorum-met,
              approval-met : approval-met,
              block        : stacks-block-height
            })
            (ok new-state)
          )
        )
      ERR-NOT-FOUND
    )
  )
)

;; =============================================================================
;; Execution
;; =============================================================================

;; Mark a PASSED proposal as EXECUTED and record an on-chain execution note.
;; Only the chancellor or a dean may execute.
;; Must be called within the execution window (exec-deadline).
(define-public (execute-proposal (proposal-id uint) (note (string-ascii 512)))
  (begin
    (try! (assert-chancellor-or-dean))
    (match (map-get? proposals proposal-id)
      proposal
        (begin
          (asserts! (is-eq (get state proposal) STATE-PASSED) ERR-BAD-STATE)
          (asserts! (<= stacks-block-height (get exec-deadline proposal)) ERR-EXEC-WINDOW-CLOSED)
          (map-set proposals proposal-id
            (merge proposal
              {
                state       : STATE-EXECUTED,
                executed-by : (some tx-sender)
              }
            )
          )
          (map-set execution-notes proposal-id note)
          (print {
            event       : "proposal-executed",
            proposal-id : proposal-id,
            executor    : tx-sender,
            note        : note,
            block       : stacks-block-height
          })
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; Mark a PASSED proposal as EXPIRED when the execution window has lapsed.
;; Anyone may call this to keep state consistent.
(define-public (expire-proposal (proposal-id uint))
  (begin
    (match (map-get? proposals proposal-id)
      proposal
        (begin
          (asserts! (is-eq (get state proposal) STATE-PASSED) ERR-BAD-STATE)
          (asserts! (> stacks-block-height (get exec-deadline proposal)) ERR-EXEC-WINDOW-CLOSED)
          (map-set proposals proposal-id
            (merge proposal { state: STATE-EXPIRED })
          )
          (print { event: "proposal-expired", proposal-id: proposal-id, block: stacks-block-height })
          (ok true)
        )
      ERR-NOT-FOUND
    )
  )
)

;; =============================================================================
;; Contract Initialization
;; =============================================================================
;; The deployer (tx-sender) becomes the first chancellor.
;; They are also registered as member #0 so they can vote immediately.

(begin
  (map-set members      (var-get chancellor) true)
  (map-set member-index u0                   (var-get chancellor))
  (var-set member-count u1)
  (print {
    event      : "dao-initialized",
    chancellor : (var-get chancellor),
    block      : stacks-block-height
  })
)
