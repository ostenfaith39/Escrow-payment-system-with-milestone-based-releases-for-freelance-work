;; Freelance Escrow Smart Contract with Milestone-based Releases
;; Author: Smart Contract Developer
;; Version: 1.0

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-STATE (err u400))
(define-constant ERR-INSUFFICIENT-FUNDS (err u402))
(define-constant ERR-INVALID-MILESTONE (err u403))
(define-constant ERR-MILESTONE-NOT-READY (err u405))
(define-constant ERR-ALREADY-COMPLETED (err u406))
(define-constant ERR-DISPUTE-EXISTS (err u407))
(define-constant ERR-INVALID-AMOUNT (err u408))

;; Project States
(define-constant STATE-CREATED u0)
(define-constant STATE-FUNDED u1)
(define-constant STATE-IN-PROGRESS u2)
(define-constant STATE-COMPLETED u3)
(define-constant STATE-CANCELLED u4)
(define-constant STATE-DISPUTED u5)

;; Milestone States
(define-constant MILESTONE-PENDING u0)
(define-constant MILESTONE-IN-PROGRESS u1)
(define-constant MILESTONE-SUBMITTED u2)
(define-constant MILESTONE-APPROVED u3)
(define-constant MILESTONE-REJECTED u4)
(define-constant MILESTONE-PAID u5)

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var platform-fee-percentage uint u250) ;; 2.5% (250/10000)
(define-data-var dispute-timeout uint u604800) ;; 1 week in seconds
(define-data-var current-timestamp uint u1640995200) ;; Initial timestamp (Jan 1, 2022)

;; Data Maps
(define-map projects 
  uint 
  {
    client: principal,
    freelancer: principal,
    total-amount: uint,
    remaining-amount: uint,
    state: uint,
    created-at: uint,
    deadline: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    milestone-count: uint
  })

(define-map milestones 
  {project-id: uint, milestone-id: uint}
  {
    title: (string-ascii 100),
    description: (string-ascii 300),
    amount: uint,
    state: uint,
    submitted-at: (optional uint),
    approved-at: (optional uint),
    due-date: uint
  })

(define-map disputes
  uint
  {
    project-id: uint,
    initiated-by: principal,
    reason: (string-ascii 300),
    created-at: uint,
    resolved: bool,
    resolution: (optional (string-ascii 300))
  })

(define-map project-ratings
  uint
  {
    client-rating: (optional uint),
    freelancer-rating: (optional uint),
    client-feedback: (optional (string-ascii 300)),
    freelancer-feedback: (optional (string-ascii 300))
  })

;; Read-only functions
(define-read-only (get-project (project-id uint))
  (map-get? projects project-id))

(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (map-get? milestones {project-id: project-id, milestone-id: milestone-id}))

(define-read-only (get-dispute (project-id uint))
  (map-get? disputes project-id))

(define-read-only (get-project-rating (project-id uint))
  (map-get? project-ratings project-id))

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage))

(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u10000))

(define-read-only (get-current-timestamp)
  (var-get current-timestamp))

;; Update timestamp (only contract owner can call this)
(define-public (update-timestamp (new-timestamp uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (>= new-timestamp (var-get current-timestamp)) ERR-INVALID-STATE)
    (var-set current-timestamp new-timestamp)
    (ok true)))

(define-read-only (get-project-counter)
  (var-get project-counter))

;; Private helper functions
(define-private (is-project-participant (project-id uint) (user principal))
  (match (map-get? projects project-id)
    project (or 
      (is-eq user (get client project))
      (is-eq user (get freelancer project)))
    false))

(define-private (is-project-client (project-id uint) (user principal))
  (match (map-get? projects project-id)
    project (is-eq user (get client project))
    false))

(define-private (is-project-freelancer (project-id uint) (user principal))
  (match (map-get? projects project-id)
    project (is-eq user (get freelancer project))
    false))

;; Helper function to process milestone data using fold
(define-private (process-milestone-item 
  (item {title: (string-ascii 100), desc: (string-ascii 300), amount: uint, due: uint})
  (acc {project-id: uint, index: uint, success: bool}))
  
  (if (get success acc)
    (begin
      (map-set milestones 
        {project-id: (get project-id acc), milestone-id: (get index acc)}
        {
          title: (get title item),
          description: (get desc item),
          amount: (get amount item),
          state: MILESTONE-PENDING,
          submitted-at: none,
          approved-at: none,
          due-date: (get due item)
        })
      {project-id: (get project-id acc), index: (+ (get index acc) u1), success: true})
    acc))

;; Private functions
(define-private (create-milestone-items
  (titles (list 10 (string-ascii 100)))
  (descriptions (list 10 (string-ascii 300)))
  (amounts (list 10 uint))
  (due-dates (list 10 uint)))
  
  (map create-milestone-item 
    titles 
    descriptions 
    amounts 
    due-dates))

;; Helper to create a single milestone item
(define-private (create-milestone-item
  (title (string-ascii 100))
  (desc (string-ascii 300))
  (amount uint)
  (due uint))
  
  {title: title, desc: desc, amount: amount, due: due})

;; Public functions

;; Create a new project with milestones
(define-public (create-project 
  (freelancer principal)
  (total-amount uint)
  (title (string-ascii 100))
  (description (string-ascii 500))
  (deadline uint)
  (milestone-titles (list 10 (string-ascii 100)))
  (milestone-descriptions (list 10 (string-ascii 300)))
  (milestone-amounts (list 10 uint))
  (milestone-due-dates (list 10 uint)))
  
  (let ((project-id (+ (var-get project-counter) u1)))
    
    ;; Validate inputs
    (asserts! (> total-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (is-eq tx-sender freelancer)) ERR-UNAUTHORIZED)
    (asserts! (> deadline (var-get current-timestamp)) ERR-INVALID-STATE)
    
    ;; Validate milestone data consistency
    (asserts! (is-eq (len milestone-titles) (len milestone-amounts)) ERR-INVALID-MILESTONE)
    (asserts! (is-eq (len milestone-titles) (len milestone-due-dates)) ERR-INVALID-MILESTONE)
    (asserts! (is-eq (len milestone-titles) (len milestone-descriptions)) ERR-INVALID-MILESTONE)
    (asserts! (and (> (len milestone-titles) u0) (<= (len milestone-titles) u10)) ERR-INVALID-MILESTONE)
    
    ;; Validate total amount matches sum of milestones
    (asserts! (is-eq total-amount (fold + milestone-amounts u0)) ERR-INVALID-AMOUNT)
    
    ;; Create project
    (map-set projects project-id {
      client: tx-sender,
      freelancer: freelancer,
      total-amount: total-amount,
      remaining-amount: total-amount,
      state: STATE-CREATED,
      created-at: (var-get current-timestamp),
      deadline: deadline,
      title: title,
      description: description,
      milestone-count: (len milestone-titles)
    })
    
    ;; Create milestone items and process them
    (let ((milestone-items (create-milestone-items milestone-titles milestone-descriptions milestone-amounts milestone-due-dates)))
      (fold process-milestone-item 
        milestone-items 
        {project-id: project-id, index: u0, success: true}))
    
    ;; Update counter
    (var-set project-counter project-id)
    
    (ok project-id)))

;; Fund the project (client deposits money)
(define-public (fund-project (project-id uint))
  (let ((project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND)))
    
    ;; Validate caller and state
    (asserts! (is-eq tx-sender (get client project)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-CREATED) ERR-INVALID-STATE)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? (get total-amount project) tx-sender (as-contract tx-sender)))
    
    ;; Update project state
    (map-set projects project-id (merge project {state: STATE-FUNDED}))
    
    (ok true)))

;; Start project (freelancer accepts)
(define-public (start-project (project-id uint))
  (let ((project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND)))
    
    ;; Validate caller and state
    (asserts! (is-eq tx-sender (get freelancer project)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-FUNDED) ERR-INVALID-STATE)
    
    ;; Update project state
    (map-set projects project-id (merge project {state: STATE-IN-PROGRESS}))
    
    ;; Set first milestone to in-progress
    (match (map-get? milestones {project-id: project-id, milestone-id: u0})
      milestone (map-set milestones 
        {project-id: project-id, milestone-id: u0}
        (merge milestone {state: MILESTONE-IN-PROGRESS}))
      true)
    
    (ok true)))

;; Submit milestone for approval
(define-public (submit-milestone (project-id uint) (milestone-id uint) (submission-notes (string-ascii 300)))
  (let (
    (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    (milestone (unwrap! (map-get? milestones {project-id: project-id, milestone-id: milestone-id}) ERR-NOT-FOUND)))
    
    ;; Validate caller and states
    (asserts! (is-eq tx-sender (get freelancer project)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-IN-PROGRESS) ERR-INVALID-STATE)
    (asserts! (is-eq (get state milestone) MILESTONE-IN-PROGRESS) ERR-INVALID-STATE)
    
    ;; Update milestone state
    (map-set milestones 
      {project-id: project-id, milestone-id: milestone-id}
      (merge milestone {
        state: MILESTONE-SUBMITTED,
        submitted-at: (some (var-get current-timestamp))
      }))
    
    (ok true)))

;; Approve milestone (client approves freelancer's work)
(define-public (approve-milestone (project-id uint) (milestone-id uint))
  (let (
    (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    (milestone (unwrap! (map-get? milestones {project-id: project-id, milestone-id: milestone-id}) ERR-NOT-FOUND)))
    
    ;; Validate caller and states
    (asserts! (is-eq tx-sender (get client project)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-IN-PROGRESS) ERR-INVALID-STATE)
    (asserts! (is-eq (get state milestone) MILESTONE-SUBMITTED) ERR-INVALID-STATE)
    
    ;; Calculate payment amounts
    (let (
      (milestone-amount (get amount milestone))
      (platform-fee (calculate-platform-fee milestone-amount))
      (freelancer-payment (- milestone-amount platform-fee)))
      
      ;; Transfer payment to freelancer
      (try! (as-contract (stx-transfer? freelancer-payment (as-contract tx-sender) (get freelancer project))))
      
      ;; Transfer platform fee to contract owner
      (try! (as-contract (stx-transfer? platform-fee (as-contract tx-sender) CONTRACT-OWNER)))
      
      ;; Update milestone state
      (map-set milestones 
        {project-id: project-id, milestone-id: milestone-id}
        (merge milestone {
          state: MILESTONE-PAID,
          approved-at: (some (var-get current-timestamp))
        }))
      
      ;; Update project remaining amount
      (let ((updated-project (merge project {remaining-amount: (- (get remaining-amount project) milestone-amount)})))
        (map-set projects project-id updated-project)
        
        ;; Check if all milestones are completed
        (if (is-eq (get remaining-amount updated-project) u0)
          (map-set projects project-id (merge updated-project {state: STATE-COMPLETED}))
          ;; Start next milestone if exists
          (match (map-get? milestones {project-id: project-id, milestone-id: (+ milestone-id u1)})
            next-milestone (map-set milestones 
              {project-id: project-id, milestone-id: (+ milestone-id u1)}
              (merge next-milestone {state: MILESTONE-IN-PROGRESS}))
            true)))
      
      (ok true))))

;; Reject milestone
(define-public (reject-milestone (project-id uint) (milestone-id uint) (reason (string-ascii 300)))
  (let (
    (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    (milestone (unwrap! (map-get? milestones {project-id: project-id, milestone-id: milestone-id}) ERR-NOT-FOUND)))
    
    ;; Validate caller and states
    (asserts! (is-eq tx-sender (get client project)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-IN-PROGRESS) ERR-INVALID-STATE)
    (asserts! (is-eq (get state milestone) MILESTONE-SUBMITTED) ERR-INVALID-STATE)
    
    ;; Update milestone state back to in-progress
    (map-set milestones 
      {project-id: project-id, milestone-id: milestone-id}
      (merge milestone {
        state: MILESTONE-IN-PROGRESS,
        submitted-at: none
      }))
    
    (ok true)))

;; Initiate dispute
(define-public (initiate-dispute (project-id uint) (reason (string-ascii 300)))
  (let ((project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND)))
    
    ;; Validate caller is participant
    (asserts! (is-project-participant project-id tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-IN-PROGRESS) ERR-INVALID-STATE)
    (asserts! (is-none (map-get? disputes project-id)) ERR-DISPUTE-EXISTS)
    
    ;; Create dispute
    (map-set disputes project-id {
      project-id: project-id,
      initiated-by: tx-sender,
      reason: reason,
      created-at: (var-get current-timestamp),
      resolved: false,
      resolution: none
    })
    
    ;; Update project state
    (map-set projects project-id (merge project {state: STATE-DISPUTED}))
    
    (ok true)))

;; Resolve dispute (only contract owner)
(define-public (resolve-dispute (project-id uint) (award-to principal) (amount uint) (resolution (string-ascii 300)))
  (let (
    (project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND))
    (dispute (unwrap! (map-get? disputes project-id) ERR-NOT-FOUND)))
    
    ;; Only contract owner can resolve disputes
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state project) STATE-DISPUTED) ERR-INVALID-STATE)
    (asserts! (not (get resolved dispute)) ERR-ALREADY-COMPLETED)
    (asserts! (<= amount (get remaining-amount project)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (is-project-participant project-id award-to) ERR-UNAUTHORIZED)
    
    ;; Transfer awarded amount
    (if (> amount u0)
      (try! (as-contract (stx-transfer? amount (as-contract tx-sender) award-to)))
      true)
    
    ;; Refund remaining to client
    (let ((refund-amount (- (get remaining-amount project) amount)))
      (if (> refund-amount u0)
        (try! (as-contract (stx-transfer? refund-amount (as-contract tx-sender) (get client project))))
        true))
    
    ;; Update dispute
    (map-set disputes project-id (merge dispute {
      resolved: true,
      resolution: (some resolution)
    }))
    
    ;; Update project
    (map-set projects project-id (merge project {
      state: STATE-COMPLETED,
      remaining-amount: u0
    }))
    
    (ok true)))

;; Cancel project (before it starts or by mutual agreement)
(define-public (cancel-project (project-id uint))
  (let ((project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND)))
    
    ;; Only client can cancel before funding, both parties after funding but before start
    (asserts! (or 
      (and (is-eq tx-sender (get client project)) (is-eq (get state project) STATE-CREATED))
      (and (is-project-participant project-id tx-sender) (is-eq (get state project) STATE-FUNDED))) 
      ERR-UNAUTHORIZED)
    
    ;; Refund if project was funded
    (if (is-eq (get state project) STATE-FUNDED)
      (try! (as-contract (stx-transfer? (get total-amount project) (as-contract tx-sender) (get client project))))
      true)
    
    ;; Update project state
    (map-set projects project-id (merge project {state: STATE-CANCELLED}))
    
    (ok true)))

;; Rate and provide feedback
(define-public (rate-project (project-id uint) (rating uint) (feedback (string-ascii 300)))
  (let ((project (unwrap! (map-get? projects project-id) ERR-NOT-FOUND)))
    
    ;; Validate project is completed and caller is participant
    (asserts! (is-eq (get state project) STATE-COMPLETED) ERR-INVALID-STATE)
    (asserts! (is-project-participant project-id tx-sender) ERR-UNAUTHORIZED)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-STATE)
    
    (let ((existing-rating (default-to 
      {client-rating: none, freelancer-rating: none, client-feedback: none, freelancer-feedback: none}
      (map-get? project-ratings project-id))))
      
      (if (is-project-client project-id tx-sender)
        (map-set project-ratings project-id (merge existing-rating {
          client-rating: (some rating),
          client-feedback: (some feedback)
        }))
        (map-set project-ratings project-id (merge existing-rating {
          freelancer-rating: (some rating),
          freelancer-feedback: (some feedback)
        }))))
    
    (ok true)))

;; Update platform fee (only contract owner)
(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= new-fee u1000) ERR-INVALID-STATE) ;; Max 10%
    (var-set platform-fee-percentage new-fee)
    (ok true)))

;; Emergency withdrawal (only contract owner, for stuck funds)
(define-public (emergency-withdraw (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (try! (as-contract (stx-transfer? amount (as-contract tx-sender) CONTRACT-OWNER)))
    (ok true)))