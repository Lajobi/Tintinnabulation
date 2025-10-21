;; Tintinnabulation - P2P Lending Marketplace with Credit Scoring
;; A complete decentralized peer-to-peer lending platform with dynamic credit scoring,
;; collateralization, liquidation mechanisms, and marketplace features

;; ============================================================================
;; Constants - Error Codes
;; ============================================================================

(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-LOAN-NOT-FOUND (err u102))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u103))
(define-constant ERR-LOAN-NOT-ACTIVE (err u104))
(define-constant ERR-ALREADY-FUNDED (err u105))
(define-constant ERR-INSUFFICIENT-BALANCE (err u106))
(define-constant ERR-INVALID-PARAMS (err u107))
(define-constant ERR-LIQUIDATION-NOT-ALLOWED (err u108))
(define-constant ERR-ALREADY-REPAID (err u109))
(define-constant ERR-CREDIT-TOO-LOW (err u110))

;; ============================================================================
;; Constants - Configuration
;; ============================================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE-BPS u100) ;; 1% platform fee
(define-constant MIN-COLLATERAL-RATIO u15000) ;; 150%
(define-constant LIQUIDATION-THRESHOLD u12000) ;; 120%
(define-constant LIQUIDATION-BONUS-BPS u500) ;; 5%
(define-constant MAX-INTEREST-RATE u5000) ;; 50% max annual
(define-constant MIN-LOAN-AMOUNT u1000000) ;; 1 STX
(define-constant MAX-LOAN-DURATION u52560) ;; ~1 year in blocks
(define-constant BASIS-POINTS u10000)
(define-constant BLOCKS-PER-YEAR u52560)

;; Credit score constants
(define-constant MIN-CREDIT-SCORE u30000) ;; 300.00
(define-constant MAX-CREDIT-SCORE u85000) ;; 850.00
(define-constant DEFAULT-CREDIT-SCORE u60000) ;; 600.00

;; Loan status
(define-constant STATUS-REQUESTED u1)
(define-constant STATUS-ACTIVE u2)
(define-constant STATUS-REPAID u3)
(define-constant STATUS-DEFAULTED u4)
(define-constant STATUS-LIQUIDATED u5)

;; ============================================================================
;; Data Variables
;; ============================================================================

(define-data-var loan-nonce uint u0)
(define-data-var offer-nonce uint u0)
(define-data-var total-volume uint u0)
(define-data-var total-defaults uint u0)
(define-data-var protocol-treasury uint u0)
(define-data-var paused bool false)

;; ============================================================================
;; Data Maps
;; ============================================================================

(define-map loans
    { loan-id: uint }
    {
        borrower: principal,
        lender: (optional principal),
        amount: uint,
        collateral: uint,
        interest-rate: uint,
        duration: uint,
        start-block: uint,
        end-block: uint,
        amount-repaid: uint,
        status: uint
    }
)

(define-map credit-scores
    { user: principal }
    {
        score: uint,
        loans-taken: uint,
        loans-repaid: uint,
        loans-defaulted: uint,
        total-borrowed: uint,
        total-repaid: uint
    }
)

(define-map user-reputation
    { user: principal }
    {
        total-lent: uint,
        total-earned: uint,
        active-loans: uint
    }
)

(define-map loan-offers
    { offer-id: uint }
    {
        lender: principal,
        max-amount: uint,
        interest-rate: uint,
        max-duration: uint,
        min-credit-score: uint,
        min-collateral-ratio: uint,
        active: bool
    }
)

;; ============================================================================
;; Private Helper Functions
;; ============================================================================

(define-private (calculate-interest (principal-amount uint) (interest-rate uint) (duration uint))
    (/ (* (* principal-amount interest-rate) duration) (* BASIS-POINTS BLOCKS-PER-YEAR))
)

(define-private (calculate-total-repayment (principal-amount uint) (interest-rate uint) (duration uint))
    (+ principal-amount (calculate-interest principal-amount interest-rate duration))
)

(define-private (calculate-collateral-ratio (collateral uint) (loan-amount uint))
    (if (is-eq loan-amount u0)
        u0
        (/ (* collateral BASIS-POINTS) loan-amount)
    )
)

(define-private (get-or-create-credit-score (user principal))
    (default-to
        { score: DEFAULT-CREDIT-SCORE, loans-taken: u0, loans-repaid: u0, 
          loans-defaulted: u0, total-borrowed: u0, total-repaid: u0 }
        (map-get? credit-scores { user: user })
    )
)

(define-private (update-credit-score-repay (user principal) (amount uint) (on-time bool))
    (let
        (
            (current (get-or-create-credit-score user))
            (adjustment (if on-time u2000 u500))
            (raw-score (+ (get score current) adjustment))
            (new-score (if (> raw-score MAX-CREDIT-SCORE) MAX-CREDIT-SCORE raw-score))
        )
        (map-set credit-scores
            { user: user }
            (merge current {
                score: new-score,
                loans-repaid: (+ (get loans-repaid current) u1),
                total-repaid: (+ (get total-repaid current) amount)
            })
        )
    )
)

(define-private (update-credit-score-default (user principal))
    (let
        (
            (current (get-or-create-credit-score user))
            (current-score (get score current))
            (raw-score (if (> current-score u10000) (- current-score u10000) u0))
            (new-score (if (< raw-score MIN-CREDIT-SCORE) MIN-CREDIT-SCORE raw-score))
        )
        (map-set credit-scores
            { user: user }
            (merge current {
                score: new-score,
                loans-defaulted: (+ (get loans-defaulted current) u1)
            })
        )
    )
)

;; ============================================================================
;; Public Functions - Core Lending
;; ============================================================================

(define-public (request-loan (amount uint) (collateral uint) (interest-rate uint) (duration uint))
    (let
        (
            (loan-id (var-get loan-nonce))
            (collateral-ratio (calculate-collateral-ratio collateral amount))
            (borrower-score (get score (get-or-create-credit-score tx-sender)))
        )
        ;; Validations
        (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
        (asserts! (>= amount MIN-LOAN-AMOUNT) ERR-INVALID-AMOUNT)
        (asserts! (<= duration MAX-LOAN-DURATION) ERR-INVALID-PARAMS)
        (asserts! (<= interest-rate MAX-INTEREST-RATE) ERR-INVALID-PARAMS)
        (asserts! (>= collateral-ratio MIN-COLLATERAL-RATIO) ERR-INSUFFICIENT-COLLATERAL)
        (asserts! (>= borrower-score MIN-CREDIT-SCORE) ERR-CREDIT-TOO-LOW)
        
        ;; Transfer collateral
        (try! (stx-transfer? collateral tx-sender (as-contract tx-sender)))
        
        ;; Create loan
        (map-set loans
            { loan-id: loan-id }
            {
                borrower: tx-sender,
                lender: none,
                amount: amount,
                collateral: collateral,
                interest-rate: interest-rate,
                duration: duration,
                start-block: u0,
                end-block: u0,
                amount-repaid: u0,
                status: STATUS-REQUESTED
            }
        )
        
        ;; Update credit score
        (let ((current (get-or-create-credit-score tx-sender)))
            (map-set credit-scores
                { user: tx-sender }
                (merge current {
                    loans-taken: (+ (get loans-taken current) u1),
                    total-borrowed: (+ (get total-borrowed current) amount)
                })
            )
        )
        
        (var-set loan-nonce (+ loan-id u1))
        (ok loan-id)
    )
)

(define-public (fund-loan (loan-id uint))
    (let
        (
            (loan (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
            (loan-amount (get amount loan))
            (platform-fee (/ (* loan-amount PLATFORM-FEE-BPS) BASIS-POINTS))
            (net-amount (- loan-amount platform-fee))
        )
        ;; Validations
        (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status loan) STATUS-REQUESTED) ERR-ALREADY-FUNDED)
        (asserts! (not (is-eq tx-sender (get borrower loan))) ERR-NOT-AUTHORIZED)
        
        ;; Transfer funds
        (try! (stx-transfer? platform-fee tx-sender (as-contract tx-sender)))
        (try! (stx-transfer? net-amount tx-sender (get borrower loan)))
        
        ;; Update loan
        (map-set loans
            { loan-id: loan-id }
            (merge loan {
                lender: (some tx-sender),
                status: STATUS-ACTIVE,
                start-block: stacks-block-height,
                end-block: (+ stacks-block-height (get duration loan))
            })
        )
        
        ;; Update lender reputation
        (let ((rep (default-to { total-lent: u0, total-earned: u0, active-loans: u0 }
                    (map-get? user-reputation { user: tx-sender }))))
            (map-set user-reputation
                { user: tx-sender }
                {
                    total-lent: (+ (get total-lent rep) loan-amount),
                    total-earned: (get total-earned rep),
                    active-loans: (+ (get active-loans rep) u1)
                })
        )
        
        ;; Update globals
        (var-set protocol-treasury (+ (var-get protocol-treasury) platform-fee))
        (var-set total-volume (+ (var-get total-volume) loan-amount))
        
        (ok true)
    )
)

(define-public (repay-loan (loan-id uint))
    (let
        (
            (loan (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
            (lender (unwrap! (get lender loan) ERR-LOAN-NOT-ACTIVE))
            (total-repayment (calculate-total-repayment 
                (get amount loan) 
                (get interest-rate loan) 
                (get duration loan)))
            (on-time (<= stacks-block-height (get end-block loan)))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get borrower loan)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status loan) STATUS-ACTIVE) ERR-LOAN-NOT-ACTIVE)
        
        ;; Transfer repayment
        (try! (stx-transfer? total-repayment tx-sender lender))
        
        ;; Return collateral
        (try! (as-contract (stx-transfer? (get collateral loan) tx-sender (get borrower loan))))
        
        ;; Update loan
        (map-set loans
            { loan-id: loan-id }
            (merge loan {
                amount-repaid: total-repayment,
                status: STATUS-REPAID
            })
        )
        
        ;; Update credit score
        (update-credit-score-repay tx-sender total-repayment on-time)
        
        ;; Update lender reputation
        (let ((rep (default-to { total-lent: u0, total-earned: u0, active-loans: u0 }
                    (map-get? user-reputation { user: lender }))))
            (map-set user-reputation
                { user: lender }
                {
                    total-lent: (get total-lent rep),
                    total-earned: (+ (get total-earned rep) (- total-repayment (get amount loan))),
                    active-loans: (- (get active-loans rep) u1)
                })
        )
        
        (ok total-repayment)
    )
)

(define-public (liquidate-loan (loan-id uint))
    (let
        (
            (loan (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
            (lender (unwrap! (get lender loan) ERR-LOAN-NOT-ACTIVE))
            (collateral-ratio (calculate-collateral-ratio (get collateral loan) (get amount loan)))
            (bonus (/ (* (get collateral loan) LIQUIDATION-BONUS-BPS) BASIS-POINTS))
            (lender-amount (- (get collateral loan) bonus))
        )
        ;; Validations
        (asserts! (is-eq (get status loan) STATUS-ACTIVE) ERR-LOAN-NOT-ACTIVE)
        (asserts! (or
            (< collateral-ratio LIQUIDATION-THRESHOLD)
            (> stacks-block-height (get end-block loan))
        ) ERR-LIQUIDATION-NOT-ALLOWED)
        
        ;; Transfer collateral
        (try! (as-contract (stx-transfer? lender-amount tx-sender lender)))
        (try! (as-contract (stx-transfer? bonus tx-sender tx-sender)))
        
        ;; Update loan
        (map-set loans
            { loan-id: loan-id }
            (merge loan { status: STATUS-LIQUIDATED })
        )
        
        ;; Update credit score (penalty)
        (update-credit-score-default (get borrower loan))
        
        ;; Update lender reputation
        (let ((rep (default-to { total-lent: u0, total-earned: u0, active-loans: u0 }
                    (map-get? user-reputation { user: lender }))))
            (map-set user-reputation
                { user: lender }
                (merge rep { active-loans: (- (get active-loans rep) u1) })
            )
        )
        
        ;; Update globals
        (var-set total-defaults (+ (var-get total-defaults) u1))
        
        (ok true)
    )
)

;; ============================================================================
;; Public Functions - Marketplace
;; ============================================================================

(define-public (create-loan-offer 
    (max-amount uint) 
    (interest-rate uint) 
    (max-duration uint) 
    (min-credit-score uint)
    (min-collateral-ratio uint))
    (let ((offer-id (var-get offer-nonce)))
        (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
        (asserts! (>= max-amount MIN-LOAN-AMOUNT) ERR-INVALID-AMOUNT)
        (asserts! (<= interest-rate MAX-INTEREST-RATE) ERR-INVALID-PARAMS)
        (asserts! (>= min-collateral-ratio MIN-COLLATERAL-RATIO) ERR-INVALID-PARAMS)
        
        (map-set loan-offers
            { offer-id: offer-id }
            {
                lender: tx-sender,
                max-amount: max-amount,
                interest-rate: interest-rate,
                max-duration: max-duration,
                min-credit-score: min-credit-score,
                min-collateral-ratio: min-collateral-ratio,
                active: true
            }
        )
        
        (var-set offer-nonce (+ offer-id u1))
        (ok offer-id)
    )
)

(define-public (cancel-loan-offer (offer-id uint))
    (let ((offer (unwrap! (map-get? loan-offers { offer-id: offer-id }) ERR-LOAN-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get lender offer)) ERR-NOT-AUTHORIZED)
        (asserts! (get active offer) ERR-LOAN-NOT-ACTIVE)
        
        (map-set loan-offers
            { offer-id: offer-id }
            (merge offer { active: false })
        )
        (ok true)
    )
)

(define-public (accept-loan-offer (offer-id uint) (loan-id uint))
    (let
        (
            (offer (unwrap! (map-get? loan-offers { offer-id: offer-id }) ERR-LOAN-NOT-FOUND))
            (loan (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
            (borrower-score (get score (get-or-create-credit-score (get borrower loan))))
            (collateral-ratio (calculate-collateral-ratio (get collateral loan) (get amount loan)))
            (loan-amount (get amount loan))
            (platform-fee (/ (* loan-amount PLATFORM-FEE-BPS) BASIS-POINTS))
            (net-amount (- loan-amount platform-fee))
        )
        ;; Validations
        (asserts! (get active offer) ERR-LOAN-NOT-ACTIVE)
        (asserts! (is-eq (get status loan) STATUS-REQUESTED) ERR-ALREADY-FUNDED)
        (asserts! (<= loan-amount (get max-amount offer)) ERR-INVALID-AMOUNT)
        (asserts! (<= (get duration loan) (get max-duration offer)) ERR-INVALID-PARAMS)
        (asserts! (>= borrower-score (get min-credit-score offer)) ERR-CREDIT-TOO-LOW)
        (asserts! (>= collateral-ratio (get min-collateral-ratio offer)) ERR-INSUFFICIENT-COLLATERAL)
        
        ;; Transfer funds
        (try! (stx-transfer? platform-fee (get lender offer) (as-contract tx-sender)))
        (try! (stx-transfer? net-amount (get lender offer) (get borrower loan)))
        
        ;; Update loan
        (map-set loans
            { loan-id: loan-id }
            (merge loan {
                lender: (some (get lender offer)),
                status: STATUS-ACTIVE,
                start-block: stacks-block-height,
                end-block: (+ stacks-block-height (get duration loan))
            })
        )
        
        ;; Update lender reputation
        (let ((rep (default-to { total-lent: u0, total-earned: u0, active-loans: u0 }
                    (map-get? user-reputation { user: (get lender offer) }))))
            (map-set user-reputation
                { user: (get lender offer) }
                {
                    total-lent: (+ (get total-lent rep) loan-amount),
                    total-earned: (get total-earned rep),
                    active-loans: (+ (get active-loans rep) u1)
                })
        )
        
        ;; Update globals
        (var-set protocol-treasury (+ (var-get protocol-treasury) platform-fee))
        (var-set total-volume (+ (var-get total-volume) loan-amount))
        
        (ok true)
    )
)

;; ============================================================================
;; Public Functions - Additional Features
;; ============================================================================

(define-public (add-collateral (loan-id uint) (amount uint))
    (let ((loan (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get borrower loan)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status loan) STATUS-ACTIVE) ERR-LOAN-NOT-ACTIVE)
        
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        (map-set loans
            { loan-id: loan-id }
            (merge loan { collateral: (+ (get collateral loan) amount) })
        )
        
        (ok true)
    )
)

(define-public (make-partial-payment (loan-id uint) (amount uint))
    (let
        (
            (loan (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
            (lender (unwrap! (get lender loan) ERR-LOAN-NOT-ACTIVE))
            (total-due (calculate-total-repayment 
                (get amount loan) 
                (get interest-rate loan) 
                (get duration loan)))
            (remaining (- total-due (get amount-repaid loan)))
        )
        (asserts! (is-eq tx-sender (get borrower loan)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status loan) STATUS-ACTIVE) ERR-LOAN-NOT-ACTIVE)
        (asserts! (<= amount remaining) ERR-INVALID-AMOUNT)
        
        (try! (stx-transfer? amount tx-sender lender))
        
        (let ((new-repaid (+ (get amount-repaid loan) amount)))
            (map-set loans
                { loan-id: loan-id }
                (merge loan { amount-repaid: new-repaid })
            )
            
            ;; If fully repaid, complete the loan
            (if (is-eq new-repaid total-due)
                (begin
                    (try! (as-contract (stx-transfer? (get collateral loan) tx-sender (get borrower loan))))
                    (map-set loans
                        { loan-id: loan-id }
                        (merge loan { status: STATUS-REPAID })
                    )
                    (update-credit-score-repay tx-sender total-due (<= stacks-block-height (get end-block loan)))
                    
                    (let ((rep (default-to { total-lent: u0, total-earned: u0, active-loans: u0 }
                                (map-get? user-reputation { user: lender }))))
                        (map-set user-reputation
                            { user: lender }
                            {
                                total-lent: (get total-lent rep),
                                total-earned: (+ (get total-earned rep) (- total-due (get amount loan))),
                                active-loans: (- (get active-loans rep) u1)
                            })
                    )
                )
                true
            )
        )
        
        (ok amount)
    )
)

;; ============================================================================
;; Read-Only Functions
;; ============================================================================

(define-read-only (get-loan (loan-id uint))
    (map-get? loans { loan-id: loan-id })
)

(define-read-only (get-credit-score (user principal))
    (get-or-create-credit-score user)
)

(define-read-only (get-user-reputation (user principal))
    (default-to { total-lent: u0, total-earned: u0, active-loans: u0 }
        (map-get? user-reputation { user: user }))
)

(define-read-only (get-loan-offer (offer-id uint))
    (map-get? loan-offers { offer-id: offer-id })
)

(define-read-only (calculate-loan-health (loan-id uint))
    (match (map-get? loans { loan-id: loan-id })
        loan
        (let
            (
                (collateral-ratio (calculate-collateral-ratio (get collateral loan) (get amount loan)))
                (is-overdue (> stacks-block-height (get end-block loan)))
            )
            (ok {
                collateral-ratio: collateral-ratio,
                is-overdue: is-overdue,
                can-liquidate: (or is-overdue (< collateral-ratio LIQUIDATION-THRESHOLD)),
                blocks-remaining: (if (> (get end-block loan) stacks-block-height)
                    (- (get end-block loan) stacks-block-height)
                    u0
                )
            })
        )
        ERR-LOAN-NOT-FOUND
    )
)

(define-read-only (estimate-repayment (amount uint) (interest-rate uint) (duration uint))
    (let
        (
            (interest (calculate-interest amount interest-rate duration))
            (total (+ amount interest))
        )
        (ok {
            principal: amount,
            interest: interest,
            total-repayment: total,
            effective-apr: (/ (* interest BASIS-POINTS) amount)
        })
    )
)

(define-read-only (get-platform-stats)
    (ok {
        total-volume: (var-get total-volume),
        total-defaults: (var-get total-defaults),
        treasury-balance: (var-get protocol-treasury),
        next-loan-id: (var-get loan-nonce),
        next-offer-id: (var-get offer-nonce),
        is-paused: (var-get paused)
    })
)

(define-read-only (suggest-interest-rate (credit-score uint))
    (ok
        (if (>= credit-score u75000)
            u500
            (if (>= credit-score u70000)
                u800
                (if (>= credit-score u65000)
                    u1200
                    (if (>= credit-score u60000)
                        u1800
                        u2500
                    )
                )
            )
        )
    )
)

;; ============================================================================
;; Admin Functions
;; ============================================================================

(define-public (toggle-pause)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set paused (not (var-get paused)))
        (ok (var-get paused))
    )
)

(define-public (withdraw-treasury (amount uint) (recipient principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (<= amount (var-get protocol-treasury)) ERR-INSUFFICIENT-BALANCE)
        
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        (var-set protocol-treasury (- (var-get protocol-treasury) amount))
        (ok true)
    )
)