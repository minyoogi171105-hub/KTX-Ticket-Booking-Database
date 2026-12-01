-- ============================================================================
-- KTX TICKET BOOKING DATABASE - DDL SCHEMA (MySQL 8.0+)
-- File: 01_ddl_schema.sql
-- Description: Creates ktx_ticket_db with 17 tables, PK/FK/UK/CHECK constraints,
--              Generated Columns (member_email_key, active_lock_key), and Indexes.
-- ============================================================================

DROP DATABASE IF EXISTS ktx_ticket_db;
CREATE DATABASE ktx_ticket_db
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE ktx_ticket_db;

-- ============================================================================
-- 1. MASTER DATA TABLES
-- ============================================================================

-- 1.1 STATIONS
CREATE TABLE STATIONS (
    station_id   INT AUTO_INCREMENT PRIMARY KEY,
    station_code VARCHAR(10)  NOT NULL,
    station_name VARCHAR(100) NOT NULL,
    city         VARCHAR(100) NOT NULL,
    CONSTRAINT uq_stations_code UNIQUE (station_code)
) ENGINE=InnoDB;

-- 1.2 ROUTES
CREATE TABLE ROUTES (
    route_id   INT AUTO_INCREMENT PRIMARY KEY,
    route_code VARCHAR(20)  NOT NULL,
    route_name VARCHAR(100) NOT NULL,
    CONSTRAINT uq_routes_code UNIQUE (route_code)
) ENGINE=InnoDB;

-- 1.3 TRAINS
CREATE TABLE TRAINS (
    train_id     INT AUTO_INCREMENT PRIMARY KEY,
    train_type   ENUM('KTX', 'KTX-Cheongryong', 'ITX-Saemaeul', 'Mugunghwa', 'ITX-Cheongchun') NOT NULL,
    train_number VARCHAR(20) NOT NULL,
    CONSTRAINT uq_trains_type_number UNIQUE (train_type, train_number)
) ENGINE=InnoDB;

-- 1.4 CARRIAGES
CREATE TABLE CARRIAGES (
    carriage_id INT AUTO_INCREMENT PRIMARY KEY,
    train_id    INT NOT NULL,
    carriage_no INT NOT NULL,
    seat_class  ENUM('ECONOMY', 'FIRST') NOT NULL,
    CONSTRAINT fk_carriages_train FOREIGN KEY (train_id)
        REFERENCES TRAINS(train_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_carriages_train_no UNIQUE (train_id, carriage_no),
    CONSTRAINT chk_carriages_no CHECK (carriage_no >= 1)
) ENGINE=InnoDB;

-- 1.5 SEATS
CREATE TABLE SEATS (
    seat_id     INT AUTO_INCREMENT PRIMARY KEY,
    carriage_id INT         NOT NULL,
    seat_no     VARCHAR(10) NOT NULL,
    CONSTRAINT fk_seats_carriage FOREIGN KEY (carriage_id)
        REFERENCES CARRIAGES(carriage_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_seats_carriage_no UNIQUE (carriage_id, seat_no)
) ENGINE=InnoDB;

-- 1.6 TRIPS
CREATE TABLE TRIPS (
    trip_id        INT AUTO_INCREMENT PRIMARY KEY,
    route_id       INT         NOT NULL,
    train_id       INT         NOT NULL,
    trip_code      VARCHAR(30) NOT NULL,
    departure_date DATE        NOT NULL,
    sales_open_at  DATETIME    NOT NULL,
    trip_status    ENUM('SCHEDULED', 'DELAYED', 'DEPARTED', 'COMPLETED', 'CANCELLED') NOT NULL DEFAULT 'SCHEDULED',
    CONSTRAINT fk_trips_route FOREIGN KEY (route_id)
        REFERENCES ROUTES(route_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_trips_train FOREIGN KEY (train_id)
        REFERENCES TRAINS(train_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_trips_code_date UNIQUE (trip_code, departure_date)
) ENGINE=InnoDB;

-- 1.7 SCHEDULE_STOPS
CREATE TABLE SCHEDULE_STOPS (
    stop_id                  INT AUTO_INCREMENT PRIMARY KEY,
    trip_id                  INT      NOT NULL,
    station_id               INT      NOT NULL,
    stop_order               INT      NOT NULL,
    arrival_time             DATETIME NULL,
    departure_time           DATETIME NULL,
    estimated_arrival_time   DATETIME NULL,
    estimated_departure_time DATETIME NULL,
    CONSTRAINT fk_stops_trip FOREIGN KEY (trip_id)
        REFERENCES TRIPS(trip_id) ON UPDATE RESTRICT ON DELETE CASCADE,
    CONSTRAINT fk_stops_station FOREIGN KEY (station_id)
        REFERENCES STATIONS(station_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_stops_trip_order UNIQUE (trip_id, stop_order),
    CONSTRAINT uq_stops_trip_station UNIQUE (trip_id, station_id),
    CONSTRAINT chk_stops_order CHECK (stop_order >= 1),
    CONSTRAINT chk_stops_times CHECK (
        NOT (arrival_time IS NULL AND departure_time IS NULL)
        AND (arrival_time IS NULL OR departure_time IS NULL OR arrival_time <= departure_time)
        AND (estimated_arrival_time IS NULL OR estimated_departure_time IS NULL OR estimated_arrival_time <= estimated_departure_time)
    )
) ENGINE=InnoDB;

-- 1.8 FARES
CREATE TABLE FARES (
    fare_id                INT AUTO_INCREMENT PRIMARY KEY,
    route_id               INT            NOT NULL,
    origin_station_id      INT            NOT NULL,
    destination_station_id INT            NOT NULL,
    train_type             ENUM('KTX', 'KTX-Cheongryong', 'ITX-Saemaeul', 'Mugunghwa', 'ITX-Cheongchun') NOT NULL,
    seat_class             ENUM('ECONOMY', 'FIRST', 'STANDING') NOT NULL,
    base_price             DECIMAL(10, 0) NOT NULL,
    extra_fare             DECIMAL(10, 0) NOT NULL DEFAULT 0,
    CONSTRAINT fk_fares_route FOREIGN KEY (route_id)
        REFERENCES ROUTES(route_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_fares_origin FOREIGN KEY (origin_station_id)
        REFERENCES STATIONS(station_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_fares_destination FOREIGN KEY (destination_station_id)
        REFERENCES STATIONS(station_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_fares_lookup UNIQUE (route_id, origin_station_id, destination_station_id, train_type, seat_class),
    CONSTRAINT chk_fares_stations CHECK (origin_station_id <> destination_station_id),
    CONSTRAINT chk_fares_amounts CHECK (base_price >= 0 AND extra_fare >= 0)
) ENGINE=InnoDB;

-- 1.9 SALES_CHANNELS
CREATE TABLE SALES_CHANNELS (
    channel_id                INT AUTO_INCREMENT PRIMARY KEY,
    channel_code              ENUM('WEBSITE', 'KORAIL_APP', 'VENDING_MACHINE', 'STATION_COUNTER') NOT NULL,
    channel_name              VARCHAR(50) NOT NULL,
    cutoff_minutes_before_dep INT         NOT NULL DEFAULT 0,
    CONSTRAINT uq_channels_code UNIQUE (channel_code),
    CONSTRAINT chk_channels_cutoff CHECK (cutoff_minutes_before_dep >= 0)
) ENGINE=InnoDB;

-- ============================================================================
-- 2. POLICY / RULE TABLES
-- ============================================================================

-- 2.1 PENALTY_RULES
CREATE TABLE PENALTY_RULES (
    rule_id              INT AUTO_INCREMENT PRIMARY KEY,
    day_type             ENUM('MON_THU', 'FRI_SUN_HOLIDAY') NOT NULL,
    timing_phase         ENUM('BEFORE_DEP', 'AFTER_DEP')    NOT NULL,
    min_minutes_from_dep INT            NOT NULL,
    max_minutes_from_dep INT            NULL,
    penalty_rate         DECIMAL(5, 2)  NOT NULL DEFAULT 0.00,
    min_penalty_fee      DECIMAL(10, 0) NOT NULL DEFAULT 0,
    CONSTRAINT chk_penalty_minutes CHECK (
        min_minutes_from_dep >= 0
        AND (max_minutes_from_dep IS NULL OR max_minutes_from_dep > min_minutes_from_dep)
    ),
    CONSTRAINT chk_penalty_rate CHECK (penalty_rate >= 0.00 AND penalty_rate <= 1.00),
    CONSTRAINT chk_penalty_min_fee CHECK (min_penalty_fee >= 0)
) ENGINE=InnoDB;

-- 2.2 HOLIDAYS (Independent Calendar Lookup Table)
CREATE TABLE HOLIDAYS (
    holiday_id             INT AUTO_INCREMENT PRIMARY KEY,
    holiday_date           DATE         NOT NULL,
    holiday_name           VARCHAR(100) NOT NULL,
    is_traditional_holiday BOOLEAN      NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_holidays_date UNIQUE (holiday_date)
) ENGINE=InnoDB;

-- ============================================================================
-- 3. TRANSACTION DATA TABLES
-- ============================================================================

-- 3.1 CUSTOMERS
CREATE TABLE CUSTOMERS (
    customer_id      INT AUTO_INCREMENT PRIMARY KEY,
    customer_type    ENUM('MEMBER', 'NON_MEMBER_APP', 'GUEST_WEB') NOT NULL,
    membership_no    VARCHAR(30)  NULL,
    full_name        VARCHAR(100) NULL,
    phone            VARCHAR(20)  NULL,
    email            VARCHAR(255) NOT NULL,
    password_hash    VARCHAR(255) COLLATE utf8mb4_bin NOT NULL,
    points_balance   INT          NOT NULL DEFAULT 0,
    created_at       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    -- Generated Column: enforces UNIQUE email for MEMBER only (BR-ID-03)
    member_email_key VARCHAR(255) GENERATED ALWAYS AS (
        IF(customer_type = 'MEMBER', email, NULL)
    ) STORED,
    CONSTRAINT uq_customers_membership_no UNIQUE (membership_no),
    CONSTRAINT uq_customers_member_email UNIQUE (member_email_key),
    CONSTRAINT chk_customers_email_fmt CHECK (email NOT LIKE '% %' AND email LIKE '%@%.%'),
    CONSTRAINT chk_customers_points_nonneg CHECK (points_balance >= 0),
    CONSTRAINT chk_customers_points_member CHECK (customer_type = 'MEMBER' OR points_balance = 0),
    CONSTRAINT chk_customers_required_fields CHECK (
        (customer_type = 'MEMBER'         AND membership_no IS NOT NULL AND full_name IS NOT NULL AND phone IS NOT NULL)
        OR (customer_type = 'NON_MEMBER_APP' AND membership_no IS NULL     AND full_name IS NOT NULL AND phone IS NOT NULL)
        OR (customer_type = 'GUEST_WEB'      AND membership_no IS NULL)
    )
) ENGINE=InnoDB;

-- 3.2 BOOKINGS
CREATE TABLE BOOKINGS (
    booking_id       INT AUTO_INCREMENT PRIMARY KEY,
    booking_code     VARCHAR(30) NOT NULL,
    customer_id      INT         NULL,
    sales_channel_id INT         NOT NULL,
    booking_status   ENUM('PENDING', 'CONFIRMED', 'PARTIALLY_CANCELLED', 'CANCELLED') NOT NULL DEFAULT 'PENDING',
    created_at       DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_bookings_customer FOREIGN KEY (customer_id)
        REFERENCES CUSTOMERS(customer_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_bookings_channel FOREIGN KEY (sales_channel_id)
        REFERENCES SALES_CHANNELS(channel_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_bookings_code UNIQUE (booking_code)
) ENGINE=InnoDB;

-- 3.3 TICKETS
CREATE TABLE TICKETS (
    ticket_id            INT AUTO_INCREMENT PRIMARY KEY,
    ticket_code          VARCHAR(30)    NOT NULL,
    booking_id           INT            NOT NULL,
    trip_id              INT            NOT NULL,
    boarding_station_id  INT            NOT NULL,
    alighting_station_id INT            NOT NULL,
    boarding_stop_order  INT            NOT NULL,
    alighting_stop_order INT            NOT NULL,
    seat_id              INT            NULL,
    parent_ticket_id     INT            NULL,
    seat_class           ENUM('ECONOMY', 'FIRST', 'STANDING') NOT NULL,
    passenger_type       ENUM('ADULT', 'CHILD', 'SENIOR') NOT NULL DEFAULT 'ADULT',
    is_standing          BOOLEAN        NOT NULL DEFAULT FALSE,
    base_fare            DECIMAL(10, 0) NOT NULL,
    extra_fare           DECIMAL(10, 0) NOT NULL DEFAULT 0,
    total_fare           DECIMAL(10, 0) NOT NULL,
    ticket_status        ENUM('PENDING', 'CONFIRMED', 'CANCELLED', 'REFUNDED', 'LOST_REISSUED') NOT NULL DEFAULT 'PENDING',
    issued_at            DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    issue_type           ENUM('NORMAL', 'LOST_REISSUE', 'EXTENSION_VALID', 'EXTENSION_ILLEGAL') NOT NULL DEFAULT 'NORMAL',
    points_used          INT            NOT NULL DEFAULT 0,
    cash_paid            DECIMAL(10, 0) NOT NULL,
    CONSTRAINT fk_tickets_booking FOREIGN KEY (booking_id)
        REFERENCES BOOKINGS(booking_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_trip FOREIGN KEY (trip_id)
        REFERENCES TRIPS(trip_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_boarding_station FOREIGN KEY (boarding_station_id)
        REFERENCES STATIONS(station_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_alighting_station FOREIGN KEY (alighting_station_id)
        REFERENCES STATIONS(station_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_seat FOREIGN KEY (seat_id)
        REFERENCES SEATS(seat_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_parent FOREIGN KEY (parent_ticket_id)
        REFERENCES TICKETS(ticket_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_tickets_code UNIQUE (ticket_code),
    CONSTRAINT chk_tickets_stations CHECK (boarding_station_id <> alighting_station_id),
    CONSTRAINT chk_tickets_stop_order CHECK (alighting_stop_order > boarding_stop_order),
    CONSTRAINT chk_tickets_standing_seat CHECK (
        (is_standing = TRUE  AND seat_class = 'STANDING'              AND seat_id IS NULL)
        OR (is_standing = FALSE AND seat_class IN ('ECONOMY', 'FIRST') AND seat_id IS NOT NULL)
    ),
    CONSTRAINT chk_tickets_parent_issue CHECK (issue_type <> 'NORMAL' OR parent_ticket_id IS NULL),
    CONSTRAINT chk_tickets_amounts CHECK (
        base_fare >= 0
        AND extra_fare >= 0
        AND total_fare >= 0
        AND points_used >= 0
        AND cash_paid >= 0
        AND total_fare = base_fare + extra_fare
        AND cash_paid = total_fare - points_used
    )
) ENGINE=InnoDB;

-- 3.4 TICKET_SEGMENTS
CREATE TABLE TICKET_SEGMENTS (
    segment_id      INT AUTO_INCREMENT PRIMARY KEY,
    ticket_id       INT NOT NULL,
    trip_id         INT NOT NULL,
    seat_id         INT NOT NULL,
    leg_order       INT NOT NULL,
    segment_status  ENUM('ACTIVE', 'RELEASED') NOT NULL DEFAULT 'ACTIVE',
    -- Generated Column: prevents double-booking on overlapping segments while preserving cancelled history
    active_lock_key VARCHAR(64) GENERATED ALWAYS AS (
        IF(segment_status = 'ACTIVE', CONCAT(trip_id, '-', seat_id, '-', leg_order), NULL)
    ) STORED,
    CONSTRAINT fk_segments_ticket FOREIGN KEY (ticket_id)
        REFERENCES TICKETS(ticket_id) ON UPDATE RESTRICT ON DELETE CASCADE,
    CONSTRAINT fk_segments_trip FOREIGN KEY (trip_id)
        REFERENCES TRIPS(trip_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_segments_seat FOREIGN KEY (seat_id)
        REFERENCES SEATS(seat_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_segments_active_lock UNIQUE (active_lock_key),
    CONSTRAINT chk_segments_leg_order CHECK (leg_order >= 1)
) ENGINE=InnoDB;

-- 3.5 PAYMENTS
CREATE TABLE PAYMENTS (
    payment_id     INT AUTO_INCREMENT PRIMARY KEY,
    booking_id     INT NOT NULL,
    payment_method ENUM(
        'FOREIGN_CARD', 'KOREAN_CARD', 'CASH',
        'KAKAOPAY', 'TOSSPAY', 'NAVERPAY', 'KB_PAY', 'PAYCO', 'ZEROPAY',
        'POINTS_ONLY'
    ) NOT NULL,
    points_used    INT            NOT NULL DEFAULT 0,
    cash_paid      DECIMAL(10, 0) NOT NULL DEFAULT 0,
    masked_card_no VARCHAR(30)    NULL,
    gateway_txn_id VARCHAR(100)   NULL,
    payment_status ENUM('PENDING', 'SUCCESS', 'FAILED') NOT NULL DEFAULT 'PENDING',
    paid_at        DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_payments_booking FOREIGN KEY (booking_id)
        REFERENCES BOOKINGS(booking_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_payments_txn UNIQUE (gateway_txn_id),
    CONSTRAINT chk_payments_amounts CHECK (
        points_used >= 0
        AND cash_paid >= 0
        AND (points_used + cash_paid) > 0
        AND (payment_method <> 'POINTS_ONLY' OR cash_paid = 0)
    )
) ENGINE=InnoDB;

-- 3.6 REFUNDS
CREATE TABLE REFUNDS (
    refund_id            INT AUTO_INCREMENT PRIMARY KEY,
    ticket_id            INT            NOT NULL,
    penalty_rule_id      INT            NULL,
    refund_channel_id    INT            NOT NULL,
    refund_reason        ENUM('CUSTOMER_CANCEL', 'EARLY_DISEMBARK', 'LOST_TICKET', 'TRAIN_CANCELLED') NOT NULL,
    penalty_rate_applied DECIMAL(5, 2)  NOT NULL DEFAULT 0.00,
    penalty_fee          DECIMAL(10, 0) NOT NULL DEFAULT 0,
    refund_cash_amount   DECIMAL(10, 0) NOT NULL DEFAULT 0,
    refund_points_amount INT            NOT NULL DEFAULT 0,
    refunded_at          DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    attendant_verified   BOOLEAN        NOT NULL DEFAULT FALSE,
    CONSTRAINT fk_refunds_ticket FOREIGN KEY (ticket_id)
        REFERENCES TICKETS(ticket_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_refunds_rule FOREIGN KEY (penalty_rule_id)
        REFERENCES PENALTY_RULES(rule_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_refunds_channel FOREIGN KEY (refund_channel_id)
        REFERENCES SALES_CHANNELS(channel_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT uq_refunds_ticket UNIQUE (ticket_id),
    CONSTRAINT chk_refunds_attendant_verified CHECK (
        refund_reason NOT IN ('LOST_TICKET', 'EARLY_DISEMBARK') OR attendant_verified = TRUE
    ),
    CONSTRAINT chk_refunds_amounts CHECK (
        penalty_rate_applied >= 0.00
        AND penalty_rate_applied <= 1.00
        AND penalty_fee >= 0
        AND refund_cash_amount >= 0
        AND refund_points_amount >= 0
    )
) ENGINE=InnoDB;

-- ============================================================================
-- 4. INDEXING STRATEGY (PERFORMANCE OPTIMIZATION)
-- ============================================================================

-- Search trips by departure date & route
CREATE INDEX idx_trips_date_route ON TRIPS (departure_date, route_id, trip_status);

-- Lookup customer by email (for GUEST_WEB / NON_MEMBER_APP [MY TICKET] lookup)
CREATE INDEX idx_customers_email ON CUSTOMERS (email);

-- Lookup bookings by customer & status
CREATE INDEX idx_bookings_customer ON BOOKINGS (customer_id, booking_status, created_at);

-- Lookup tickets by trip, status, and stop orders (for seat availability & utilization queries)
CREATE INDEX idx_tickets_trip_status ON TICKETS (trip_id, ticket_status, boarding_stop_order, alighting_stop_order);

-- Filter & aggregate tickets by issue date, status, and reissue/extension type (BQ-01, BQ-07)
CREATE INDEX idx_tickets_issued_status ON TICKETS (issued_at, ticket_status, issue_type);

-- Fast segment overlap check
CREATE INDEX idx_segments_trip_seat_leg ON TICKET_SEGMENTS (trip_id, seat_id, leg_order, segment_status);

-- Payment lookup by booking & status
CREATE INDEX idx_payments_booking_status ON PAYMENTS (booking_id, payment_status);

-- Analyze refund rates & penalty revenue by date and reason (BQ-05)
CREATE INDEX idx_refunds_date_reason ON REFUNDS (refunded_at, refund_reason);
