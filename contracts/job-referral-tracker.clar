;; Job Referral Tracker Contract
;; Tracks job referrals and placements, manages referrer rewards, verifies employment outcomes,
;; maintains professional networks, and calculates referral success rates

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_JOB_NOT_FOUND (err u101))
(define-constant ERR_REFERRAL_NOT_FOUND (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_PARAMETERS (err u105))
(define-constant ERR_USER_NOT_FOUND (err u106))

;; Job Status Constants
(define-constant STATUS_OPEN u1)
(define-constant STATUS_FILLED u2)
(define-constant STATUS_CLOSED u3)

;; Referral Status Constants
(define-constant REFERRAL_PENDING u1)
(define-constant REFERRAL_INTERVIEWED u2)
(define-constant REFERRAL_HIRED u3)
(define-constant REFERRAL_REJECTED u4)

;; Data Variables
(define-data-var job-counter uint u0)
(define-data-var referral-counter uint u0)
(define-data-var user-counter uint u0)

;; Data Maps

;; Job Listings Storage
(define-map jobs
  { job-id: uint }
  {
    company: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    requirements: (string-ascii 300),
    salary-min: uint,
    salary-max: uint,
    location: (string-ascii 50),
    remote: bool,
    referral-reward: uint,
    status: uint,
    created-at: uint,
    filled-at: (optional uint)
  }
)

;; Referral Records
(define-map referrals
  { referral-id: uint }
  {
    job-id: uint,
    referrer: principal,
    candidate: principal,
    candidate-name: (string-ascii 50),
    candidate-email: (string-ascii 100),
    candidate-resume: (string-ascii 200),
    status: uint,
    submitted-at: uint,
    interview-date: (optional uint),
    hire-date: (optional uint),
    feedback: (optional (string-ascii 200))
  }
)

;; User Profiles and Network
(define-map user-profiles
  { user: principal }
  {
    name: (string-ascii 50),
    company: (string-ascii 50),
    position: (string-ascii 50),
    industry: (string-ascii 30),
    experience-years: uint,
    total-referrals: uint,
    successful-referrals: uint,
    reputation-score: uint,
    joined-at: uint
  }
)

;; Professional Network Connections
(define-map network-connections
  { user: principal, connection: principal }
  { connected-at: uint, strength: uint }
)

;; Company Profiles
(define-map company-profiles
  { company: principal }
  {
    name: (string-ascii 50),
    industry: (string-ascii 30),
    size: uint,
    total-jobs-posted: uint,
    successful-hires: uint,
    average-time-to-fill: uint,
    created-at: uint
  }
)

;; Job Applications by Referral
(define-map job-referrals
  { job-id: uint, referrer: principal }
  { referral-count: uint }
)

;; Success Rate Tracking
(define-map referrer-stats
  { referrer: principal }
  {
    total-referrals: uint,
    successful-hires: uint,
    total-interviews: uint,
    success-rate: uint,
    average-time-to-hire: uint,
    last-activity: uint
  }
)

;; Private Functions

;; Calculate success rate percentage
(define-private (calculate-success-rate (successful uint) (total uint))
  (if (is-eq total u0)
    u0
    (/ (* successful u100) total)
  )
)

;; Calculate minimum of two values
(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

;; Update referrer statistics
(define-private (update-referrer-stats (referrer principal) (is-successful bool))
  (let
    (
      (current-stats (default-to
        { total-referrals: u0, successful-hires: u0, total-interviews: u0, 
          success-rate: u0, average-time-to-hire: u0, last-activity: u0 }
        (map-get? referrer-stats { referrer: referrer })
      ))
      (new-total (+ (get total-referrals current-stats) u1))
      (new-successful (if is-successful 
        (+ (get successful-hires current-stats) u1)
        (get successful-hires current-stats)
      ))
      (new-rate (calculate-success-rate new-successful new-total))
    )
    (map-set referrer-stats
      { referrer: referrer }
      (merge current-stats {
        total-referrals: new-total,
        successful-hires: new-successful,
        success-rate: new-rate,
        last-activity: block-height
      })
    )
  )
)

;; Validate job parameters
(define-private (validate-job-params (title (string-ascii 100)) (salary-min uint) (salary-max uint))
  (and
    (> (len title) u0)
    (> salary-max u0)
    (>= salary-max salary-min)
  )
)

;; Public Functions

;; Create User Profile
(define-public (create-user-profile
    (name (string-ascii 50))
    (company (string-ascii 50))
    (position (string-ascii 50))
    (industry (string-ascii 30))
    (experience-years uint)
  )
  (let
    (
      (user tx-sender)
    )
    (asserts! (is-none (map-get? user-profiles { user: user })) ERR_ALREADY_EXISTS)
    (asserts! (and (> (len name) u0) (> (len company) u0)) ERR_INVALID_PARAMETERS)
    
    (map-set user-profiles
      { user: user }
      {
        name: name,
        company: company,
        position: position,
        industry: industry,
        experience-years: experience-years,
        total-referrals: u0,
        successful-referrals: u0,
        reputation-score: u50,
        joined-at: block-height
      }
    )
    (var-set user-counter (+ (var-get user-counter) u1))
    (ok u1)
  )
)

;; Post New Job
(define-public (post-job
    (title (string-ascii 100))
    (description (string-ascii 500))
    (requirements (string-ascii 300))
    (salary-min uint)
    (salary-max uint)
    (location (string-ascii 50))
    (remote bool)
    (referral-reward uint)
  )
  (let
    (
      (job-id (+ (var-get job-counter) u1))
      (company tx-sender)
    )
    (asserts! (validate-job-params title salary-min salary-max) ERR_INVALID_PARAMETERS)
    (asserts! (> referral-reward u0) ERR_INVALID_PARAMETERS)
    
    (map-set jobs
      { job-id: job-id }
      {
        company: company,
        title: title,
        description: description,
        requirements: requirements,
        salary-min: salary-min,
        salary-max: salary-max,
        location: location,
        remote: remote,
        referral-reward: referral-reward,
        status: STATUS_OPEN,
        created-at: block-height,
        filled-at: none
      }
    )
    
    ;; Update company profile
    (let
      (
        (company-profile (default-to
          { name: "", industry: "", size: u0, total-jobs-posted: u0,
            successful-hires: u0, average-time-to-fill: u0, created-at: block-height }
          (map-get? company-profiles { company: company })
        ))
      )
      (map-set company-profiles
        { company: company }
        (merge company-profile {
          total-jobs-posted: (+ (get total-jobs-posted company-profile) u1)
        })
      )
    )
    
    (var-set job-counter job-id)
    (ok job-id)
  )
)

;; Submit Referral
(define-public (submit-referral
    (job-id uint)
    (candidate principal)
    (candidate-name (string-ascii 50))
    (candidate-email (string-ascii 100))
    (candidate-resume (string-ascii 200))
  )
  (let
    (
      (referral-id (+ (var-get referral-counter) u1))
      (referrer tx-sender)
      (job (unwrap! (map-get? jobs { job-id: job-id }) ERR_JOB_NOT_FOUND))
    )
    (asserts! (is-eq (get status job) STATUS_OPEN) ERR_INVALID_STATUS)
    (asserts! (and (> (len candidate-name) u0) (> (len candidate-email) u0)) ERR_INVALID_PARAMETERS)
    
    (map-set referrals
      { referral-id: referral-id }
      {
        job-id: job-id,
        referrer: referrer,
        candidate: candidate,
        candidate-name: candidate-name,
        candidate-email: candidate-email,
        candidate-resume: candidate-resume,
        status: REFERRAL_PENDING,
        submitted-at: block-height,
        interview-date: none,
        hire-date: none,
        feedback: none
      }
    )
    
    ;; Update referrer profile
    (let
      (
        (profile (default-to
          { name: "", company: "", position: "", industry: "", experience-years: u0,
            total-referrals: u0, successful-referrals: u0, reputation-score: u50, joined-at: block-height }
          (map-get? user-profiles { user: referrer })
        ))
      )
      (map-set user-profiles
        { user: referrer }
        (merge profile {
          total-referrals: (+ (get total-referrals profile) u1)
        })
      )
    )
    
    (update-referrer-stats referrer false)
    (var-set referral-counter referral-id)
    (ok referral-id)
  )
)

;; Update Referral Status
(define-public (update-referral-status
    (referral-id uint)
    (new-status uint)
    (feedback (optional (string-ascii 200)))
  )
  (let
    (
      (referral (unwrap! (map-get? referrals { referral-id: referral-id }) ERR_REFERRAL_NOT_FOUND))
      (job (unwrap! (map-get? jobs { job-id: (get job-id referral) }) ERR_JOB_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get company job)) ERR_UNAUTHORIZED)
    (asserts! (or (is-eq new-status REFERRAL_INTERVIEWED)
                  (is-eq new-status REFERRAL_HIRED)
                  (is-eq new-status REFERRAL_REJECTED)) ERR_INVALID_STATUS)
    
    (let
      (
        (updated-referral (merge referral {
          status: new-status,
          feedback: feedback,
          interview-date: (if (is-eq new-status REFERRAL_INTERVIEWED) 
            (some block-height) 
            (get interview-date referral)),
          hire-date: (if (is-eq new-status REFERRAL_HIRED) 
            (some block-height) 
            none)
        }))
      )
      (map-set referrals { referral-id: referral-id } updated-referral)
      
      ;; If hired, update statistics
      (if (is-eq new-status REFERRAL_HIRED)
        (begin
          (update-referrer-stats (get referrer referral) true)
          ;; Update user profile
          (let
            (
              (profile (unwrap! (map-get? user-profiles { user: (get referrer referral) }) ERR_USER_NOT_FOUND))
            )
            (map-set user-profiles
              { user: (get referrer referral) }
              (merge profile {
                successful-referrals: (+ (get successful-referrals profile) u1),
                reputation-score: (min-uint u100 (+ (get reputation-score profile) u5))
              })
            )
          )
        )
        true
      )
      
      (ok new-status)
    )
  )
)

;; Close Job Posting
(define-public (close-job (job-id uint) (filled bool))
  (let
    (
      (job (unwrap! (map-get? jobs { job-id: job-id }) ERR_JOB_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get company job)) ERR_UNAUTHORIZED)
    
    (map-set jobs
      { job-id: job-id }
      (merge job {
        status: (if filled STATUS_FILLED STATUS_CLOSED),
        filled-at: (if filled (some block-height) none)
      })
    )
    (ok filled)
  )
)

;; Add Network Connection
(define-public (add-network-connection (connection principal) (strength uint))
  (let
    (
      (user tx-sender)
    )
    (asserts! (not (is-eq user connection)) ERR_INVALID_PARAMETERS)
    (asserts! (<= strength u10) ERR_INVALID_PARAMETERS)
    
    (map-set network-connections
      { user: user, connection: connection }
      { connected-at: block-height, strength: strength }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get Job Details
(define-read-only (get-job (job-id uint))
  (map-get? jobs { job-id: job-id })
)

;; Get Referral Details
(define-read-only (get-referral (referral-id uint))
  (map-get? referrals { referral-id: referral-id })
)

;; Get User Profile
(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

;; Get Referrer Statistics
(define-read-only (get-referrer-stats (referrer principal))
  (map-get? referrer-stats { referrer: referrer })
)

;; Get Network Connection
(define-read-only (get-network-connection (user principal) (connection principal))
  (map-get? network-connections { user: user, connection: connection })
)

;; Get Company Profile
(define-read-only (get-company-profile (company principal))
  (map-get? company-profiles { company: company })
)

;; Get Current Counters
(define-read-only (get-counters)
  {
    jobs: (var-get job-counter),
    referrals: (var-get referral-counter),
    users: (var-get user-counter)
  }
)
