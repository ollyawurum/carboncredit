;; Carbon Credits - Tokenized Environmental Impact Protocol
;; Mint, trade, and retire carbon credits with verifiable environmental impact

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u100))
(define-constant err-insufficient-balance (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-not-found (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-already-retired (err u107))
(define-constant err-invalid-project (err u108))
(define-constant err-paused (err u109))
(define-constant err-max-supply (err u110))

;; Credit Types
(define-constant credit-type-renewable u1)
(define-constant credit-type-reforestation u2)
(define-constant credit-type-efficiency u3)
(define-constant credit-type-capture u4)

;; Verification Levels
(define-constant verification-pending u0)
(define-constant verification-basic u1)
(define-constant verification-standard u2)
(define-constant verification-premium u3)

;; Protocol Parameters
(define-constant min-credits u1)
(define-constant max-credits-per-mint u1000000)
(define-constant trading-fee u25) ;; 0.25% fee
(define-constant verification-fee u10000000) ;; 10 STX
(define-constant retirement-bonus u100) ;; 1% bonus for retiring
(define-constant project-submission-fee u5000000) ;; 5 STX

;; Data Variables
(define-data-var total-credits-minted uint u0)
(define-data-var total-credits-retired uint u0)
(define-data-var total-co2-offset uint u0) ;; in tons
(define-data-var project-counter uint u0)
(define-data-var credit-id-counter uint u0)
(define-data-var trading-volume uint u0)
(define-data-var protocol-fees uint u0)
(define-data-var paused bool false)

;; Projects that generate credits
(define-map projects
    uint ;; project-id
    {
        name: (string-ascii 100),
        description: (string-ascii 500),
        location: (string-ascii 100),
        project-type: uint,
        verification-level: uint,
        credits-issued: uint,
        credits-available: uint,
        max-credits: uint,
        co2-per-credit: uint, ;; tons of CO2 per credit
        owner: principal,
        verifier: (optional principal),
        created-at: uint,
        verified-at: uint,
        active: bool
    }
)

;; Individual credit batches
(define-map credit-batches
    uint ;; batch-id
    {
        project-id: uint,
        amount: uint,
        vintage-year: uint,
        issued-to: principal,
        issued-at: uint,
        retired: bool,
        retired-by: (optional principal),
        retired-at: uint,
        metadata-uri: (string-ascii 200)
    }
)

;; User balances per project
(define-map balances
    { owner: principal, project-id: uint }
    uint
)

;; Marketplace listings
(define-map marketplace
    { seller: principal, project-id: uint }
    {
        amount: uint,
        price-per-credit: uint,
        listed-at: uint,
        active: bool
    }
)

;; Retirement certificates
(define-map retirement-certificates
    { retiree: principal, certificate-id: uint }
    {
        project-id: uint,
        amount: uint,
        co2-offset: uint,
        retired-at: uint,
        purpose: (string-ascii 200),
        certificate-uri: (string-ascii 200)
    }
)

;; User statistics
(define-map user-stats
    principal
    {
        total-purchased: uint,
        total-retired: uint,
        total-co2-offset: uint,
        projects-supported: uint,
        reputation-score: uint
    }
)

;; Verifier registry
(define-map verifiers
    principal
    {
        name: (string-ascii 50),
        verified-projects: uint,
        reputation: uint,
        active: bool
    }
)

;; Private Functions
(define-private (calculate-trading-fee (amount uint))
    (/ (* amount trading-fee) u10000)
)

(define-private (calculate-retirement-bonus (amount uint))
    (/ (* amount retirement-bonus) u10000)
)

(define-private (min (a uint) (b uint))
    (if (< a b) a b)
)

;; Read-Only Functions
(define-read-only (get-project (project-id uint))
    (map-get? projects project-id)
)

(define-read-only (get-credit-batch (batch-id uint))
    (map-get? credit-batches batch-id)
)

(define-read-only (get-balance (owner principal) (project-id uint))
    (default-to u0 (map-get? balances { owner: owner, project-id: project-id }))
)

(define-read-only (get-marketplace-listing (seller principal) (project-id uint))
    (map-get? marketplace { seller: seller, project-id: project-id })
)

(define-read-only (get-user-stats (user principal))
    (default-to
        { total-purchased: u0, total-retired: u0, total-co2-offset: u0, projects-supported: u0, reputation-score: u0 }
        (map-get? user-stats user)
    )
)

(define-read-only (get-total-credits-minted)
    (var-get total-credits-minted)
)

(define-read-only (get-total-credits-retired)
    (var-get total-credits-retired)
)

(define-read-only (get-total-co2-offset)
    (var-get total-co2-offset)
)

(define-read-only (is-verifier (account principal))
    (match (map-get? verifiers account)
        verifier (get active verifier)
        false
    )
)

;; Public Functions

;; Submit a new project for verification
(define-public (submit-project (name (string-ascii 100)) (description (string-ascii 500)) (location (string-ascii 100)) (project-type uint) (max-credits uint) (co2-per-credit uint))
    (let
        (
            (project-id (+ (var-get project-counter) u1))
            (submitter tx-sender)
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (> (len name) u0) err-invalid-amount)
        (asserts! (<= project-type credit-type-capture) err-invalid-project)
        (asserts! (> max-credits u0) err-invalid-amount)
        (asserts! (<= max-credits max-credits-per-mint) err-max-supply)
        (asserts! (>= (stx-get-balance submitter) project-submission-fee) err-insufficient-balance)
        
        ;; Payment for submission
        (try! (stx-transfer? project-submission-fee submitter (as-contract tx-sender)))
        
        ;; Create project
        (map-set projects project-id {
            name: name,
            description: description,
            location: location,
            project-type: project-type,
            verification-level: verification-pending,
            credits-issued: u0,
            credits-available: u0,
            max-credits: max-credits,
            co2-per-credit: co2-per-credit,
            owner: submitter,
            verifier: none,
            created-at: u1,
            verified-at: u0,
            active: false
        })
        
        (var-set project-counter project-id)
        (var-set protocol-fees (+ (var-get protocol-fees) project-submission-fee))
        
        (ok project-id)
    )
)

;; Verify a project (verifiers only)
(define-public (verify-project (project-id uint) (verification-level uint))
    (let
        (
            (verifier tx-sender)
            (project (unwrap! (map-get? projects project-id) err-not-found))
            (verifier-info (unwrap! (map-get? verifiers verifier) err-unauthorized))
        )
        ;; Validations
        (asserts! (get active verifier-info) err-unauthorized)
        (asserts! (<= verification-level verification-premium) err-invalid-amount)
        (asserts! (> verification-level verification-pending) err-invalid-amount)
        
        ;; Update project
        (map-set projects project-id
            (merge project {
                verification-level: verification-level,
                verifier: (some verifier),
                verified-at: u1,
                active: true,
                credits-available: (get max-credits project)
            })
        )
        
        ;; Update verifier stats
        (map-set verifiers verifier
            (merge verifier-info {
                verified-projects: (+ (get verified-projects verifier-info) u1),
                reputation: (+ (get reputation verifier-info) u10)
            })
        )
        
        (ok true)
    )
)

;; Mint carbon credits from verified project
(define-public (mint-credits (project-id uint) (amount uint) (vintage-year uint) (metadata-uri (string-ascii 200)))
    (let
        (
            (minter tx-sender)
            (project (unwrap! (map-get? projects project-id) err-not-found))
            (batch-id (+ (var-get credit-id-counter) u1))
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (is-eq minter (get owner project)) err-unauthorized)
        (asserts! (get active project) err-not-verified)
        (asserts! (> (get verification-level project) verification-pending) err-not-verified)
        (asserts! (>= amount min-credits) err-invalid-amount)
        (asserts! (<= amount (get credits-available project)) err-max-supply)
        
        ;; Create credit batch
        (map-set credit-batches batch-id {
            project-id: project-id,
            amount: amount,
            vintage-year: vintage-year,
            issued-to: minter,
            issued-at: u1,
            retired: false,
            retired-by: none,
            retired-at: u0,
            metadata-uri: metadata-uri
        })
        
        ;; Update balances
        (map-set balances 
            { owner: minter, project-id: project-id }
            (+ (get-balance minter project-id) amount)
        )
        
        ;; Update project
        (map-set projects project-id
            (merge project {
                credits-issued: (+ (get credits-issued project) amount),
                credits-available: (- (get credits-available project) amount)
            })
        )
        
        ;; Update global stats
        (var-set credit-id-counter batch-id)
        (var-set total-credits-minted (+ (var-get total-credits-minted) amount))
        
        (ok batch-id)
    )
)

;; Transfer credits
(define-public (transfer (project-id uint) (amount uint) (recipient principal))
    (let
        (
            (sender tx-sender)
            (sender-balance (get-balance sender project-id))
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (<= amount sender-balance) err-insufficient-balance)
        
        ;; Update balances
        (map-set balances 
            { owner: sender, project-id: project-id }
            (- sender-balance amount)
        )
        
        (map-set balances 
            { owner: recipient, project-id: project-id }
            (+ (get-balance recipient project-id) amount)
        )
        
        (ok true)
    )
)

;; List credits on marketplace
(define-public (list-on-marketplace (project-id uint) (amount uint) (price-per-credit uint))
    (let
        (
            (seller tx-sender)
            (balance (get-balance seller project-id))
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (<= amount balance) err-insufficient-balance)
        (asserts! (> price-per-credit u0) err-invalid-amount)
        
        ;; Create or update listing
        (map-set marketplace
            { seller: seller, project-id: project-id }
            {
                amount: amount,
                price-per-credit: price-per-credit,
                listed-at: u1,
                active: true
            }
        )
        
        (ok true)
    )
)

;; Buy credits from marketplace
(define-public (buy-from-marketplace (seller principal) (project-id uint) (amount uint))
    (let
        (
            (buyer tx-sender)
            (listing (unwrap! (map-get? marketplace { seller: seller, project-id: project-id }) err-not-found))
            (total-price (* amount (get price-per-credit listing)))
            (fee (calculate-trading-fee total-price))
            (seller-proceeds (- total-price fee))
            (seller-balance (get-balance seller project-id))
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (get active listing) err-not-found)
        (asserts! (<= amount (get amount listing)) err-insufficient-balance)
        (asserts! (<= amount seller-balance) err-insufficient-balance)
        (asserts! (>= (stx-get-balance buyer) total-price) err-insufficient-balance)
        
        ;; Payment
        (try! (stx-transfer? seller-proceeds buyer seller))
        (try! (stx-transfer? fee buyer (as-contract tx-sender)))
        
        ;; Transfer credits
        (map-set balances 
            { owner: seller, project-id: project-id }
            (- seller-balance amount)
        )
        
        (map-set balances 
            { owner: buyer, project-id: project-id }
            (+ (get-balance buyer project-id) amount)
        )
        
        ;; Update listing
        (if (is-eq amount (get amount listing))
            ;; Complete purchase - delist
            (map-set marketplace
                { seller: seller, project-id: project-id }
                (merge listing { amount: u0, active: false })
            )
            ;; Partial purchase - update amount
            (map-set marketplace
                { seller: seller, project-id: project-id }
                (merge listing { amount: (- (get amount listing) amount) })
            )
        )
        
        ;; Update stats
        (let
            (
                (buyer-stats (get-user-stats buyer))
            )
            (map-set user-stats buyer
                (merge buyer-stats {
                    total-purchased: (+ (get total-purchased buyer-stats) amount)
                })
            )
        )
        
        ;; Update globals
        (var-set trading-volume (+ (var-get trading-volume) total-price))
        (var-set protocol-fees (+ (var-get protocol-fees) fee))
        
        (ok amount)
    )
)

;; Retire credits (permanent removal for environmental benefit)
(define-public (retire-credits (project-id uint) (amount uint) (purpose (string-ascii 200)))
    (let
        (
            (retiree tx-sender)
            (balance (get-balance retiree project-id))
            (project (unwrap! (map-get? projects project-id) err-not-found))
            (co2-offset (* amount (get co2-per-credit project)))
            (bonus-credits (calculate-retirement-bonus amount))
            (certificate-id (+ (var-get credit-id-counter) u1))
        )
        ;; Validations
        (asserts! (not (var-get paused)) err-paused)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (<= amount balance) err-insufficient-balance)
        
        ;; Burn credits (remove from circulation)
        (map-set balances 
            { owner: retiree, project-id: project-id }
            (- balance amount)
        )
        
        ;; Create retirement certificate
        (map-set retirement-certificates
            { retiree: retiree, certificate-id: certificate-id }
            {
                project-id: project-id,
                amount: amount,
                co2-offset: co2-offset,
                retired-at: u1,
                purpose: purpose,
                certificate-uri: ""
            }
        )
        
        ;; Update user stats with bonus
        (let
            (
                (user-stats-data (get-user-stats retiree))
            )
            (map-set user-stats retiree
                (merge user-stats-data {
                    total-retired: (+ (get total-retired user-stats-data) amount),
                    total-co2-offset: (+ (get total-co2-offset user-stats-data) co2-offset),
                    reputation-score: (+ (get reputation-score user-stats-data) (+ amount bonus-credits))
                })
            )
        )
        
        ;; Update global stats
        (var-set total-credits-retired (+ (var-get total-credits-retired) amount))
        (var-set total-co2-offset (+ (var-get total-co2-offset) co2-offset))
        (var-set credit-id-counter certificate-id)
        
        (ok { certificate-id: certificate-id, co2-offset: co2-offset })
    )
)

;; Cancel marketplace listing
(define-public (cancel-listing (project-id uint))
    (let
        (
            (seller tx-sender)
            (listing (unwrap! (map-get? marketplace { seller: seller, project-id: project-id }) err-not-found))
        )
        ;; Validations
        (asserts! (get active listing) err-not-found)
        
        ;; Cancel listing
        (map-set marketplace
            { seller: seller, project-id: project-id }
            (merge listing { active: false })
        )
        
        (ok true)
    )
)

;; Admin Functions

;; Add verifier
(define-public (add-verifier (verifier principal) (name (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        
        (map-set verifiers verifier {
            name: name,
            verified-projects: u0,
            reputation: u100,
            active: true
        })
        
        (ok true)
    )
)

;; Remove verifier
(define-public (remove-verifier (verifier principal))
    (let
        (
            (verifier-info (unwrap! (map-get? verifiers verifier) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        
        (map-set verifiers verifier
            (merge verifier-info { active: false })
        )
        
        (ok true)
    )
)

;; Pause/Resume protocol
(define-public (set-pause (pause bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (var-set paused pause)
        (ok pause)
    )
)

;; Withdraw protocol fees
(define-public (withdraw-fees (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (asserts! (<= amount (var-get protocol-fees)) err-insufficient-balance)
        
        (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
        (var-set protocol-fees (- (var-get protocol-fees) amount))
        
        (ok amount)
    )
)