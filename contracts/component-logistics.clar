
;; title: component-logistics
;; version: 1.0.0
;; summary: Renewable energy component logistics and transportation management
;; description: Manages transportation, tracking, and delivery of renewable energy components

;; constants
(define-constant contract-owner tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_SHIPMENT_NOT_FOUND (err u101))
(define-constant ERR_CARRIER_NOT_FOUND (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_TRANSITION (err u105))
(define-constant ERR_SHIPMENT_COMPLETED (err u106))

;; shipment status constants
(define-constant STATUS_CREATED u1)
(define-constant STATUS_IN_TRANSIT u2)
(define-constant STATUS_DELIVERED u3)
(define-constant STATUS_DAMAGED u4)
(define-constant STATUS_DISPUTED u5)

;; component types
(define-constant COMPONENT_SOLAR_PANEL u1)
(define-constant COMPONENT_WIND_TURBINE u2)
(define-constant COMPONENT_BATTERY u3)
(define-constant COMPONENT_INVERTER u4)
(define-constant COMPONENT_MOUNTING u5)

;; data vars
(define-data-var shipment-counter uint u0)
(define-data-var carrier-counter uint u0)

;; data maps

;; Carrier registry with reputation tracking
(define-map carriers
  { carrier-id: uint }
  {
    address: principal,
    name: (string-ascii 64),
    license-number: (string-ascii 32),
    specialization: uint, ;; Component type they specialize in
    reputation-score: uint,
    total-shipments: uint,
    successful-deliveries: uint,
    is-active: bool,
    registered-at: uint
  }
)

;; Component shipment tracking
(define-map shipments
  { shipment-id: uint }
  {
    manufacturer: principal,
    recipient: principal,
    carrier-id: uint,
    component-type: uint,
    component-model: (string-ascii 64),
    quantity: uint,
    weight: uint, ;; in kg
    value: uint, ;; in micro-STX
    origin-location: (string-ascii 128),
    destination-location: (string-ascii 128),
    status: uint,
    created-at: uint,
    shipped-at: (optional uint),
    delivered-at: (optional uint),
    temperature-range: (string-ascii 32),
    handling-requirements: (string-ascii 256),
    insurance-covered: bool
  }
)

;; Location tracking updates
(define-map location-updates
  { shipment-id: uint, update-id: uint }
  {
    timestamp: uint,
    location: (string-ascii 128),
    status-note: (optional (string-ascii 256)),
    temperature: (optional int),
    updated-by: principal
  }
)

;; Track update counts per shipment
(define-map shipment-update-count
  { shipment-id: uint }
  { count: uint }
)

;; Delivery confirmations
(define-map delivery-confirmations
  { shipment-id: uint }
  {
    confirmed-by: principal,
    confirmed-at: uint,
    condition-rating: uint, ;; 1-10 scale
    damage-report: (optional (string-ascii 512)),
    photo-hash: (optional (buff 32))
  }
)

;; public functions

;; Register a new carrier
(define-public (register-carrier 
  (name (string-ascii 64))
  (license-number (string-ascii 32))
  (specialization uint)
  )
  (let 
    (
      (new-carrier-id (+ (var-get carrier-counter) u1))
    )
    (asserts! (> (len name) u0) (err u107))
    (asserts! (> (len license-number) u0) (err u108))
    (asserts! (<= specialization COMPONENT_MOUNTING) (err u109))
    (map-set carriers
      { carrier-id: new-carrier-id }
      {
        address: tx-sender,
        name: name,
        license-number: license-number,
        specialization: specialization,
        reputation-score: u100, ;; Start with neutral score
        total-shipments: u0,
        successful-deliveries: u0,
        is-active: true,
        registered-at: burn-block-height
      }
    )
    (var-set carrier-counter new-carrier-id)
    (print { event: "carrier-registered", carrier-id: new-carrier-id, name: name })
    (ok new-carrier-id)
  )
)

;; Create a new component shipment
(define-public (create-shipment
  (recipient principal)
  (carrier-id uint)
  (component-type uint)
  (component-model (string-ascii 64))
  (quantity uint)
  (weight uint)
  (value uint)
  (origin-location (string-ascii 128))
  (destination-location (string-ascii 128))
  (temperature-range (string-ascii 32))
  (handling-requirements (string-ascii 256))
  (insurance-covered bool)
  )
  (let 
    (
      (new-shipment-id (+ (var-get shipment-counter) u1))
      (carrier (map-get? carriers { carrier-id: carrier-id }))
    )
    (asserts! (is-some carrier) ERR_CARRIER_NOT_FOUND)
    (asserts! (get is-active (unwrap-panic carrier)) (err u110))
    (asserts! (> quantity u0) (err u111))
    (asserts! (> weight u0) (err u112))
    (asserts! (<= component-type COMPONENT_MOUNTING) (err u113))
    (map-set shipments
      { shipment-id: new-shipment-id }
      {
        manufacturer: tx-sender,
        recipient: recipient,
        carrier-id: carrier-id,
        component-type: component-type,
        component-model: component-model,
        quantity: quantity,
        weight: weight,
        value: value,
        origin-location: origin-location,
        destination-location: destination-location,
        status: STATUS_CREATED,
        created-at: burn-block-height,
        shipped-at: none,
        delivered-at: none,
        temperature-range: temperature-range,
        handling-requirements: handling-requirements,
        insurance-covered: insurance-covered
      }
    )
    (map-set shipment-update-count { shipment-id: new-shipment-id } { count: u0 })
    (var-set shipment-counter new-shipment-id)
    (print { event: "shipment-created", shipment-id: new-shipment-id, carrier-id: carrier-id })
    (ok new-shipment-id)
  )
)

;; Update shipment status
(define-public (update-shipment-status (shipment-id uint) (new-status uint))
  (let 
    (
      (shipment (map-get? shipments { shipment-id: shipment-id }))
      (carrier-data (map-get? carriers { carrier-id: (get carrier-id (unwrap! shipment ERR_SHIPMENT_NOT_FOUND)) }))
    )
    (asserts! (is-some shipment) ERR_SHIPMENT_NOT_FOUND)
    (asserts! (or 
      (is-eq tx-sender (get manufacturer (unwrap-panic shipment)))
      (is-eq tx-sender (get address (unwrap-panic carrier-data)))
    ) ERR_NOT_AUTHORIZED)
    (asserts! (is-valid-status-transition (get status (unwrap-panic shipment)) new-status) ERR_INVALID_TRANSITION)
    (map-set shipments
      { shipment-id: shipment-id }
      (merge (unwrap-panic shipment)
        {
          status: new-status,
          shipped-at: (if (is-eq new-status STATUS_IN_TRANSIT)
                        (some burn-block-height)
                        (get shipped-at (unwrap-panic shipment))),
          delivered-at: (if (is-eq new-status STATUS_DELIVERED)
                          (some burn-block-height)
                          (get delivered-at (unwrap-panic shipment)))
        }
      )
    )
    ;; Update carrier statistics and print event
    (begin
      (if (is-eq new-status STATUS_DELIVERED)
        (try! (update-carrier-stats (get carrier-id (unwrap-panic shipment)) true))
        (if (is-eq new-status STATUS_DAMAGED)
          (try! (update-carrier-stats (get carrier-id (unwrap-panic shipment)) false))
          u0
        )
      )
      (print { event: "status-updated", shipment-id: shipment-id, new-status: new-status })
      (ok true)
    )
  )
)

;; Add location update
(define-public (add-location-update
  (shipment-id uint)
  (location (string-ascii 128))
  (status-note (optional (string-ascii 256)))
  (temperature (optional int))
  )
  (let 
    (
      (shipment (map-get? shipments { shipment-id: shipment-id }))
      (carrier-data (map-get? carriers { carrier-id: (get carrier-id (unwrap! shipment ERR_SHIPMENT_NOT_FOUND)) }))
      (current-count (default-to { count: u0 } (map-get? shipment-update-count { shipment-id: shipment-id })))
      (new-update-id (+ (get count current-count) u1))
    )
    (asserts! (is-some shipment) ERR_SHIPMENT_NOT_FOUND)
    (asserts! (is-eq tx-sender (get address (unwrap-panic carrier-data))) ERR_NOT_AUTHORIZED)
    (asserts! (< (get status (unwrap-panic shipment)) STATUS_DELIVERED) ERR_SHIPMENT_COMPLETED)
    (map-set location-updates
      { shipment-id: shipment-id, update-id: new-update-id }
      {
        timestamp: burn-block-height,
        location: location,
        status-note: status-note,
        temperature: temperature,
        updated-by: tx-sender
      }
    )
    (map-set shipment-update-count { shipment-id: shipment-id } { count: new-update-id })
    (print { event: "location-updated", shipment-id: shipment-id, location: location })
    (ok new-update-id)
  )
)

;; Confirm delivery
(define-public (confirm-delivery
  (shipment-id uint)
  (condition-rating uint)
  (damage-report (optional (string-ascii 512)))
  (photo-hash (optional (buff 32)))
  )
  (let 
    (
      (shipment (map-get? shipments { shipment-id: shipment-id }))
    )
    (asserts! (is-some shipment) ERR_SHIPMENT_NOT_FOUND)
    (asserts! (is-eq tx-sender (get recipient (unwrap-panic shipment))) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status (unwrap-panic shipment)) STATUS_DELIVERED) (err u114))
    (asserts! (<= condition-rating u10) (err u115))
    (map-set delivery-confirmations
      { shipment-id: shipment-id }
      {
        confirmed-by: tx-sender,
        confirmed-at: burn-block-height,
        condition-rating: condition-rating,
        damage-report: damage-report,
        photo-hash: photo-hash
      }
    )
    (print { event: "delivery-confirmed", shipment-id: shipment-id, rating: condition-rating })
    (ok true)
  )
)

;; read only functions

;; Get shipment details
(define-read-only (get-shipment (shipment-id uint))
  (map-get? shipments { shipment-id: shipment-id })
)

;; Get carrier information
(define-read-only (get-carrier (carrier-id uint))
  (map-get? carriers { carrier-id: carrier-id })
)

;; Get location update
(define-read-only (get-location-update (shipment-id uint) (update-id uint))
  (map-get? location-updates { shipment-id: shipment-id, update-id: update-id })
)

;; Get delivery confirmation
(define-read-only (get-delivery-confirmation (shipment-id uint))
  (map-get? delivery-confirmations { shipment-id: shipment-id })
)

;; Get shipment counter
(define-read-only (get-shipment-counter)
  (var-get shipment-counter)
)

;; Get carrier counter
(define-read-only (get-carrier-counter)
  (var-get carrier-counter)
)

;; private functions

;; Validate status transitions
(define-private (is-valid-status-transition (current-status uint) (new-status uint))
  (or
    ;; From CREATED to IN_TRANSIT
    (and (is-eq current-status STATUS_CREATED) (is-eq new-status STATUS_IN_TRANSIT))
    ;; From IN_TRANSIT to DELIVERED or DAMAGED
    (and (is-eq current-status STATUS_IN_TRANSIT) 
         (or (is-eq new-status STATUS_DELIVERED) (is-eq new-status STATUS_DAMAGED)))
    ;; Any status to DISPUTED
    (is-eq new-status STATUS_DISPUTED)
  )
)

;; Update carrier reputation and statistics
(define-private (update-carrier-stats (carrier-id uint) (successful bool))
  (let 
    (
      (carrier (unwrap! (map-get? carriers { carrier-id: carrier-id }) (err u116)))
      (new-total (+ (get total-shipments carrier) u1))
      (new-successful (if successful 
                        (+ (get successful-deliveries carrier) u1)
                        (get successful-deliveries carrier)))
      (new-reputation (if (> new-total u0)
                        (/ (* new-successful u100) new-total)
                        u100))
    )
    (map-set carriers
      { carrier-id: carrier-id }
      (merge carrier {
        total-shipments: new-total,
        successful-deliveries: new-successful,
        reputation-score: new-reputation
      })
    )
    (print { event: "carrier-stats-updated", carrier-id: carrier-id, reputation: new-reputation })
    (ok new-reputation)
  )
)

