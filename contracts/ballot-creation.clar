;; Ballot Creation and Distribution Contract
;; Manages election ballots, candidates, and ballot distribution

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-BALLOT-NOT-FOUND (err u201))
(define-constant ERR-BALLOT-ALREADY-EXISTS (err u202))
(define-constant ERR-INVALID-BALLOT-ID (err u203))
(define-constant ERR-BALLOT-CLOSED (err u204))
(define-constant ERR-CANDIDATE-NOT-FOUND (err u205))
(define-constant ERR-CANDIDATE-ALREADY-EXISTS (err u206))
(define-constant ERR-INVALID-INPUT (err u207))
(define-constant ERR-ELECTION-ENDED (err u208))

;; Data Variables
(define-data-var total-ballots uint u0)
(define-data-var total-candidates uint u0)

;; Data Maps
(define-map ballots
  { ballot-id: (string-ascii 64) }
  {
    title: (string-ascii 256),
    description: (string-ascii 512),
    created-at: uint,
    start-time: uint,
    end-time: uint,
    is-active: bool,
    ballot-type: (string-ascii 32),
    creator: principal,
    total-candidates: uint
  }
)

(define-map candidates
  { ballot-id: (string-ascii 64), candidate-id: (string-ascii 64) }
  {
    name: (string-ascii 128),
    description: (string-ascii 256),
    added-at: uint,
    is-active: bool,
    vote-count: uint
  }
)

(define-map ballot-access
  { ballot-id: (string-ascii 64), voter-principal: principal }
  {
    granted-at: uint,
    has-accessed: bool,
    access-hash: (buff 32)
  }
)

(define-map authorized-creators
  { creator: principal }
  { authorized: bool }
)

;; Authorization Functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authorized-creator)
  (default-to false (get authorized (map-get? authorized-creators { creator: tx-sender })))
)

(define-private (is-ballot-creator (ballot-id (string-ascii 64)))
  (match (map-get? ballots { ballot-id: ballot-id })
    ballot-data (is-eq tx-sender (get creator ballot-data))
    false
  )
)

;; Administrative Functions
(define-public (add-authorized-creator (creator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-creators { creator: creator } { authorized: true }))
  )
)

(define-public (remove-authorized-creator (creator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-delete authorized-creators { creator: creator }))
  )
)

;; Ballot Management Functions
(define-public (create-ballot
  (ballot-id (string-ascii 64))
  (title (string-ascii 256))
  (description (string-ascii 512))
  (start-time uint)
  (end-time uint)
  (ballot-type (string-ascii 32))
)
  (let
    (
      (existing-ballot (map-get? ballots { ballot-id: ballot-id }))
      (current-block block-height)
    )
    (begin
      (asserts! (or (is-contract-owner) (is-authorized-creator)) ERR-NOT-AUTHORIZED)
      (asserts! (> (len ballot-id) u0) ERR-INVALID-BALLOT-ID)
      (asserts! (> (len title) u0) ERR-INVALID-INPUT)
      (asserts! (> start-time current-block) ERR-INVALID-INPUT)
      (asserts! (> end-time start-time) ERR-INVALID-INPUT)
      (asserts! (is-none existing-ballot) ERR-BALLOT-ALREADY-EXISTS)

      (map-set ballots
        { ballot-id: ballot-id }
        {
          title: title,
          description: description,
          created-at: current-block,
          start-time: start-time,
          end-time: end-time,
          is-active: true,
          ballot-type: ballot-type,
          creator: tx-sender,
          total-candidates: u0
        }
      )

      (var-set total-ballots (+ (var-get total-ballots) u1))
      (ok true)
    )
  )
)

(define-public (update-ballot-status (ballot-id (string-ascii 64)) (active bool))
  (let
    (
      (ballot-data (map-get? ballots { ballot-id: ballot-id }))
    )
    (begin
      (asserts! (is-some ballot-data) ERR-BALLOT-NOT-FOUND)
      (asserts! (or (is-contract-owner) (is-ballot-creator ballot-id)) ERR-NOT-AUTHORIZED)

      (map-set ballots
        { ballot-id: ballot-id }
        (merge (unwrap-panic ballot-data) { is-active: active })
      )
      (ok true)
    )
  )
)

;; Candidate Management Functions
(define-public (add-candidate
  (ballot-id (string-ascii 64))
  (candidate-id (string-ascii 64))
  (name (string-ascii 128))
  (description (string-ascii 256))
)
  (let
    (
      (ballot-data (map-get? ballots { ballot-id: ballot-id }))
      (existing-candidate (map-get? candidates { ballot-id: ballot-id, candidate-id: candidate-id }))
      (current-block block-height)
    )
    (begin
      (asserts! (is-some ballot-data) ERR-BALLOT-NOT-FOUND)
      (asserts! (or (is-contract-owner) (is-ballot-creator ballot-id)) ERR-NOT-AUTHORIZED)
      (asserts! (> (len candidate-id) u0) ERR-INVALID-INPUT)
      (asserts! (> (len name) u0) ERR-INVALID-INPUT)
      (asserts! (is-none existing-candidate) ERR-CANDIDATE-ALREADY-EXISTS)
      (asserts! (< current-block (get start-time (unwrap-panic ballot-data))) ERR-ELECTION-ENDED)

      (map-set candidates
        { ballot-id: ballot-id, candidate-id: candidate-id }
        {
          name: name,
          description: description,
          added-at: current-block,
          is-active: true,
          vote-count: u0
        }
      )

      (map-set ballots
        { ballot-id: ballot-id }
        (merge (unwrap-panic ballot-data)
          { total-candidates: (+ (get total-candidates (unwrap-panic ballot-data)) u1) }
        )
      )

      (var-set total-candidates (+ (var-get total-candidates) u1))
      (ok true)
    )
  )
)

(define-public (update-candidate-status
  (ballot-id (string-ascii 64))
  (candidate-id (string-ascii 64))
  (active bool)
)
  (let
    (
      (candidate-data (map-get? candidates { ballot-id: ballot-id, candidate-id: candidate-id }))
    )
    (begin
      (asserts! (is-some candidate-data) ERR-CANDIDATE-NOT-FOUND)
      (asserts! (or (is-contract-owner) (is-ballot-creator ballot-id)) ERR-NOT-AUTHORIZED)

      (map-set candidates
        { ballot-id: ballot-id, candidate-id: candidate-id }
        (merge (unwrap-panic candidate-data) { is-active: active })
      )
      (ok true)
    )
  )
)

;; Ballot Access Functions
(define-public (grant-ballot-access
  (ballot-id (string-ascii 64))
  (voter-principal principal)
  (access-hash (buff 32))
)
  (let
    (
      (ballot-data (map-get? ballots { ballot-id: ballot-id }))
      (existing-access (map-get? ballot-access { ballot-id: ballot-id, voter-principal: voter-principal }))
    )
    (begin
      (asserts! (is-some ballot-data) ERR-BALLOT-NOT-FOUND)
      (asserts! (or (is-contract-owner) (is-authorized-creator)) ERR-NOT-AUTHORIZED)
      (asserts! (get is-active (unwrap-panic ballot-data)) ERR-BALLOT-CLOSED)

      (map-set ballot-access
        { ballot-id: ballot-id, voter-principal: voter-principal }
        {
          granted-at: block-height,
          has-accessed: false,
          access-hash: access-hash
        }
      )
      (ok true)
    )
  )
)

(define-public (mark-ballot-accessed (ballot-id (string-ascii 64)))
  (let
    (
      (access-data (map-get? ballot-access { ballot-id: ballot-id, voter-principal: tx-sender }))
    )
    (begin
      (asserts! (is-some access-data) ERR-NOT-AUTHORIZED)

      (map-set ballot-access
        { ballot-id: ballot-id, voter-principal: tx-sender }
        (merge (unwrap-panic access-data) { has-accessed: true })
      )
      (ok true)
    )
  )
)

;; Query Functions
(define-read-only (get-ballot-info (ballot-id (string-ascii 64)))
  (map-get? ballots { ballot-id: ballot-id })
)

(define-read-only (get-candidate-info (ballot-id (string-ascii 64)) (candidate-id (string-ascii 64)))
  (map-get? candidates { ballot-id: ballot-id, candidate-id: candidate-id })
)

(define-read-only (has-ballot-access (ballot-id (string-ascii 64)) (voter-principal principal))
  (is-some (map-get? ballot-access { ballot-id: ballot-id, voter-principal: voter-principal }))
)

(define-read-only (get-ballot-access-info (ballot-id (string-ascii 64)) (voter-principal principal))
  (map-get? ballot-access { ballot-id: ballot-id, voter-principal: voter-principal })
)

(define-read-only (is-ballot-active (ballot-id (string-ascii 64)))
  (match (map-get? ballots { ballot-id: ballot-id })
    ballot-data
      (and
        (get is-active ballot-data)
        (<= (get start-time ballot-data) block-height)
        (>= (get end-time ballot-data) block-height)
      )
    false
  )
)

(define-read-only (get-total-ballots)
  (var-get total-ballots)
)

(define-read-only (get-total-candidates)
  (var-get total-candidates)
)

(define-read-only (is-creator-authorized (creator principal))
  (default-to false (get authorized (map-get? authorized-creators { creator: creator })))
)

;; Verification Functions
(define-read-only (verify-ballot-access (ballot-id (string-ascii 64)) (voter-principal principal) (access-hash (buff 32)))
  (match (map-get? ballot-access { ballot-id: ballot-id, voter-principal: voter-principal })
    access-data (is-eq (get access-hash access-data) access-hash)
    false
  )
)

(define-read-only (get-ballot-time-remaining (ballot-id (string-ascii 64)))
  (match (map-get? ballots { ballot-id: ballot-id })
    ballot-data
      (if (> (get end-time ballot-data) block-height)
        (some (- (get end-time ballot-data) block-height))
        (some u0)
      )
    none
  )
)
