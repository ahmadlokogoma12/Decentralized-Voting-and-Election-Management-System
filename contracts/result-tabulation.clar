;; Result Tabulation Contract
;; Calculates and manages election results

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-BALLOT-NOT-FOUND (err u401))
(define-constant ERR-RESULTS-NOT-READY (err u402))
(define-constant ERR-RESULTS-ALREADY-FINALIZED (err u403))
(define-constant ERR-INVALID-INPUT (err u404))
(define-constant ERR-CALCULATION-ERROR (err u405))
(define-constant ERR-INSUFFICIENT-VOTES (err u406))

;; Data Variables
(define-data-var total-finalized-elections uint u0)

;; Data Maps
(define-map election-results
  { ballot-id: (string-ascii 64) }
  {
    total-votes: uint,
    winner-candidate-id: (string-ascii 64),
    winner-vote-count: uint,
    finalized-at: uint,
    is-finalized: bool,
    result-hash: (buff 32),
    tabulation-method: (string-ascii 32)
  }
)

(define-map candidate-results
  { ballot-id: (string-ascii 64), candidate-id: (string-ascii 64) }
  {
    vote-count: uint,
    vote-percentage: uint,
    rank: uint,
    is-winner: bool
  }
)

(define-map election-statistics
  { ballot-id: (string-ascii 64) }
  {
    eligible-voters: uint,
    votes-cast: uint,
    turnout-percentage: uint,
    invalid-votes: uint,
    calculated-at: uint
  }
)

(define-map authorized-tabulators
  { tabulator: principal }
  { authorized: bool }
)

(define-map tabulation-logs
  { ballot-id: (string-ascii 64), log-id: uint }
  {
    action: (string-ascii 64),
    performed-by: principal,
    performed-at: uint,
    details: (string-ascii 256)
  }
)

;; Authorization Functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authorized-tabulator)
  (default-to false (get authorized (map-get? authorized-tabulators { tabulator: tx-sender })))
)

;; Administrative Functions
(define-public (add-authorized-tabulator (tabulator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-tabulators { tabulator: tabulator } { authorized: true }))
  )
)

(define-public (remove-authorized-tabulator (tabulator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-delete authorized-tabulators { tabulator: tabulator }))
  )
)

;; Result Calculation Functions
(define-public (calculate-results
  (ballot-id (string-ascii 64))
  (total-votes uint)
  (eligible-voters uint)
  (tabulation-method (string-ascii 32))
)
  (let
    (
      (existing-results (map-get? election-results { ballot-id: ballot-id }))
      (current-block block-height)
    )
    (begin
      (asserts! (or (is-contract-owner) (is-authorized-tabulator)) ERR-NOT-AUTHORIZED)
      (asserts! (> (len ballot-id) u0) ERR-INVALID-INPUT)
      (asserts! (> total-votes u0) ERR-INSUFFICIENT-VOTES)
      (asserts! (>= eligible-voters total-votes) ERR-INVALID-INPUT)

      ;; Check if results are already finalized
      (match existing-results
        results (asserts! (not (get is-finalized results)) ERR-RESULTS-ALREADY-FINALIZED)
        true
      )

      ;; Calculate turnout percentage (multiply by 10000 for precision)
      (let
        (
          (turnout-percentage (if (> eligible-voters u0) (/ (* total-votes u10000) eligible-voters) u0))
        )
        (begin
          ;; Store election statistics
          (map-set election-statistics
            { ballot-id: ballot-id }
            {
              eligible-voters: eligible-voters,
              votes-cast: total-votes,
              turnout-percentage: turnout-percentage,
              invalid-votes: u0,
              calculated-at: current-block
            }
          )

          ;; Log the calculation
          (map-set tabulation-logs
            { ballot-id: ballot-id, log-id: u1 }
            {
              action: "CALCULATE_RESULTS",
              performed-by: tx-sender,
              performed-at: current-block,
              details: "Initial result calculation performed"
            }
          )

          (ok true)
        )
      )
    )
  )
)

(define-public (set-candidate-result
  (ballot-id (string-ascii 64))
  (candidate-id (string-ascii 64))
  (vote-count uint)
  (rank uint)
)
  (let
    (
      (total-votes (default-to u0 (get votes-cast (map-get? election-statistics { ballot-id: ballot-id }))))
      (vote-percentage (if (> total-votes u0) (/ (* vote-count u10000) total-votes) u0))
    )
    (begin
      (asserts! (or (is-contract-owner) (is-authorized-tabulator)) ERR-NOT-AUTHORIZED)
      (asserts! (> (len candidate-id) u0) ERR-INVALID-INPUT)
      (asserts! (> rank u0) ERR-INVALID-INPUT)

      (map-set candidate-results
        { ballot-id: ballot-id, candidate-id: candidate-id }
        {
          vote-count: vote-count,
          vote-percentage: vote-percentage,
          rank: rank,
          is-winner: (is-eq rank u1)
        }
      )
      (ok true)
    )
  )
)

(define-public (finalize-results
  (ballot-id (string-ascii 64))
  (winner-candidate-id (string-ascii 64))
  (winner-vote-count uint)
  (result-hash (buff 32))
)
  (let
    (
      (existing-results (map-get? election-results { ballot-id: ballot-id }))
      (statistics (map-get? election-statistics { ballot-id: ballot-id }))
      (current-block block-height)
    )
    (begin
      (asserts! (or (is-contract-owner) (is-authorized-tabulator)) ERR-NOT-AUTHORIZED)
      (asserts! (is-some statistics) ERR-RESULTS-NOT-READY)
      (asserts! (> (len winner-candidate-id) u0) ERR-INVALID-INPUT)
      (asserts! (> winner-vote-count u0) ERR-INVALID-INPUT)

      ;; Check if already finalized
      (match existing-results
        results (asserts! (not (get is-finalized results)) ERR-RESULTS-ALREADY-FINALIZED)
        true
      )

      (let
        (
          (total-votes (get votes-cast (unwrap-panic statistics)))
        )
        (begin
          ;; Store final results
          (map-set election-results
            { ballot-id: ballot-id }
            {
              total-votes: total-votes,
              winner-candidate-id: winner-candidate-id,
              winner-vote-count: winner-vote-count,
              finalized-at: current-block,
              is-finalized: true,
              result-hash: result-hash,
              tabulation-method: "PLURALITY"
            }
          )

          ;; Update winner status
          (map-set candidate-results
            { ballot-id: ballot-id, candidate-id: winner-candidate-id }
            (merge
              (default-to
                { vote-count: winner-vote-count, vote-percentage: u0, rank: u1, is-winner: true }
                (map-get? candidate-results { ballot-id: ballot-id, candidate-id: winner-candidate-id })
              )
              { is-winner: true, rank: u1 }
            )
          )

          ;; Log finalization
          (map-set tabulation-logs
            { ballot-id: ballot-id, log-id: u2 }
            {
              action: "FINALIZE_RESULTS",
              performed-by: tx-sender,
              performed-at: current-block,
              details: "Election results finalized"
            }
          )

          (var-set total-finalized-elections (+ (var-get total-finalized-elections) u1))
          (ok true)
        )
      )
    )
  )
)

;; Query Functions
(define-read-only (get-election-results (ballot-id (string-ascii 64)))
  (map-get? election-results { ballot-id: ballot-id })
)

(define-read-only (get-candidate-result (ballot-id (string-ascii 64)) (candidate-id (string-ascii 64)))
  (map-get? candidate-results { ballot-id: ballot-id, candidate-id: candidate-id })
)

(define-read-only (get-election-statistics (ballot-id (string-ascii 64)))
  (map-get? election-statistics { ballot-id: ballot-id })
)

(define-read-only (is-election-finalized (ballot-id (string-ascii 64)))
  (match (map-get? election-results { ballot-id: ballot-id })
    results (get is-finalized results)
    false
  )
)

(define-read-only (get-winner (ballot-id (string-ascii 64)))
  (match (map-get? election-results { ballot-id: ballot-id })
    results
      (if (get is-finalized results)
        (some (get winner-candidate-id results))
        none
      )
    none
  )
)

(define-read-only (get-winner-vote-count (ballot-id (string-ascii 64)))
  (match (map-get? election-results { ballot-id: ballot-id })
    results
      (if (get is-finalized results)
        (some (get winner-vote-count results))
        none
      )
    none
  )
)

(define-read-only (get-turnout-percentage (ballot-id (string-ascii 64)))
  (match (map-get? election-statistics { ballot-id: ballot-id })
    stats (some (get turnout-percentage stats))
    none
  )
)

(define-read-only (get-total-finalized-elections)
  (var-get total-finalized-elections)
)

(define-read-only (is-tabulator-authorized (tabulator principal))
  (default-to false (get authorized (map-get? authorized-tabulators { tabulator: tabulator })))
)

;; Verification Functions
(define-read-only (verify-result-hash (ballot-id (string-ascii 64)) (expected-hash (buff 32)))
  (match (map-get? election-results { ballot-id: ballot-id })
    results (is-eq (get result-hash results) expected-hash)
    false
  )
)

(define-read-only (get-tabulation-log (ballot-id (string-ascii 64)) (log-id uint))
  (map-get? tabulation-logs { ballot-id: ballot-id, log-id: log-id })
)

;; Analysis Functions
(define-read-only (get-candidate-vote-percentage (ballot-id (string-ascii 64)) (candidate-id (string-ascii 64)))
  (match (map-get? candidate-results { ballot-id: ballot-id, candidate-id: candidate-id })
    result (some (get vote-percentage result))
    none
  )
)

(define-read-only (get-candidate-rank (ballot-id (string-ascii 64)) (candidate-id (string-ascii 64)))
  (match (map-get? candidate-results { ballot-id: ballot-id, candidate-id: candidate-id })
    result (some (get rank result))
    none
  )
)

(define-read-only (is-candidate-winner (ballot-id (string-ascii 64)) (candidate-id (string-ascii 64)))
  (match (map-get? candidate-results { ballot-id: ballot-id, candidate-id: candidate-id })
    result (get is-winner result)
    false
  )
)
