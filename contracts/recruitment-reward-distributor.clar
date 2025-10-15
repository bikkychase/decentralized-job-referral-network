;; Recruitment Reward Distributor Contract
;; Distributes tokens to successful referrers, manages company recruitment budgets,
;; handles hiring milestone payments, tracks candidate progress, and optimizes referral matching

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INSUFFICIENT_FUNDS (err u201))
(define-constant ERR_INVALID_AMOUNT (err u202))
(define-constant ERR_BUDGET_NOT_FOUND (err u203))
(define-constant ERR_PAYMENT_NOT_FOUND (err u204))
(define-constant ERR_ALREADY_PAID (err u205))
(define-constant ERR_INVALID_MILESTONE (err u206))
(define-constant ERR_CAMPAIGN_NOT_FOUND (err u207))
(define-constant ERR_INVALID_PARAMETERS (err u208))

;; Milestone Constants
(define-constant MILESTONE_REFERRAL_SUBMITTED u1)
(define-constant MILESTONE_INTERVIEW_SCHEDULED u2)
(define-constant MILESTONE_CANDIDATE_HIRED u3)
(define-constant MILESTONE_RETENTION_30_DAYS u4)
(define-constant MILESTONE_RETENTION_90_DAYS u5)

;; Payment Status Constants
(define-constant PAYMENT_PENDING u1)
(define-constant PAYMENT_PROCESSED u2)
(define-constant PAYMENT_FAILED u3)

;; Token Multiplier (to handle decimals in integer arithmetic)
(define-constant TOKEN_MULTIPLIER u1000000)

;; Data Variables
(define-data-var payment-counter uint u0)
(define-data-var campaign-counter uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% in basis points (250/10000)

;; Data Maps

;; Company Budget Management
(define-map company-budgets
  { company: principal }
  {
    total-budget: uint,
    available-budget: uint,
    spent-budget: uint,
    reserved-budget: uint,
    budget-period-start: uint,
    budget-period-end: uint,
    auto-replenish: bool,
    replenish-amount: uint
  }
)

;; Reward Payment Records
(define-map reward-payments
  { payment-id: uint }
  {
    referrer: principal,
    company: principal,
    job-id: uint,
    referral-id: uint,
    milestone: uint,
    amount: uint,
    status: uint,
    created-at: uint,
    processed-at: (optional uint),
    transaction-hash: (optional (string-ascii 64))
  }
)

;; Milestone Reward Configuration
(define-map milestone-rewards
  { company: principal, milestone: uint }
  {
    reward-amount: uint,
    active: bool,
    bonus-multiplier: uint, ;; e.g., 1500 = 1.5x
    min-requirements: (optional (string-ascii 200))
  }
)

;; Referrer Token Balances
(define-map referrer-balances
  { referrer: principal }
  {
    total-earned: uint,
    available-balance: uint,
    withdrawn: uint,
    pending-rewards: uint,
    last-activity: uint
  }
)

;; Performance Metrics
(define-map referrer-performance
  { referrer: principal }
  {
    total-referrals: uint,
    successful-hires: uint,
    total-earnings: uint,
    average-time-to-hire: uint,
    quality-score: uint,
    tier-level: uint,
    bonus-eligibility: bool
  }
)

;; Company Reward Campaigns
(define-map reward-campaigns
  { campaign-id: uint }
  {
    company: principal,
    name: (string-ascii 50),
    description: (string-ascii 200),
    start-date: uint,
    end-date: uint,
    total-budget: uint,
    spent-budget: uint,
    target-hires: uint,
    current-hires: uint,
    bonus-threshold: uint,
    active: bool
  }
)

;; Automatic Payment Settings
(define-map auto-payment-settings
  { company: principal }
  {
    enabled: bool,
    payment-delay: uint, ;; blocks to wait before auto payment
    max-auto-payment: uint,
    require-verification: bool
  }
)

;; Platform Analytics
(define-map platform-stats
  { period: uint } ;; block height period
  {
    total-payments: uint,
    total-amount: uint,
    active-companies: uint,
    active-referrers: uint,
    average-reward: uint,
    fees-collected: uint
  }
)

;; Private Functions

;; Calculate platform fee
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

;; Calculate minimum of two values
(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

;; Update referrer performance metrics
(define-private (update-referrer-performance (referrer principal) (amount uint) (is-successful-hire bool))
  (let
    (
      (current-perf (default-to
        { total-referrals: u0, successful-hires: u0, total-earnings: u0,
          average-time-to-hire: u0, quality-score: u50, tier-level: u1, bonus-eligibility: false }
        (map-get? referrer-performance { referrer: referrer })
      ))
      (new-earnings (+ (get total-earnings current-perf) amount))
      (new-hires (if is-successful-hire 
        (+ (get successful-hires current-perf) u1)
        (get successful-hires current-perf)
      ))
      (new-tier (calculate-tier-level new-earnings new-hires))
    )
    (map-set referrer-performance
      { referrer: referrer }
      (merge current-perf {
        successful-hires: new-hires,
        total-earnings: new-earnings,
        quality-score: (calculate-quality-score referrer),
        tier-level: new-tier,
        bonus-eligibility: (>= new-tier u3)
      })
    )
  )
)

;; Calculate tier level based on performance
(define-private (calculate-tier-level (earnings uint) (hires uint))
  (if (and (>= earnings u50000) (>= hires u10))
    u5 ;; Platinum
    (if (and (>= earnings u25000) (>= hires u5))
      u4 ;; Gold
      (if (and (>= earnings u10000) (>= hires u3))
        u3 ;; Silver
        (if (and (>= earnings u2500) (>= hires u1))
          u2 ;; Bronze
          u1 ;; Starter
        )
      )
    )
  )
)

;; Calculate quality score (simplified)
(define-private (calculate-quality-score (referrer principal))
  (let
    (
      (perf (default-to 
        { total-referrals: u0, successful-hires: u0, total-earnings: u0,
          average-time-to-hire: u0, quality-score: u50, tier-level: u1, bonus-eligibility: false }
        (map-get? referrer-performance { referrer: referrer })
      ))
      (success-rate (if (> (get total-referrals perf) u0)
        (/ (* (get successful-hires perf) u100) (get total-referrals perf))
        u0
      ))
    )
    (min-uint u100 (+ u25 success-rate)) ;; Base 25 + success rate
  )
)

;; Validate milestone progression
(define-private (validate-milestone (previous-milestone uint) (new-milestone uint))
  (or
    (is-eq new-milestone (+ previous-milestone u1))
    (and (is-eq previous-milestone MILESTONE_CANDIDATE_HIRED)
         (or (is-eq new-milestone MILESTONE_RETENTION_30_DAYS)
             (is-eq new-milestone MILESTONE_RETENTION_90_DAYS))
    )
  )
)

;; Public Functions

;; Setup Company Budget
(define-public (setup-company-budget
    (total-budget uint)
    (budget-period-days uint)
    (auto-replenish bool)
    (replenish-amount uint)
  )
  (let
    (
      (company tx-sender)
      (period-start block-height)
      (period-end (+ block-height (* budget-period-days u144))) ;; ~144 blocks per day
    )
    (asserts! (> total-budget u0) ERR_INVALID_AMOUNT)
    (asserts! (>= budget-period-days u1) ERR_INVALID_PARAMETERS)
    
    (map-set company-budgets
      { company: company }
      {
        total-budget: total-budget,
        available-budget: total-budget,
        spent-budget: u0,
        reserved-budget: u0,
        budget-period-start: period-start,
        budget-period-end: period-end,
        auto-replenish: auto-replenish,
        replenish-amount: replenish-amount
      }
    )
    (ok total-budget)
  )
)

;; Configure Milestone Rewards
(define-public (configure-milestone-reward
    (milestone uint)
    (reward-amount uint)
    (bonus-multiplier uint)
    (requirements (optional (string-ascii 200)))
  )
  (let
    (
      (company tx-sender)
    )
    (asserts! (and (>= milestone MILESTONE_REFERRAL_SUBMITTED)
                   (<= milestone MILESTONE_RETENTION_90_DAYS)) ERR_INVALID_MILESTONE)
    (asserts! (> reward-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= bonus-multiplier u1000) ERR_INVALID_PARAMETERS) ;; At least 1.0x
    
    (map-set milestone-rewards
      { company: company, milestone: milestone }
      {
        reward-amount: reward-amount,
        active: true,
        bonus-multiplier: bonus-multiplier,
        min-requirements: requirements
      }
    )
    (ok milestone)
  )
)

;; Process Milestone Payment
(define-public (process-milestone-payment
    (referrer principal)
    (job-id uint)
    (referral-id uint)
    (milestone uint)
  )
  (let
    (
      (company tx-sender)
      (payment-id (+ (var-get payment-counter) u1))
      (milestone-config (unwrap! (map-get? milestone-rewards { company: company, milestone: milestone }) ERR_INVALID_MILESTONE))
      (company-budget (unwrap! (map-get? company-budgets { company: company }) ERR_BUDGET_NOT_FOUND))
      (base-amount (get reward-amount milestone-config))
      (bonus-multiplier (get bonus-multiplier milestone-config))
      (final-amount (/ (* base-amount bonus-multiplier) u1000))
      (platform-fee (calculate-platform-fee final-amount))
      (net-amount (- final-amount platform-fee))
    )
    (asserts! (get active milestone-config) ERR_INVALID_MILESTONE)
    (asserts! (>= (get available-budget company-budget) final-amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Create payment record
    (map-set reward-payments
      { payment-id: payment-id }
      {
        referrer: referrer,
        company: company,
        job-id: job-id,
        referral-id: referral-id,
        milestone: milestone,
        amount: net-amount,
        status: PAYMENT_PROCESSED,
        created-at: block-height,
        processed-at: (some block-height),
        transaction-hash: none
      }
    )
    
    ;; Update company budget
    (map-set company-budgets
      { company: company }
      (merge company-budget {
        available-budget: (- (get available-budget company-budget) final-amount),
        spent-budget: (+ (get spent-budget company-budget) final-amount)
      })
    )
    
    ;; Update referrer balance
    (let
      (
        (current-balance (default-to
          { total-earned: u0, available-balance: u0, withdrawn: u0, pending-rewards: u0, last-activity: u0 }
          (map-get? referrer-balances { referrer: referrer })
        ))
      )
      (map-set referrer-balances
        { referrer: referrer }
        (merge current-balance {
          total-earned: (+ (get total-earned current-balance) net-amount),
          available-balance: (+ (get available-balance current-balance) net-amount),
          last-activity: block-height
        })
      )
    )
    
    ;; Update performance metrics
    (update-referrer-performance referrer net-amount (is-eq milestone MILESTONE_CANDIDATE_HIRED))
    
    ;; Update global stats
    (var-set payment-counter payment-id)
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) net-amount))
    
    (ok payment-id)
  )
)

;; Withdraw Earned Tokens
(define-public (withdraw-earnings (amount uint))
  (let
    (
      (referrer tx-sender)
      (balance (unwrap! (map-get? referrer-balances { referrer: referrer }) ERR_INVALID_PARAMETERS))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount (get available-balance balance)) ERR_INSUFFICIENT_FUNDS)
    
    (map-set referrer-balances
      { referrer: referrer }
      (merge balance {
        available-balance: (- (get available-balance balance) amount),
        withdrawn: (+ (get withdrawn balance) amount)
      })
    )
    
    ;; In a real implementation, this would transfer actual tokens
    ;; For now, we just update the balance tracking
    (ok amount)
  )
)

;; Create Reward Campaign
(define-public (create-reward-campaign
    (name (string-ascii 50))
    (description (string-ascii 200))
    (duration-days uint)
    (total-budget uint)
    (target-hires uint)
    (bonus-threshold uint)
  )
  (let
    (
      (campaign-id (+ (var-get campaign-counter) u1))
      (company tx-sender)
      (end-date (+ block-height (* duration-days u144)))
    )
    (asserts! (and (> (len name) u0) (> total-budget u0)) ERR_INVALID_PARAMETERS)
    (asserts! (> target-hires u0) ERR_INVALID_PARAMETERS)
    
    (map-set reward-campaigns
      { campaign-id: campaign-id }
      {
        company: company,
        name: name,
        description: description,
        start-date: block-height,
        end-date: end-date,
        total-budget: total-budget,
        spent-budget: u0,
        target-hires: target-hires,
        current-hires: u0,
        bonus-threshold: bonus-threshold,
        active: true
      }
    )
    
    (var-set campaign-counter campaign-id)
    (ok campaign-id)
  )
)

;; Configure Auto Payment Settings
(define-public (configure-auto-payments
    (enabled bool)
    (payment-delay uint)
    (max-auto-payment uint)
    (require-verification bool)
  )
  (let
    (
      (company tx-sender)
    )
    (map-set auto-payment-settings
      { company: company }
      {
        enabled: enabled,
        payment-delay: payment-delay,
        max-auto-payment: max-auto-payment,
        require-verification: require-verification
      }
    )
    (ok enabled)
  )
)

;; Add Budget to Company
(define-public (add-budget (additional-amount uint))
  (let
    (
      (company tx-sender)
      (current-budget (unwrap! (map-get? company-budgets { company: company }) ERR_BUDGET_NOT_FOUND))
    )
    (asserts! (> additional-amount u0) ERR_INVALID_AMOUNT)
    
    (map-set company-budgets
      { company: company }
      (merge current-budget {
        total-budget: (+ (get total-budget current-budget) additional-amount),
        available-budget: (+ (get available-budget current-budget) additional-amount)
      })
    )
    (ok (get available-budget current-budget))
  )
)

;; Read-only Functions

;; Get Company Budget
(define-read-only (get-company-budget (company principal))
  (map-get? company-budgets { company: company })
)

;; Get Payment Details
(define-read-only (get-payment (payment-id uint))
  (map-get? reward-payments { payment-id: payment-id })
)

;; Get Referrer Balance
(define-read-only (get-referrer-balance (referrer principal))
  (map-get? referrer-balances { referrer: referrer })
)

;; Get Referrer Performance
(define-read-only (get-referrer-performance (referrer principal))
  (map-get? referrer-performance { referrer: referrer })
)

;; Get Milestone Reward Config
(define-read-only (get-milestone-reward (company principal) (milestone uint))
  (map-get? milestone-rewards { company: company, milestone: milestone })
)

;; Get Campaign Details
(define-read-only (get-campaign (campaign-id uint))
  (map-get? reward-campaigns { campaign-id: campaign-id })
)

;; Get Auto Payment Settings
(define-read-only (get-auto-payment-settings (company principal))
  (map-get? auto-payment-settings { company: company })
)

;; Get Platform Statistics
(define-read-only (get-platform-stats)
  {
    total-payments: (var-get payment-counter),
    total-distributed: (var-get total-rewards-distributed),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Get Current Counters
(define-read-only (get-counters)
  {
    payments: (var-get payment-counter),
    campaigns: (var-get campaign-counter)
  }
)
