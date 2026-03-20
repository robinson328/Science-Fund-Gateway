;; Milestone-Gated Research Crowdfund
;; A decentralized protocol enabling scientists and researchers to raise community funding
;; for projects structured around verifiable milestones. Contributors vote to approve each
;; milestone before funds are released to the project creator, ensuring accountability and
;; reducing the risk of misuse. The platform charges a small fee on contributions and
;; supports refunds if a project is cancelled.

(define-constant deployer tx-sender)

(define-constant ERR-UNAUTHORIZED-ACCESS (err u401))
(define-constant ERR-INSUFFICIENT-FUNDS (err u402))
(define-constant ERR-ALREADY-FUNDED (err u409))
(define-constant ERR-PROJECT-EXPIRED (err u410))
(define-constant ERR-INVALID-STATUS (err u411))
(define-constant ERR-MILESTONE-NOT-FOUND (err u412))
(define-constant ERR-MILESTONE-COMPLETED (err u413))
(define-constant ERR-VOTING-IN-PROGRESS (err u414))
(define-constant ERR-DUPLICATE-VOTE (err u415))
(define-constant ERR-INVALID-INPUT-DATA (err u417))
(define-constant ERR-INVALID-AMOUNT (err u400))
(define-constant ERR-PROJECT-NOT-FOUND (err u404))

(define-constant project-status-proposed u0)
(define-constant project-status-active u1)
(define-constant project-status-funded u2)
(define-constant project-status-completed u3)
(define-constant project-status-cancelled u4)

;; How many blocks a milestone vote stays open before it can be finalized
(define-constant milestone-vote-duration-blocks u1008)

;; Auto-incrementing ID counter for new research projects
(define-data-var next-available-project-id uint u1)

;; Fee taken from each contribution, expressed in basis points (250 = 2.5%)
(define-data-var platform-fee-basis-points uint u250)

;; Minimum STX a project must target to be valid
(define-data-var minimum-allowed-funding uint u1000000)

;; Stores all core metadata for each research project
(define-map research-projects
  { project-id: uint }
  {
    creator-principal: principal,
    project-title: (string-ascii 100),
    project-description: (string-ascii 500),
    funding-goal-amount: uint,
    total-funds-raised: uint,
    funding-deadline-block: uint,
    current-project-status: uint,
    research-category: (string-ascii 50),
    block-created-at: uint,
    total-milestone-count: uint,
    approved-milestone-count: uint
  }
)

;; Tracks how much each principal has contributed to a given project
(define-map contributor-project-record
  { project-id: uint, contributor: principal }
  { contributed-amount: uint, contribution-block: uint }
)

;; Stores milestone details and completion state for each project
(define-map project-milestone-registry
  { project-id: uint, milestone-id: uint }
  {
    milestone-title: (string-ascii 100),
    milestone-description: (string-ascii 300),
    release-percentage: uint,
    is-completed: bool,
    completion-block: (optional uint)
  }
)

;; Aggregates lifetime contribution data per contributor wallet
(define-map global-contributor-stats
  { contributor: principal }
  { lifetime-contributed: uint, total-projects-funded: uint }
)

;; Records each contributor's vote on a specific milestone
(define-map milestone-vote-record
  { project-id: uint, milestone-id: uint, voter: principal }
  { vote-in-favor: bool, vote-cast-block: uint }
)

;; Tracks the live tally and state of a milestone vote
(define-map milestone-vote-tally
  { project-id: uint, milestone-id: uint }
  {
    votes-in-favor: uint,
    votes-against: uint,
    vote-close-block: uint,
    total-votes-cast: uint,
    is-vote-active: bool
  }
)

;; Returns true only if the string is non-empty and within the 500-char limit
(define-private (is-valid-long-string (input-string (string-ascii 500)))
  (and (> (len input-string) u0) (<= (len input-string) u500))
)

;; Returns true only if the title string is non-empty and within 100 chars
(define-private (is-valid-title-string (title-string (string-ascii 100)))
  (and (> (len title-string) u0) (<= (len title-string) u100))
)

;; Returns true only if the category string is non-empty and within 50 chars
(define-private (is-valid-category-string (category-string (string-ascii 50)))
  (and (> (len category-string) u0) (<= (len category-string) u50))
)

;; Returns true only if the milestone title is non-empty and within 100 chars
(define-private (is-valid-milestone-title (milestone-title (string-ascii 100)))
  (and (> (len milestone-title) u0) (<= (len milestone-title) u100))
)

;; Returns true only if the milestone description is non-empty and within 300 chars
(define-private (is-valid-milestone-description (milestone-description (string-ascii 300)))
  (and (> (len milestone-description) u0) (<= (len milestone-description) u300))
)

;; Returns true if the milestone-id is within the registered count for the project
(define-private (milestone-exists-for-project (project-id uint) (milestone-id uint))
  (and
    (> milestone-id u0)
    (let ((found-project (get-research-project project-id)))
      (match found-project
        retrieved-project (< milestone-id (+ (get total-milestone-count retrieved-project) u1))
        false
      )
    )
  )
)

;; Fetches the full record for a research project by its ID
(define-read-only (get-research-project (project-id uint))
  (map-get? research-projects { project-id: project-id })
)

;; Fetches the contribution record for a specific funder on a specific project
(define-read-only (get-contributor-project-info (project-id uint) (contributor principal))
  (map-get? contributor-project-record { project-id: project-id, contributor: contributor })
)

;; Fetches the details of a specific milestone within a project
(define-read-only (get-project-milestone (project-id uint) (milestone-id uint))
  (map-get? project-milestone-registry { project-id: project-id, milestone-id: milestone-id })
)

;; Returns aggregated lifetime stats for a contributor; defaults to zero if no history
(define-read-only (get-contributor-lifetime-stats (contributor principal))
  (default-to
    { lifetime-contributed: u0, total-projects-funded: u0 }
    (map-get? global-contributor-stats { contributor: contributor })
  )
)

;; Returns the ID that will be assigned to the next created project
(define-read-only (get-next-available-project-id)
  (var-get next-available-project-id)
)

;; Returns the current platform fee in basis points
(define-read-only (get-platform-fee-basis-points)
  (var-get platform-fee-basis-points)
)

;; Calculates the platform fee for a given contribution amount
(define-read-only (compute-platform-fee (gross-contribution uint))
  (/ (* gross-contribution (var-get platform-fee-basis-points)) u10000)
)

;; Returns the current vote tally and state for a milestone vote
(define-read-only (get-milestone-vote-tally (project-id uint) (milestone-id uint))
  (map-get? milestone-vote-tally { project-id: project-id, milestone-id: milestone-id })
)

;; Returns true if the given voter has already cast a vote on this milestone
(define-read-only (has-contributor-voted (project-id uint) (milestone-id uint) (voter principal))
  (is-some (map-get? milestone-vote-record { project-id: project-id, milestone-id: milestone-id, voter: voter }))
)

;; Returns the current STX balance held in the contract escrow
(define-read-only (get-escrow-balance)
  (stx-get-balance (as-contract tx-sender))
)

;; Creates a new research project with the given metadata and funding parameters
(define-public (create-research-project
  (project-title (string-ascii 100))
  (project-description (string-ascii 500))
  (funding-goal-amount uint)
  (funding-deadline-block uint)
  (research-category (string-ascii 50))
)
  (let
    (
      (new-project-id (var-get next-available-project-id))
    )
    (asserts! (is-valid-title-string project-title) ERR-INVALID-INPUT-DATA)
    (asserts! (is-valid-long-string project-description) ERR-INVALID-INPUT-DATA)
    (asserts! (is-valid-category-string research-category) ERR-INVALID-INPUT-DATA)
    (asserts! (>= funding-goal-amount (var-get minimum-allowed-funding)) ERR-INVALID-AMOUNT)
    (asserts! (> funding-deadline-block stacks-block-height) ERR-INVALID-AMOUNT)

    (map-set research-projects
      { project-id: new-project-id }
      {
        creator-principal: tx-sender,
        project-title: project-title,
        project-description: project-description,
        funding-goal-amount: funding-goal-amount,
        total-funds-raised: u0,
        funding-deadline-block: funding-deadline-block,
        current-project-status: project-status-proposed,
        research-category: research-category,
        block-created-at: stacks-block-height,
        total-milestone-count: u0,
        approved-milestone-count: u0
      }
    )

    (var-set next-available-project-id (+ new-project-id u1))
    (ok new-project-id)
  )
)

;; Adds a deliverable milestone to a proposed project; only the creator may call this
(define-public (add-project-milestone
  (project-id uint)
  (milestone-id uint)
  (milestone-title (string-ascii 100))
  (milestone-description (string-ascii 300))
  (release-percentage uint)
)
  (let
    (
      (project-data (unwrap! (get-research-project project-id) ERR-PROJECT-NOT-FOUND))
    )
    (asserts! (is-valid-milestone-title milestone-title) ERR-INVALID-INPUT-DATA)
    (asserts! (is-valid-milestone-description milestone-description) ERR-INVALID-INPUT-DATA)
    (asserts! (> milestone-id u0) ERR-INVALID-INPUT-DATA)
    (asserts! (<= milestone-id (+ (get total-milestone-count project-data) u1)) ERR-INVALID-INPUT-DATA)
    (asserts! (is-eq tx-sender (get creator-principal project-data)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= release-percentage u100) ERR-INVALID-AMOUNT)
    (asserts! (> release-percentage u0) ERR-INVALID-AMOUNT)
    (asserts! (is-eq (get current-project-status project-data) project-status-proposed) ERR-INVALID-STATUS)
    (asserts! (is-none (get-project-milestone project-id milestone-id)) ERR-INVALID-INPUT-DATA)

    (map-set project-milestone-registry
      { project-id: project-id, milestone-id: milestone-id }
      {
        milestone-title: milestone-title,
        milestone-description: milestone-description,
        release-percentage: release-percentage,
        is-completed: false,
        completion-block: none
      }
    )

    (map-set research-projects
      { project-id: project-id }
      (merge project-data { total-milestone-count: (+ (get total-milestone-count project-data) u1) })
    )

    (ok true)
  )
)

;; Accepts a contribution for a project, deducts the platform fee, and updates funding state
(define-public (contribute-to-project (project-id uint) (gross-contribution-amount uint))
  (let
    (
      (project-data (unwrap! (get-research-project project-id) ERR-PROJECT-NOT-FOUND))
      (platform-fee-amount (compute-platform-fee gross-contribution-amount))
      (net-contribution-amount (- gross-contribution-amount platform-fee-amount))
      (prior-contribution (default-to u0 (get contributed-amount (get-contributor-project-info project-id tx-sender))))
      (contributor-stats (get-contributor-lifetime-stats tx-sender))
    )
    (asserts! (> gross-contribution-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= stacks-block-height (get funding-deadline-block project-data)) ERR-PROJECT-EXPIRED)
    (asserts! (not (is-eq (get current-project-status project-data) project-status-funded)) ERR-ALREADY-FUNDED)
    (asserts! (not (is-eq (get current-project-status project-data) project-status-cancelled)) ERR-INVALID-STATUS)

    ;; Transfer gross amount into contract escrow, then forward fee to deployer
    (try! (stx-transfer? gross-contribution-amount tx-sender (as-contract tx-sender)))
    (try! (as-contract (stx-transfer? platform-fee-amount tx-sender deployer)))

    (let
      (
        (updated-total-raised (+ (get total-funds-raised project-data) net-contribution-amount))
      )
      (map-set research-projects
        { project-id: project-id }
        (merge project-data
          {
            total-funds-raised: updated-total-raised,
            current-project-status: (if (>= updated-total-raised (get funding-goal-amount project-data))
                                      project-status-funded
                                      project-status-active)
          }
        )
      )
    )

    (map-set contributor-project-record
      { project-id: project-id, contributor: tx-sender }
      {
        contributed-amount: (+ prior-contribution net-contribution-amount),
        contribution-block: stacks-block-height
      }
    )

    (map-set global-contributor-stats
      { contributor: tx-sender }
      {
        lifetime-contributed: (+ (get lifetime-contributed contributor-stats) net-contribution-amount),
        total-projects-funded: (if (is-eq prior-contribution u0)
                                 (+ (get total-projects-funded contributor-stats) u1)
                                 (get total-projects-funded contributor-stats))
      }
    )

    (ok net-contribution-amount)
  )
)

;; Opens a voting window for contributors to approve or reject a milestone; any contributor may trigger this
(define-public (open-milestone-vote (project-id uint) (milestone-id uint))
  (let
    (
      (project-data (unwrap! (get-research-project project-id) ERR-PROJECT-NOT-FOUND))
      (milestone-data (unwrap! (get-project-milestone project-id milestone-id) ERR-MILESTONE-NOT-FOUND))
      (caller-contribution (unwrap! (get-contributor-project-info project-id tx-sender) ERR-UNAUTHORIZED-ACCESS))
    )
    (asserts! (> milestone-id u0) ERR-INVALID-INPUT-DATA)
    (asserts! (milestone-exists-for-project project-id milestone-id) ERR-INVALID-INPUT-DATA)
    (asserts! (is-eq (get current-project-status project-data) project-status-funded) ERR-INVALID-STATUS)
    (asserts! (not (get is-completed milestone-data)) ERR-MILESTONE-COMPLETED)
    (asserts! (> (get contributed-amount caller-contribution) u0) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-none (get-milestone-vote-tally project-id milestone-id)) ERR-VOTING-IN-PROGRESS)

    (map-set milestone-vote-tally
      { project-id: project-id, milestone-id: milestone-id }
      {
        votes-in-favor: u0,
        votes-against: u0,
        vote-close-block: (+ stacks-block-height milestone-vote-duration-blocks),
        total-votes-cast: u0,
        is-vote-active: true
      }
    )

    (ok true)
  )
)

;; Records a contributor's yes/no vote on an active milestone approval vote
(define-public (cast-milestone-vote (project-id uint) (milestone-id uint) (vote-in-favor bool))
  (let
    (
      (current-vote-tally (unwrap! (get-milestone-vote-tally project-id milestone-id) ERR-MILESTONE-NOT-FOUND))
      (caller-contribution (unwrap! (get-contributor-project-info project-id tx-sender) ERR-UNAUTHORIZED-ACCESS))
    )
    (asserts! (> milestone-id u0) ERR-INVALID-INPUT-DATA)
    (asserts! (milestone-exists-for-project project-id milestone-id) ERR-INVALID-INPUT-DATA)
    (asserts! (get is-vote-active current-vote-tally) ERR-INVALID-STATUS)
    (asserts! (<= stacks-block-height (get vote-close-block current-vote-tally)) ERR-PROJECT-EXPIRED)
    (asserts! (not (has-contributor-voted project-id milestone-id tx-sender)) ERR-DUPLICATE-VOTE)
    (asserts! (> (get contributed-amount caller-contribution) u0) ERR-UNAUTHORIZED-ACCESS)

    (map-set milestone-vote-record
      { project-id: project-id, milestone-id: milestone-id, voter: tx-sender }
      { vote-in-favor: vote-in-favor, vote-cast-block: stacks-block-height }
    )

    (map-set milestone-vote-tally
      { project-id: project-id, milestone-id: milestone-id }
      (merge current-vote-tally
        {
          votes-in-favor: (if vote-in-favor (+ (get votes-in-favor current-vote-tally) u1) (get votes-in-favor current-vote-tally)),
          votes-against: (if vote-in-favor (get votes-against current-vote-tally) (+ (get votes-against current-vote-tally) u1)),
          total-votes-cast: (+ (get total-votes-cast current-vote-tally) u1)
        }
      )
    )

    (ok true)
  )
)

;; Closes voting after the deadline and, if approved (>50%), marks the milestone complete and releases funds
(define-public (finalize-milestone-vote (project-id uint) (milestone-id uint))
  (let
    (
      (project-data (unwrap! (get-research-project project-id) ERR-PROJECT-NOT-FOUND))
      (milestone-data (unwrap! (get-project-milestone project-id milestone-id) ERR-MILESTONE-NOT-FOUND))
      (final-vote-tally (unwrap! (get-milestone-vote-tally project-id milestone-id) ERR-MILESTONE-NOT-FOUND))
      (total-votes (get total-votes-cast final-vote-tally))
      (favorable-votes (get votes-in-favor final-vote-tally))
      ;; Milestone is approved if more than 50% of votes are in favor
      (is-vote-approved (and (> total-votes u0) (>= (* favorable-votes u100) (* total-votes u51))))
    )
    (asserts! (> milestone-id u0) ERR-INVALID-INPUT-DATA)
    (asserts! (milestone-exists-for-project project-id milestone-id) ERR-INVALID-INPUT-DATA)
    (asserts! (get is-vote-active final-vote-tally) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get vote-close-block final-vote-tally)) ERR-VOTING-IN-PROGRESS)

    ;; Mark the vote as closed regardless of outcome
    (map-set milestone-vote-tally
      { project-id: project-id, milestone-id: milestone-id }
      (merge final-vote-tally { is-vote-active: false })
    )

    (if is-vote-approved
      (begin
        ;; Mark the milestone as completed
        (map-set project-milestone-registry
          { project-id: project-id, milestone-id: milestone-id }
          (merge milestone-data
            {
              is-completed: true,
              completion-block: (some stacks-block-height)
            }
          )
        )

        ;; Increment approved milestones; flip project to completed if all milestones done
        (map-set research-projects
          { project-id: project-id }
          (merge project-data
            {
              approved-milestone-count: (+ (get approved-milestone-count project-data) u1),
              current-project-status: (if (is-eq (+ (get approved-milestone-count project-data) u1) (get total-milestone-count project-data))
                                        project-status-completed
                                        (get current-project-status project-data))
            }
          )
        )

        ;; Release the milestone's proportional share of raised funds to the creator
        (let
          (
            (funds-to-release (/ (* (get total-funds-raised project-data) (get release-percentage milestone-data)) u100))
          )
          (try! (as-contract (stx-transfer? funds-to-release tx-sender (get creator-principal project-data))))
          (ok { approved: true, released: funds-to-release })
        )
      )
      (ok { approved: false, released: u0 })
    )
  )
)

;; Allows the deployer to update the platform fee; capped at 10% (1000 basis points)
(define-public (update-platform-fee (new-fee-basis-points uint))
  (begin
    (asserts! (is-eq tx-sender deployer) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= new-fee-basis-points u1000) ERR-INVALID-AMOUNT)
    (var-set platform-fee-basis-points new-fee-basis-points)
    (ok true)
  )
)

;; Allows the deployer or project creator to cancel a project that has not yet completed
(define-public (cancel-research-project (project-id uint))
  (let
    (
      (project-data (unwrap! (get-research-project project-id) ERR-PROJECT-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender deployer) (is-eq tx-sender (get creator-principal project-data))) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (not (is-eq (get current-project-status project-data) project-status-completed)) ERR-INVALID-STATUS)

    (map-set research-projects
      { project-id: project-id }
      (merge project-data { current-project-status: project-status-cancelled })
    )

    (ok true)
  )
)

;; Allows a contributor to reclaim their net contribution after a project is cancelled
(define-public (claim-contribution-refund (project-id uint))
  (let
    (
      (project-data (unwrap! (get-research-project project-id) ERR-PROJECT-NOT-FOUND))
      (caller-contribution (unwrap! (get-contributor-project-info project-id tx-sender) ERR-UNAUTHORIZED-ACCESS))
      (refundable-amount (get contributed-amount caller-contribution))
    )
    (asserts! (is-eq (get current-project-status project-data) project-status-cancelled) ERR-INVALID-STATUS)
    (asserts! (> refundable-amount u0) ERR-INSUFFICIENT-FUNDS)

    ;; Remove the contribution record to prevent double-claiming
    (map-delete contributor-project-record { project-id: project-id, contributor: tx-sender })

    (try! (as-contract (stx-transfer? refundable-amount tx-sender tx-sender)))

    (ok refundable-amount)
  )
)

;; Allows the deployer to adjust the minimum funding goal; bounded between 1 and 100,000,000 microSTX
(define-public (update-minimum-funding-amount (new-minimum-amount uint))
  (begin
    (asserts! (is-eq tx-sender deployer) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> new-minimum-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= new-minimum-amount u100000000) ERR-INVALID-AMOUNT)
    (var-set minimum-allowed-funding new-minimum-amount)
    (ok true)
  )
)