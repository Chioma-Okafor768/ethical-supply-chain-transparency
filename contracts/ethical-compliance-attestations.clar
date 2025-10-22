;; title: ethical-compliance-attestations
;; version: 1.0.0
;; summary: Stores verified ethical certifications from authorized auditors
;; description: Manages certifications for fair labour, environmental standards,
;;              organic status, and other ethical claims with auditor verification.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-score (err u203))
(define-constant err-already-exists (err u204))
(define-constant err-expired (err u205))
(define-constant err-invalid-auditor (err u206))

;; data vars
(define-data-var certification-nonce uint u0)
(define-data-var auditor-nonce uint u0)
(define-data-var inspection-nonce uint u0)
(define-data-var feedback-nonce uint u0)

;; data maps
(define-map certifications
  { cert-id: uint }
  {
    organization: principal,
    cert-type: (string-ascii 50),
    cert-name: (string-ascii 100),
    auditor: principal,
    issue-date: uint,
    expiry-date: uint,
    status: (string-ascii 20),
    compliance-score: uint,
    cert-document-hash: (buff 32),
    last-updated: uint
  }
)

(define-map authorized-auditors
  { auditor: principal }
  {
    auditor-name: (string-ascii 100),
    accreditation: (string-ascii 100),
    specializations: (list 5 (string-ascii 50)),
    authorized: bool,
    authorized-at: uint,
    certifications-issued: uint
  }
)

(define-map inspections
  { inspection-id: uint }
  {
    organization: principal,
    auditor: principal,
    inspection-type: (string-ascii 50),
    scheduled-date: uint,
    completed-date: uint,
    findings: (string-ascii 500),
    violations-found: uint,
    remediation-required: bool,
    remediation-deadline: uint,
    status: (string-ascii 20)
  }
)

(define-map worker-feedback
  { feedback-id: uint }
  {
    organization: principal,
    feedback-type: (string-ascii 50),
    rating: uint,
    comments: (string-ascii 500),
    anonymous: bool,
    submitted-at: uint,
    verified: bool
  }
)

(define-map community-reports
  { report-id: uint }
  {
    organization: principal,
    reporter: principal,
    report-category: (string-ascii 50),
    severity: uint,
    description: (string-ascii 500),
    evidence-hash: (buff 32),
    reported-at: uint,
    status: (string-ascii 20),
    investigated: bool
  }
)

(define-map ethics-ratings
  { organization: principal }
  {
    overall-score: uint,
    labour-score: uint,
    environmental-score: uint,
    transparency-score: uint,
    total-certifications: uint,
    active-violations: uint,
    worker-feedback-count: uint,
    community-reports-count: uint,
    last-calculated: uint
  }
)

(define-map organization-certifications
  { organization: principal, index: uint }
  { cert-id: uint }
)

(define-map organization-cert-count
  { organization: principal }
  { count: uint }
)

(define-map remediation-tracking
  { inspection-id: uint }
  {
    completed: bool,
    completion-date: uint,
    verification-notes: (string-ascii 500),
    verified-by: principal
  }
)

;; private functions
(define-private (is-authorized-auditor (auditor principal))
  (match (map-get? authorized-auditors { auditor: auditor })
    auditor-data (get authorized auditor-data)
    false
  )
)

(define-private (calculate-overall-score (labour uint) (environmental uint) (transparency uint))
  (/ (+ (+ labour environmental) transparency) u3)
)

;; public functions
(define-public (register-auditor
  (auditor principal)
  (auditor-name (string-ascii 100))
  (accreditation (string-ascii 100))
  (specializations (list 5 (string-ascii 50)))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-auditors
      { auditor: auditor }
      {
        auditor-name: auditor-name,
        accreditation: accreditation,
        specializations: specializations,
        authorized: true,
        authorized-at: stacks-block-height,
        certifications-issued: u0
      }
    ))
  )
)

(define-public (revoke-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? authorized-auditors { auditor: auditor })
      auditor-data
        (ok (map-set authorized-auditors
          { auditor: auditor }
          (merge auditor-data { authorized: false })
        ))
      err-not-found
    )
  )
)

(define-public (issue-certification
  (organization principal)
  (cert-type (string-ascii 50))
  (cert-name (string-ascii 100))
  (expiry-date uint)
  (compliance-score uint)
  (cert-document-hash (buff 32))
)
  (let
    (
      (cert-id (var-get certification-nonce))
      (auditor-data (unwrap! (map-get? authorized-auditors { auditor: tx-sender }) err-invalid-auditor))
      (org-cert-count-data (default-to { count: u0 } (map-get? organization-cert-count { organization: organization })))
      (current-count (get count org-cert-count-data))
    )
    (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
    (asserts! (<= compliance-score u100) err-invalid-score)
    (asserts! (> expiry-date stacks-block-height) err-expired)
    (map-set certifications
      { cert-id: cert-id }
      {
        organization: organization,
        cert-type: cert-type,
        cert-name: cert-name,
        auditor: tx-sender,
        issue-date: stacks-block-height,
        expiry-date: expiry-date,
        status: "active",
        compliance-score: compliance-score,
        cert-document-hash: cert-document-hash,
        last-updated: stacks-block-height
      }
    )
    (map-set organization-certifications
      { organization: organization, index: current-count }
      { cert-id: cert-id }
    )
    (map-set organization-cert-count
      { organization: organization }
      { count: (+ current-count u1) }
    )
    (map-set authorized-auditors
      { auditor: tx-sender }
      (merge auditor-data { certifications-issued: (+ (get certifications-issued auditor-data) u1) })
    )
    (var-set certification-nonce (+ cert-id u1))
    (ok cert-id)
  )
)

(define-public (schedule-inspection
  (organization principal)
  (inspection-type (string-ascii 50))
  (scheduled-date uint)
  (remediation-deadline uint)
)
  (let
    (
      (inspection-id (var-get inspection-nonce))
    )
    (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
    (map-set inspections
      { inspection-id: inspection-id }
      {
        organization: organization,
        auditor: tx-sender,
        inspection-type: inspection-type,
        scheduled-date: scheduled-date,
        completed-date: u0,
        findings: "",
        violations-found: u0,
        remediation-required: false,
        remediation-deadline: remediation-deadline,
        status: "scheduled"
      }
    )
    (var-set inspection-nonce (+ inspection-id u1))
    (ok inspection-id)
  )
)

(define-public (complete-inspection
  (inspection-id uint)
  (findings (string-ascii 500))
  (violations-found uint)
  (remediation-required bool)
)
  (let
    (
      (inspection-data (unwrap! (map-get? inspections { inspection-id: inspection-id }) err-not-found))
    )
    (asserts! (is-eq (get auditor inspection-data) tx-sender) err-unauthorized)
    (ok (map-set inspections
      { inspection-id: inspection-id }
      (merge inspection-data {
        completed-date: stacks-block-height,
        findings: findings,
        violations-found: violations-found,
        remediation-required: remediation-required,
        status: "completed"
      })
    ))
  )
)

(define-public (submit-worker-feedback
  (organization principal)
  (feedback-type (string-ascii 50))
  (rating uint)
  (comments (string-ascii 500))
  (anonymous bool)
)
  (let
    (
      (feedback-id (var-get feedback-nonce))
    )
    (asserts! (<= rating u5) err-invalid-score)
    (map-set worker-feedback
      { feedback-id: feedback-id }
      {
        organization: organization,
        feedback-type: feedback-type,
        rating: rating,
        comments: comments,
        anonymous: anonymous,
        submitted-at: stacks-block-height,
        verified: false
      }
    )
    (var-set feedback-nonce (+ feedback-id u1))
    (ok feedback-id)
  )
)

(define-public (submit-community-report
  (organization principal)
  (report-category (string-ascii 50))
  (severity uint)
  (description (string-ascii 500))
  (evidence-hash (buff 32))
)
  (let
    (
      (report-id (var-get feedback-nonce))
    )
    (asserts! (<= severity u5) err-invalid-score)
    (map-set community-reports
      { report-id: report-id }
      {
        organization: organization,
        reporter: tx-sender,
        report-category: report-category,
        severity: severity,
        description: description,
        evidence-hash: evidence-hash,
        reported-at: stacks-block-height,
        status: "pending",
        investigated: false
      }
    )
    (ok report-id)
  )
)

(define-public (update-ethics-rating
  (organization principal)
  (labour-score uint)
  (environmental-score uint)
  (transparency-score uint)
  (total-certifications uint)
  (active-violations uint)
  (worker-feedback-count uint)
  (community-reports-count uint)
)
  (let
    (
      (overall (calculate-overall-score labour-score environmental-score transparency-score))
    )
    (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
    (asserts! (<= labour-score u100) err-invalid-score)
    (asserts! (<= environmental-score u100) err-invalid-score)
    (asserts! (<= transparency-score u100) err-invalid-score)
    (ok (map-set ethics-ratings
      { organization: organization }
      {
        overall-score: overall,
        labour-score: labour-score,
        environmental-score: environmental-score,
        transparency-score: transparency-score,
        total-certifications: total-certifications,
        active-violations: active-violations,
        worker-feedback-count: worker-feedback-count,
        community-reports-count: community-reports-count,
        last-calculated: stacks-block-height
      }
    ))
  )
)

(define-public (revoke-certification (cert-id uint))
  (let
    (
      (cert-data (unwrap! (map-get? certifications { cert-id: cert-id }) err-not-found))
    )
    (asserts! (is-eq (get auditor cert-data) tx-sender) err-unauthorized)
    (ok (map-set certifications
      { cert-id: cert-id }
      (merge cert-data {
        status: "revoked",
        last-updated: stacks-block-height
      })
    ))
  )
)

;; read only functions
(define-read-only (get-certification (cert-id uint))
  (map-get? certifications { cert-id: cert-id })
)

(define-read-only (get-auditor-info (auditor principal))
  (map-get? authorized-auditors { auditor: auditor })
)

(define-read-only (get-inspection (inspection-id uint))
  (map-get? inspections { inspection-id: inspection-id })
)

(define-read-only (get-worker-feedback (feedback-id uint))
  (map-get? worker-feedback { feedback-id: feedback-id })
)

(define-read-only (get-community-report (report-id uint))
  (map-get? community-reports { report-id: report-id })
)

(define-read-only (get-ethics-rating (organization principal))
  (map-get? ethics-ratings { organization: organization })
)

(define-read-only (get-organization-certification-by-index (organization principal) (index uint))
  (match (map-get? organization-certifications { organization: organization, index: index })
    cert-data (map-get? certifications { cert-id: (get cert-id cert-data) })
    none
  )
)

(define-read-only (get-organization-cert-count (organization principal))
  (default-to { count: u0 } (map-get? organization-cert-count { organization: organization }))
)

(define-read-only (get-remediation-status (inspection-id uint))
  (map-get? remediation-tracking { inspection-id: inspection-id })
)

(define-read-only (get-current-certification-nonce)
  (var-get certification-nonce)
)

(define-read-only (get-current-inspection-nonce)
  (var-get inspection-nonce)
)

(define-read-only (get-current-feedback-nonce)
  (var-get feedback-nonce)
)

