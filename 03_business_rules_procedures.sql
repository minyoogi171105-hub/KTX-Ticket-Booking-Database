-- ============================================================================
-- KTX TICKET BOOKING DATABASE - BUSINESS RULES, TRIGGERS & PROCEDURES (MySQL 8.0+)
-- File: 03_business_rules_procedures.sql
-- Description: Implements Triggers for table-level integrity (BR-ID-01/04, BR-BK-05)
--              and ACID Stored Procedures with parent-row & segment FOR UPDATE locking:
--              1. sp_book_ticket (Segment-based locking, BR-BK-01..04, BR-PM-01..03)
--              2. sp_cancel_ticket (Dynamic penalty engine & point refund, BR-RF-01..03)
--              3. sp_onboard_extend_ticket (Beyond-destination extension, BR-RF-04)
--              4. sp_handle_lost_ticket (Lost ticket reissue & refund, BR-RF-05)
-- ============================================================================

USE ktx_ticket_db;

DROP TRIGGER IF EXISTS trg_customers_lock_guest_update;
DROP TRIGGER IF EXISTS trg_bookings_channel_customer_ins;
DROP TRIGGER IF EXISTS trg_tickets_validate_train_seat_ins;

DROP PROCEDURE IF EXISTS sp_book_ticket;
DROP PROCEDURE IF EXISTS sp_cancel_ticket;
DROP PROCEDURE IF EXISTS sp_onboard_extend_ticket;
DROP PROCEDURE IF EXISTS sp_handle_lost_ticket;

DELIMITER $$

-- ============================================================================
-- 1. TRIGGERS (AUTOMATED TABLE-LEVEL INTEGRITY)
-- ============================================================================

-- 1.1 BR-ID-04: Prevent GUEST_WEB & NON_MEMBER_APP from editing identity fields or customer_type
CREATE TRIGGER trg_customers_lock_guest_update
BEFORE UPDATE ON CUSTOMERS
FOR EACH ROW
BEGIN
    IF OLD.customer_type IN ('GUEST_WEB', 'NON_MEMBER_APP') THEN
        IF NEW.customer_type <> OLD.customer_type
           OR NEW.email <> OLD.email
           OR NEW.password_hash <> OLD.password_hash
           OR NOT (NEW.full_name <=> OLD.full_name)
           OR NOT (NEW.phone <=> OLD.phone) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'BR-ID-04 Violation: Guest/Non-member identity fields cannot be modified after creation.';
        END IF;
    END IF;
END $$

-- 1.2 BR-ID-01: Require customer_id for WEBSITE & KORAIL_APP; allow NULL for WALK_IN
CREATE TRIGGER trg_bookings_channel_customer_ins
BEFORE INSERT ON BOOKINGS
FOR EACH ROW
BEGIN
    DECLARE v_channel_code VARCHAR(30);

    SELECT channel_code INTO v_channel_code
    FROM SALES_CHANNELS
    WHERE channel_id = NEW.sales_channel_id;

    IF v_channel_code IN ('WEBSITE', 'KORAIL_APP') AND NEW.customer_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'BR-ID-01 Violation: WEBSITE and KORAIL_APP bookings require a customer_id.';
    END IF;
END $$

-- 1.3 BR-BK-05: Ensure allocated seat belongs to the train operating the trip & matches seat_class
CREATE TRIGGER trg_tickets_validate_train_seat_ins
BEFORE INSERT ON TICKETS
FOR EACH ROW
BEGIN
    DECLARE v_trip_train_id INT;
    DECLARE v_seat_train_id INT;
    DECLARE v_carriage_class VARCHAR(20);

    IF NEW.is_standing = FALSE THEN
        SELECT train_id INTO v_trip_train_id
        FROM TRIPS
        WHERE trip_id = NEW.trip_id;

        SELECT c.train_id, c.seat_class INTO v_seat_train_id, v_carriage_class
        FROM SEATS s
        JOIN CARRIAGES c ON s.carriage_id = c.carriage_id
        WHERE s.seat_id = NEW.seat_id;

        IF v_seat_train_id IS NULL OR v_seat_train_id <> v_trip_train_id THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'BR-BK-05 Violation: Selected seat does not belong to the train operating this trip.';
        END IF;

        IF v_carriage_class <> NEW.seat_class THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'BR-BK-05 Violation: Ticket seat_class does not match the carriage class of the selected seat.';
        END IF;
    END IF;
END $$

-- ============================================================================
-- 2. STORED PROCEDURES (TRANSACTIONAL BUSINESS LOGIC)
-- ============================================================================

-- 2.1 sp_book_ticket: Segment-based booking with parent-row SEATS lock (prevents gap-lock deadlocks)
CREATE PROCEDURE sp_book_ticket (
    IN  p_booking_code         VARCHAR(30),
    IN  p_ticket_code          VARCHAR(30),
    IN  p_customer_id          INT,
    IN  p_sales_channel_code   VARCHAR(30),
    IN  p_trip_id              INT,
    IN  p_boarding_station_id  INT,
    IN  p_alighting_station_id INT,
    IN  p_seat_id              INT,
    IN  p_seat_class           VARCHAR(20),
    IN  p_passenger_type       VARCHAR(20),
    IN  p_points_used          INT,
    IN  p_payment_method       VARCHAR(30),
    IN  p_masked_card_no       VARCHAR(30),
    IN  p_gateway_txn_id       VARCHAR(100),
    IN  p_request_time         DATETIME,
    OUT p_new_ticket_id        INT
)
BEGIN
    DECLARE v_channel_id       INT;
    DECLARE v_cutoff_mins      INT;
    DECLARE v_route_id         INT;
    DECLARE v_train_type       VARCHAR(30);
    DECLARE v_sales_open_at    DATETIME;
    DECLARE v_trip_status      VARCHAR(20);
    DECLARE v_board_order      INT;
    DECLARE v_alight_order     INT;
    DECLARE v_board_dep_time   DATETIME;
    DECLARE v_base_fare        DECIMAL(10, 0);
    DECLARE v_extra_fare       DECIMAL(10, 0);
    DECLARE v_total_fare       DECIMAL(10, 0);
    DECLARE v_cash_paid        DECIMAL(10, 0);
    DECLARE v_customer_type    VARCHAR(20);
    DECLARE v_points_balance   INT DEFAULT 0;
    DECLARE v_dummy_seat_id    INT;
    DECLARE v_overlap_count    INT DEFAULT 0;
    DECLARE v_booking_id       INT;
    DECLARE v_leg              INT;
    DECLARE v_is_standing      BOOLEAN;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    -- Step 1: Validate Sales Channel & Trip
    SELECT channel_id, cutoff_minutes_before_dep
    INTO v_channel_id, v_cutoff_mins
    FROM SALES_CHANNELS
    WHERE channel_code = p_sales_channel_code;

    IF v_channel_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid sales channel.';
    END IF;

    SELECT t.route_id, tr.train_type, t.sales_open_at, t.trip_status
    INTO v_route_id, v_train_type, v_sales_open_at, v_trip_status
    FROM TRIPS t
    JOIN TRAINS tr ON t.train_id = tr.train_id
    WHERE t.trip_id = p_trip_id;

    IF v_route_id IS NULL OR v_trip_status IN ('DEPARTED', 'COMPLETED', 'CANCELLED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Trip is not available for booking.';
    END IF;

    -- Step 2: Validate Stop Orders & Sales Window (BR-BK-01, BR-BK-02)
    SELECT stop_order, departure_time INTO v_board_order, v_board_dep_time
    FROM SCHEDULE_STOPS
    WHERE trip_id = p_trip_id AND station_id = p_boarding_station_id;

    SELECT stop_order INTO v_alight_order
    FROM SCHEDULE_STOPS
    WHERE trip_id = p_trip_id AND station_id = p_alighting_station_id;

    IF v_board_order IS NULL OR v_alight_order IS NULL OR v_alight_order <= v_board_order THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-BK-02 Violation: Invalid boarding or alighting station order.';
    END IF;

    IF p_request_time < v_sales_open_at
       OR p_request_time > DATE_SUB(v_board_dep_time, INTERVAL v_cutoff_mins MINUTE) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-BK-01 Violation: Request is outside the allowed sales window.';
    END IF;

    -- Step 3: Lock parent SEATS row (avoids InnoDB gap-lock deadlock) & check segment overlap (BR-BK-03)
    SET v_is_standing = (p_seat_class = 'STANDING');
    IF v_is_standing = FALSE THEN
        SELECT seat_id INTO v_dummy_seat_id
        FROM SEATS
        WHERE seat_id = p_seat_id
        FOR UPDATE;

        IF v_dummy_seat_id IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Selected seat does not exist.';
        END IF;

        SELECT COUNT(*) INTO v_overlap_count
        FROM TICKET_SEGMENTS
        WHERE trip_id = p_trip_id
          AND seat_id = p_seat_id
          AND leg_order >= v_board_order
          AND leg_order <  v_alight_order
          AND segment_status = 'ACTIVE'
        FOR UPDATE;

        IF v_overlap_count > 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-BK-03 Violation: Seat is already booked on an overlapping segment.';
        END IF;
    END IF;

    -- Step 4: Lookup Fare & Calculate Total (BR-PM-01, BR-PM-02)
    SELECT base_price, extra_fare INTO v_base_fare, v_extra_fare
    FROM FARES
    WHERE route_id = v_route_id
      AND origin_station_id = p_boarding_station_id
      AND destination_station_id = p_alighting_station_id
      AND train_type = v_train_type
      AND seat_class = p_seat_class;

    IF v_base_fare IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Fare not configured for the selected route segment and class.';
    END IF;

    IF p_passenger_type = 'CHILD' THEN
        SET v_base_fare = ROUND(v_base_fare * 0.50, 0);
    END IF;

    SET v_total_fare = v_base_fare + v_extra_fare;

    -- Step 5: Lock Customer Points if using points (BR-ID-05, BR-PM-02)
    IF p_points_used > 0 THEN
        IF p_customer_id IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-ID-05 Violation: Walk-in customers cannot use reward points.';
        END IF;

        SELECT customer_type, points_balance INTO v_customer_type, v_points_balance
        FROM CUSTOMERS
        WHERE customer_id = p_customer_id
        FOR UPDATE;

        IF v_customer_type <> 'MEMBER' OR p_points_used > v_points_balance OR p_points_used > v_total_fare THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-PM-02 Violation: Invalid or insufficient reward points.';
        END IF;

        UPDATE CUSTOMERS
        SET points_balance = points_balance - p_points_used
        WHERE customer_id = p_customer_id;
    END IF;

    SET v_cash_paid = v_total_fare - p_points_used;

    -- Step 6: Insert BOOKINGS, TICKETS, TICKET_SEGMENTS, PAYMENTS
    INSERT INTO BOOKINGS (booking_code, customer_id, sales_channel_id, booking_status, created_at)
    VALUES (p_booking_code, p_customer_id, v_channel_id, 'CONFIRMED', p_request_time);
    SET v_booking_id = LAST_INSERT_ID();

    INSERT INTO TICKETS (
        ticket_code, booking_id, trip_id, boarding_station_id, alighting_station_id,
        boarding_stop_order, alighting_stop_order, seat_id, parent_ticket_id,
        seat_class, passenger_type, is_standing, base_fare, extra_fare, total_fare,
        ticket_status, issued_at, issue_type, points_used, cash_paid
    ) VALUES (
        p_ticket_code, v_booking_id, p_trip_id, p_boarding_station_id, p_alighting_station_id,
        v_board_order, v_alight_order, IF(v_is_standing, NULL, p_seat_id), NULL,
        p_seat_class, p_passenger_type, v_is_standing, v_base_fare, v_extra_fare, v_total_fare,
        'CONFIRMED', p_request_time, 'NORMAL', p_points_used, v_cash_paid
    );
    SET p_new_ticket_id = LAST_INSERT_ID();

    IF v_is_standing = FALSE THEN
        SET v_leg = v_board_order;
        WHILE v_leg < v_alight_order DO
            INSERT INTO TICKET_SEGMENTS (ticket_id, trip_id, seat_id, leg_order, segment_status)
            VALUES (p_new_ticket_id, p_trip_id, p_seat_id, v_leg, 'ACTIVE');
            SET v_leg = v_leg + 1;
        END WHILE;
    END IF;

    INSERT INTO PAYMENTS (
        booking_id, payment_method, points_used, cash_paid,
        masked_card_no, gateway_txn_id, payment_status, paid_at
    ) VALUES (
        v_booking_id, p_payment_method, p_points_used, v_cash_paid,
        p_masked_card_no, p_gateway_txn_id, 'SUCCESS', p_request_time
    );

    COMMIT;
END $$

-- 2.2 sp_cancel_ticket: Dynamic penalty lookup, audit-safe cancel & priority refund
CREATE PROCEDURE sp_cancel_ticket (
    IN  p_ticket_id           INT,
    IN  p_cancel_channel_code VARCHAR(30),
    IN  p_cancel_time         DATETIME,
    OUT p_penalty_fee         DECIMAL(10, 0),
    OUT p_refund_cash         DECIMAL(10, 0),
    OUT p_refund_points       INT
)
BEGIN
    DECLARE v_booking_id         INT;
    DECLARE v_customer_id        INT;
    DECLARE v_trip_id            INT;
    DECLARE v_board_order        INT;
    DECLARE v_alight_order       INT;
    DECLARE v_ticket_status      VARCHAR(20);
    DECLARE v_total_fare         DECIMAL(10, 0);
    DECLARE v_points_used        INT;
    DECLARE v_cash_paid          DECIMAL(10, 0);
    DECLARE v_dep_time           DATETIME;
    DECLARE v_arr_time           DATETIME;
    DECLARE v_cancel_channel_id  INT;
    DECLARE v_is_holiday         INT DEFAULT 0;
    DECLARE v_day_type           VARCHAR(20);
    DECLARE v_timing_phase       VARCHAR(20);
    DECLARE v_minutes_diff       INT;
    DECLARE v_rule_id            INT;
    DECLARE v_penalty_rate       DECIMAL(5, 2) DEFAULT 0.00;
    DECLARE v_min_fee            DECIMAL(10, 0) DEFAULT 0;
    DECLARE v_deduct_cash        DECIMAL(10, 0);
    DECLARE v_rem_penalty        DECIMAL(10, 0);
    DECLARE v_active_tickets_cnt INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    -- Step 1: Lock ticket & validate status (BR-RF-02 anti-double-refund)
    SELECT t.booking_id, b.customer_id, t.trip_id, t.boarding_stop_order, t.alighting_stop_order,
           t.ticket_status, t.total_fare, t.points_used, t.cash_paid
    INTO v_booking_id, v_customer_id, v_trip_id, v_board_order, v_alight_order,
         v_ticket_status, v_total_fare, v_points_used, v_cash_paid
    FROM TICKETS t
    JOIN BOOKINGS b ON t.booking_id = b.booking_id
    WHERE t.ticket_id = p_ticket_id
    FOR UPDATE;

    IF v_booking_id IS NULL OR v_ticket_status <> 'CONFIRMED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-RF-02 Violation: Ticket does not exist or is not in CONFIRMED status.';
    END IF;

    -- Step 2: Check cancel channel & timing permission (BR-RF-01)
    SELECT channel_id INTO v_cancel_channel_id
    FROM SALES_CHANNELS
    WHERE channel_code = p_cancel_channel_code;

    IF v_cancel_channel_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid cancellation channel.';
    END IF;

    SELECT departure_time INTO v_dep_time
    FROM SCHEDULE_STOPS
    WHERE trip_id = v_trip_id AND stop_order = v_board_order;

    SELECT arrival_time INTO v_arr_time
    FROM SCHEDULE_STOPS
    WHERE trip_id = v_trip_id AND stop_order = v_alight_order;

    IF p_cancel_time >= v_arr_time THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-RF-01 Violation: Cancellation/refund is not allowed after train arrival.';
    END IF;

    IF p_cancel_time >= v_dep_time AND p_cancel_channel_code <> 'STATION_COUNTER' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-RF-01 Violation: After departure, cancellation is ONLY allowed at Station Counter.';
    END IF;

    -- Step 3: Determine day_type (MON_THU vs FRI_SUN_HOLIDAY) & timing_phase
    SELECT COUNT(*) INTO v_is_holiday
    FROM HOLIDAYS
    WHERE holiday_date = DATE(v_dep_time);

    IF DAYOFWEEK(v_dep_time) IN (1, 6, 7) OR v_is_holiday > 0 THEN
        SET v_day_type = 'FRI_SUN_HOLIDAY';
    ELSE
        SET v_day_type = 'MON_THU';
    END IF;

    IF p_cancel_time < v_dep_time THEN
        SET v_timing_phase = 'BEFORE_DEP';
        SET v_minutes_diff = TIMESTAMPDIFF(MINUTE, p_cancel_time, v_dep_time);
    ELSE
        SET v_timing_phase = 'AFTER_DEP';
        SET v_minutes_diff = TIMESTAMPDIFF(MINUTE, v_dep_time, p_cancel_time);
    END IF;

    SELECT rule_id, penalty_rate, min_penalty_fee
    INTO v_rule_id, v_penalty_rate, v_min_fee
    FROM PENALTY_RULES
    WHERE day_type = v_day_type
      AND timing_phase = v_timing_phase
      AND v_minutes_diff >= min_minutes_from_dep
      AND (max_minutes_from_dep IS NULL OR v_minutes_diff < max_minutes_from_dep)
    ORDER BY min_minutes_from_dep DESC
    LIMIT 1;

    IF v_rule_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No matching penalty rule found in PENALTY_RULES.';
    END IF;

    -- Step 4: Calculate penalty & priority refund (BR-RF-02)
    SET p_penalty_fee = LEAST(v_total_fare, GREATEST(ROUND(v_total_fare * v_penalty_rate, 0), v_min_fee));
    SET v_deduct_cash = LEAST(v_cash_paid, p_penalty_fee);
    SET p_refund_cash = v_cash_paid - v_deduct_cash;
    SET v_rem_penalty = p_penalty_fee - v_deduct_cash;
    SET p_refund_points = GREATEST(0, v_points_used - v_rem_penalty);

    -- Step 5: Soft-cancel ticket & release seat segments (BR-RF-03)
    UPDATE TICKETS
    SET ticket_status = 'CANCELLED'
    WHERE ticket_id = p_ticket_id;

    UPDATE TICKET_SEGMENTS
    SET segment_status = 'RELEASED'
    WHERE ticket_id = p_ticket_id;

    IF p_refund_points > 0 AND v_customer_id IS NOT NULL THEN
        UPDATE CUSTOMERS
        SET points_balance = points_balance + p_refund_points
        WHERE customer_id = v_customer_id;
    END IF;

    INSERT INTO REFUNDS (
        ticket_id, penalty_rule_id, refund_channel_id, refund_reason,
        penalty_rate_applied, penalty_fee, refund_cash_amount, refund_points_amount,
        refunded_at, attendant_verified
    ) VALUES (
        p_ticket_id, v_rule_id, v_cancel_channel_id, 'CUSTOMER_CANCEL',
        v_penalty_rate, p_penalty_fee, p_refund_cash, p_refund_points,
        p_cancel_time, FALSE
    );

    -- Update parent booking status
    SELECT COUNT(*) INTO v_active_tickets_cnt
    FROM TICKETS
    WHERE booking_id = v_booking_id AND ticket_status = 'CONFIRMED';

    UPDATE BOOKINGS
    SET booking_status = IF(v_active_tickets_cnt = 0, 'CANCELLED', 'PARTIALLY_CANCELLED')
    WHERE booking_id = v_booking_id;

    COMMIT;
END $$

-- 2.3 sp_onboard_extend_ticket: Beyond-destination extension (BR-RF-04)
CREATE PROCEDURE sp_onboard_extend_ticket (
    IN  p_original_ticket_id   INT,
    IN  p_new_alighting_st_id  INT,
    IN  p_notified_attendant   BOOLEAN,
    IN  p_fallback_seat_id     INT,
    IN  p_new_ticket_code      VARCHAR(30),
    IN  p_payment_method       VARCHAR(30),
    IN  p_gateway_txn_id       VARCHAR(100),
    IN  p_request_time         DATETIME,
    OUT p_ext_ticket_id        INT
)
BEGIN
    DECLARE v_booking_id       INT;
    DECLARE v_trip_id          INT;
    DECLARE v_route_id         INT;
    DECLARE v_train_type       VARCHAR(30);
    DECLARE v_orig_alight_st   INT;
    DECLARE v_orig_alight_ord  INT;
    DECLARE v_new_alight_ord   INT;
    DECLARE v_orig_seat_id     INT;
    DECLARE v_orig_class       VARCHAR(20);
    DECLARE v_passenger_type   VARCHAR(20);
    DECLARE v_target_seat_id   INT;
    DECLARE v_dummy_seat_id    INT;
    DECLARE v_is_standing      BOOLEAN DEFAULT FALSE;
    DECLARE v_overlap_count    INT DEFAULT 0;
    DECLARE v_base_fare        DECIMAL(10, 0);
    DECLARE v_class_extra_fare DECIMAL(10, 0) DEFAULT 0;
    DECLARE v_extra_fare       DECIMAL(10, 0) DEFAULT 0;
    DECLARE v_total_fare       DECIMAL(10, 0);
    DECLARE v_issue_type       VARCHAR(30);
    DECLARE v_leg              INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT t.booking_id, t.trip_id, tr.route_id, tn.train_type,
           t.alighting_station_id, t.alighting_stop_order, t.seat_id, t.seat_class, t.passenger_type
    INTO v_booking_id, v_trip_id, v_route_id, v_train_type,
         v_orig_alight_st, v_orig_alight_ord, v_orig_seat_id, v_orig_class, v_passenger_type
    FROM TICKETS t
    JOIN TRIPS tr ON t.trip_id = tr.trip_id
    JOIN TRAINS tn ON tr.train_id = tn.train_id
    WHERE t.ticket_id = p_original_ticket_id AND t.ticket_status = 'CONFIRMED'
    FOR UPDATE;

    IF v_booking_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Original ticket not found or not CONFIRMED.';
    END IF;

    SELECT stop_order INTO v_new_alight_ord
    FROM SCHEDULE_STOPS
    WHERE trip_id = v_trip_id AND station_id = p_new_alighting_st_id;

    IF v_new_alight_ord IS NULL OR v_new_alight_ord <= v_orig_alight_ord THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'New destination must be beyond original alighting station.';
    END IF;

    -- Check if original seat is free on extended segment; if occupied, check fallback seat or fall back to STANDING
    SET v_target_seat_id = v_orig_seat_id;
    IF v_target_seat_id IS NOT NULL THEN
        SELECT seat_id INTO v_dummy_seat_id FROM SEATS WHERE seat_id = v_target_seat_id FOR UPDATE;

        SELECT COUNT(*) INTO v_overlap_count
        FROM TICKET_SEGMENTS
        WHERE trip_id = v_trip_id AND seat_id = v_target_seat_id
          AND leg_order >= v_orig_alight_ord AND leg_order < v_new_alight_ord
          AND segment_status = 'ACTIVE'
        FOR UPDATE;

        IF v_overlap_count > 0 THEN
            IF p_fallback_seat_id IS NOT NULL THEN
                SET v_target_seat_id = NULL;
                SELECT s.seat_id, c.seat_class INTO v_target_seat_id, v_orig_class
                FROM SEATS s
                JOIN CARRIAGES c ON s.carriage_id = c.carriage_id
                WHERE s.seat_id = p_fallback_seat_id
                FOR UPDATE;

                IF v_target_seat_id IS NULL THEN
                    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Fallback seat does not exist.';
                END IF;

                SELECT COUNT(*) INTO v_overlap_count
                FROM TICKET_SEGMENTS
                WHERE trip_id = v_trip_id AND seat_id = v_target_seat_id
                  AND leg_order >= v_orig_alight_ord AND leg_order < v_new_alight_ord
                  AND segment_status = 'ACTIVE'
                FOR UPDATE;

                IF v_overlap_count > 0 THEN
                    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Fallback seat is also occupied on the extended segment.';
                END IF;
            ELSE
                SET v_target_seat_id = NULL;
                SET v_is_standing = TRUE;
                SET v_orig_class = 'STANDING';
            END IF;
        END IF;
    ELSE
        SET v_is_standing = TRUE;
    END IF;

    -- Lookup Fare including extra_fare for First Class
    SELECT base_price, extra_fare INTO v_base_fare, v_class_extra_fare
    FROM FARES
    WHERE route_id = v_route_id
      AND origin_station_id = v_orig_alight_st
      AND destination_station_id = p_new_alighting_st_id
      AND train_type = v_train_type
      AND seat_class = v_orig_class;

    IF v_base_fare IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Fare not configured for the extended segment and seat class.';
    END IF;

    IF v_passenger_type = 'CHILD' THEN
        SET v_base_fare = ROUND(v_base_fare * 0.50, 0);
    END IF;

    IF p_notified_attendant = TRUE THEN
        SET v_issue_type = 'EXTENSION_VALID';
        SET v_extra_fare = v_class_extra_fare;
    ELSE
        SET v_issue_type = 'EXTENSION_ILLEGAL';
        SET v_extra_fare = v_class_extra_fare + ROUND(v_base_fare * 0.50, 0);
    END IF;

    SET v_total_fare = v_base_fare + v_extra_fare;

    INSERT INTO TICKETS (
        ticket_code, booking_id, trip_id, boarding_station_id, alighting_station_id,
        boarding_stop_order, alighting_stop_order, seat_id, parent_ticket_id,
        seat_class, passenger_type, is_standing, base_fare, extra_fare, total_fare,
        ticket_status, issued_at, issue_type, points_used, cash_paid
    ) VALUES (
        p_new_ticket_code, v_booking_id, v_trip_id, v_orig_alight_st, p_new_alighting_st_id,
        v_orig_alight_ord, v_new_alight_ord, v_target_seat_id, p_original_ticket_id,
        v_orig_class, v_passenger_type, v_is_standing, v_base_fare, v_extra_fare, v_total_fare,
        'CONFIRMED', p_request_time, v_issue_type, 0, v_total_fare
    );
    SET p_ext_ticket_id = LAST_INSERT_ID();

    IF v_is_standing = FALSE THEN
        SET v_leg = v_orig_alight_ord;
        WHILE v_leg < v_new_alight_ord DO
            INSERT INTO TICKET_SEGMENTS (ticket_id, trip_id, seat_id, leg_order, segment_status)
            VALUES (p_ext_ticket_id, v_trip_id, v_target_seat_id, v_leg, 'ACTIVE');
            SET v_leg = v_leg + 1;
        END WHILE;
    END IF;

    INSERT INTO PAYMENTS (
        booking_id, payment_method, points_used, cash_paid,
        masked_card_no, gateway_txn_id, payment_status, paid_at
    ) VALUES (
        v_booking_id, p_payment_method, 0, v_total_fare,
        NULL, p_gateway_txn_id, 'SUCCESS', p_request_time
    );

    COMMIT;
END $$

-- 2.4 sp_handle_lost_ticket: Reissue & refund (supports points & flexible payment method, BR-RF-05)
CREATE PROCEDURE sp_handle_lost_ticket (
    IN  p_lost_ticket_id      INT,
    IN  p_new_seat_id         INT,
    IN  p_new_ticket_code     VARCHAR(30),
    IN  p_payment_method      VARCHAR(30),
    IN  p_masked_card_no      VARCHAR(30),
    IN  p_gateway_txn_id      VARCHAR(100),
    IN  p_attendant_verified  BOOLEAN,
    IN  p_request_time        DATETIME,
    OUT p_reissued_ticket_id  INT
)
BEGIN
    DECLARE v_booking_id      INT;
    DECLARE v_customer_id     INT;
    DECLARE v_trip_id         INT;
    DECLARE v_board_st        INT;
    DECLARE v_alight_st       INT;
    DECLARE v_board_ord       INT;
    DECLARE v_alight_ord      INT;
    DECLARE v_is_standing     BOOLEAN;
    DECLARE v_seat_class      VARCHAR(20);
    DECLARE v_passenger_type  VARCHAR(20);
    DECLARE v_base_fare       DECIMAL(10, 0);
    DECLARE v_extra_fare      DECIMAL(10, 0);
    DECLARE v_total_fare      DECIMAL(10, 0);
    DECLARE v_points_used     INT DEFAULT 0;
    DECLARE v_cash_paid       DECIMAL(10, 0) DEFAULT 0;
    DECLARE v_ticket_status   VARCHAR(20);
    DECLARE v_child_cnt       INT DEFAULT 0;
    DECLARE v_counter_ch_id   INT;
    DECLARE v_dummy_seat_id   INT;
    DECLARE v_deduct_cash     DECIMAL(10, 0);
    DECLARE v_refund_cash     DECIMAL(10, 0);
    DECLARE v_rem_fee         DECIMAL(10, 0);
    DECLARE v_refund_points   INT;
    DECLARE v_leg             INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT t.booking_id, b.customer_id, t.trip_id, t.boarding_station_id, t.alighting_station_id,
           t.boarding_stop_order, t.alighting_stop_order, t.is_standing, t.seat_class, t.passenger_type,
           t.base_fare, t.extra_fare, t.total_fare, t.points_used, t.cash_paid, t.ticket_status
    INTO v_booking_id, v_customer_id, v_trip_id, v_board_st, v_alight_st,
         v_board_ord, v_alight_ord, v_is_standing, v_seat_class, v_passenger_type,
         v_base_fare, v_extra_fare, v_total_fare, v_points_used, v_cash_paid, v_ticket_status
    FROM TICKETS t
    JOIN BOOKINGS b ON t.booking_id = b.booking_id
    WHERE t.ticket_id = p_lost_ticket_id
    FOR UPDATE;

    IF v_booking_id IS NULL OR v_ticket_status <> 'CONFIRMED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-RF-05 Violation: Lost ticket does not exist or was already changed/refunded.';
    END IF;

    IF v_is_standing = TRUE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-RF-05 Violation: Standing tickets are not eligible for lost ticket refund.';
    END IF;

    SELECT COUNT(*) INTO v_child_cnt
    FROM TICKETS
    WHERE parent_ticket_id = p_lost_ticket_id;

    IF v_child_cnt > 0 OR p_attendant_verified = FALSE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'BR-RF-05 Violation: Attendant verification required and ticket must not be previously modified.';
    END IF;

    SELECT seat_id INTO v_dummy_seat_id FROM SEATS WHERE seat_id = p_new_seat_id FOR UPDATE;
    IF v_dummy_seat_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'New replacement seat does not exist.';
    END IF;

    SELECT channel_id INTO v_counter_ch_id
    FROM SALES_CHANNELS WHERE channel_code = 'STATION_COUNTER';

    -- Mark lost ticket & release old segments
    UPDATE TICKETS SET ticket_status = 'LOST_REISSUED' WHERE ticket_id = p_lost_ticket_id;
    UPDATE TICKET_SEGMENTS SET segment_status = 'RELEASED' WHERE ticket_id = p_lost_ticket_id;

    -- Issue new linked ticket
    INSERT INTO TICKETS (
        ticket_code, booking_id, trip_id, boarding_station_id, alighting_station_id,
        boarding_stop_order, alighting_stop_order, seat_id, parent_ticket_id,
        seat_class, passenger_type, is_standing, base_fare, extra_fare, total_fare,
        ticket_status, issued_at, issue_type, points_used, cash_paid
    ) VALUES (
        p_new_ticket_code, v_booking_id, v_trip_id, v_board_st, v_alight_st,
        v_board_ord, v_alight_ord, p_new_seat_id, p_lost_ticket_id,
        v_seat_class, v_passenger_type, FALSE, v_base_fare, v_extra_fare, v_total_fare,
        'CONFIRMED', p_request_time, 'LOST_REISSUE', 0, v_total_fare
    );
    SET p_reissued_ticket_id = LAST_INSERT_ID();

    SET v_leg = v_board_ord;
    WHILE v_leg < v_alight_ord DO
        INSERT INTO TICKET_SEGMENTS (ticket_id, trip_id, seat_id, leg_order, segment_status)
        VALUES (p_reissued_ticket_id, v_trip_id, p_new_seat_id, v_leg, 'ACTIVE');
        SET v_leg = v_leg + 1;
    END WHILE;

    INSERT INTO PAYMENTS (
        booking_id, payment_method, points_used, cash_paid,
        masked_card_no, gateway_txn_id, payment_status, paid_at
    ) VALUES (
        v_booking_id, p_payment_method, 0, v_total_fare,
        p_masked_card_no, p_gateway_txn_id, 'SUCCESS', p_request_time
    );

    -- Refund original lost ticket minus 400 KRW minimum handling fee (BR-RF-02 priority deduction)
    SET v_deduct_cash   = LEAST(v_cash_paid, 400);
    SET v_refund_cash   = v_cash_paid - v_deduct_cash;
    SET v_rem_fee       = 400 - v_deduct_cash;
    SET v_refund_points = GREATEST(0, v_points_used - v_rem_fee);

    IF v_refund_points > 0 AND v_customer_id IS NOT NULL THEN
        UPDATE CUSTOMERS
        SET points_balance = points_balance + v_refund_points
        WHERE customer_id = v_customer_id;
    END IF;

    INSERT INTO REFUNDS (
        ticket_id, penalty_rule_id, refund_channel_id, refund_reason,
        penalty_rate_applied, penalty_fee, refund_cash_amount, refund_points_amount,
        refunded_at, attendant_verified
    ) VALUES (
        p_lost_ticket_id, NULL, v_counter_ch_id, 'LOST_TICKET',
        0.00, 400, v_refund_cash, v_refund_points,
        p_request_time, TRUE
    );

    COMMIT;
END $$

DELIMITER ;
