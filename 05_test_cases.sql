-- ============================================================================
-- KTX TICKET BOOKING DATABASE - TEST CASES & VALIDATION (MySQL 8.0+)
-- File: 05_test_cases.sql
-- Description: Covers TC-01 .. TC-20B mapped 1-to-1 to BR-ID-01 .. BR-RF-05,
--              real transaction ROLLBACK proof, and EXPLAIN index verification.
-- Note: Run each [NEGATIVE] block individually (Ctrl+Enter) in the SAME
--       MySQL Workbench tab so session variables (@tk_tc08a, @tk_tc08b, @tk_tc19)
--       remain active across blocks.
-- ============================================================================

USE ktx_ticket_db;

-- ============================================================================
-- GROUP 1: IDENTIFICATION & ACCESS RULES (TC-01 .. TC-05)
-- ============================================================================

-- TC-01 [BR-ID-01]
-- (A) POSITIVE: WALK_IN booking at Vending Machine with customer_id = NULL
INSERT INTO BOOKINGS (booking_code, customer_id, sales_channel_id, booking_status)
VALUES ('BK-TC01-WALKIN', NULL, 3, 'CONFIRMED');
SELECT * FROM BOOKINGS WHERE booking_code = 'BK-TC01-WALKIN';

-- (B) NEGATIVE [EXPECT ERROR 1644]: WEBSITE booking with customer_id = NULL
INSERT INTO BOOKINGS (booking_code, customer_id, sales_channel_id, booking_status)
VALUES ('BK-TC01-FAIL', NULL, 1, 'CONFIRMED');

-- TC-02 [BR-ID-02]
-- NEGATIVE [EXPECT ERROR 3819]: Invalid email format (contains space)
INSERT INTO CUSTOMERS (customer_type, email, password_hash)
VALUES ('GUEST_WEB', 'bad email@example.com', 'Pass123!');

-- TC-03 [BR-ID-03]
-- (A) POSITIVE: Two GUEST_WEB records reusing the same email
INSERT INTO CUSTOMERS (customer_type, email, password_hash)
VALUES ('GUEST_WEB', 'repeat.guest@example.com', 'GuestPass1'),
       ('GUEST_WEB', 'repeat.guest@example.com', 'GuestPass2');
SELECT customer_id, customer_type, email, member_email_key
FROM CUSTOMERS WHERE email = 'repeat.guest@example.com';

-- (B) NEGATIVE [EXPECT ERROR 1062]: Duplicate MEMBER email via member_email_key
INSERT INTO CUSTOMERS (customer_type, membership_no, full_name, phone, email, password_hash, points_balance)
VALUES ('MEMBER', 'KR-99999', 'Duplicate Member', '010-9999-9999', 'minjun.kim@naver.com', 'Hash999!', 0);

-- TC-04 [BR-ID-04]
-- (A) POSITIVE: MEMBER (customer_id = 1) is allowed to update phone
UPDATE CUSTOMERS SET phone = '010-1111-9999' WHERE customer_id = 1;
SELECT customer_id, customer_type, phone FROM CUSTOMERS WHERE customer_id = 1;

-- (B) NEGATIVE [EXPECT ERROR 1644]: GUEST_WEB (customer_id = 4) blocked from editing email
UPDATE CUSTOMERS SET email = 'hacked@example.com' WHERE customer_id = 4;

-- TC-05 [BR-ID-05]
-- NEGATIVE [EXPECT ERROR 3819]: Non-member cannot hold points_balance > 0
INSERT INTO CUSTOMERS (customer_type, email, password_hash, points_balance)
VALUES ('GUEST_WEB', 'nopoints@example.com', 'Pass123', 1000);

-- ============================================================================
-- GROUP 2: SALES WINDOW, BOOKING & SEAT ALLOCATION (TC-06 .. TC-11)
-- ============================================================================

-- TC-06 [BR-BK-01]
-- NEGATIVE [EXPECT ERROR 1644]: VENDING_MACHINE booking 5 mins before departure (cutoff = 10 mins)
CALL sp_book_ticket(
    'BK-TC06', 'TK-TC06', NULL, 'VENDING_MACHINE',
    2, 2, 5, 11, 'ECONOMY', 'ADULT', 0,
    'CASH', NULL, 'TXN-TC06', '2026-11-30 05:22:00', @out_tk06
);

-- TC-07 [BR-BK-02]
-- NEGATIVE [EXPECT ERROR 1644]: Boarding station after alighting station (Busan -> Seoul)
CALL sp_book_ticket(
    'BK-TC07', 'TK-TC07', 4, 'WEBSITE',
    2, 5, 2, 11, 'ECONOMY', 'ADULT', 0,
    'FOREIGN_CARD', '4111-****-****-1111', 'TXN-TC07', '2026-11-28 10:00:00', @out_tk07
);

-- TC-08 [BR-BK-03 - POSITIVE SEGMENT REUSE]
-- Book Seat 11 (11B) on Trip 2 for Seoul(2)->Daejeon(3) AND Daejeon(3)->Busan(5)
CALL sp_book_ticket(
    'BK-TC08A', 'TK-TC08A', 4, 'WEBSITE',
    2, 2, 3, 11, 'ECONOMY', 'ADULT', 0,
    'FOREIGN_CARD', '4111-****-****-2222', 'TXN-TC08A', '2026-11-28 10:00:00', @tk_tc08a
);
CALL sp_book_ticket(
    'BK-TC08B', 'TK-TC08B', 5, 'WEBSITE',
    2, 3, 5, 11, 'ECONOMY', 'ADULT', 0,
    'FOREIGN_CARD', '4111-****-****-3333', 'TXN-TC08B', '2026-11-28 10:05:00', @tk_tc08b
);
SELECT t.ticket_id, t.ticket_code, t.seat_id, t.boarding_stop_order, t.alighting_stop_order,
       ts.leg_order, ts.segment_status, ts.active_lock_key
FROM TICKETS t
JOIN TICKET_SEGMENTS ts ON t.ticket_id = ts.ticket_id
WHERE t.ticket_id IN (@tk_tc08a, @tk_tc08b);

-- TC-09 [BR-BK-03 - NEGATIVE OVERLAP REJECTION]
-- NEGATIVE [EXPECT ERROR 1644]: Attempt overlapping segment Seoul(2)->Dongdaegu(4) on Seat 11
CALL sp_book_ticket(
    'BK-TC09', 'TK-TC09', 6, 'WEBSITE',
    2, 2, 4, 11, 'ECONOMY', 'ADULT', 0,
    'FOREIGN_CARD', '4111-****-****-4444', 'TXN-TC09', '2026-11-28 10:10:00', @out_tk09
);

-- TC-10 [BR-BK-04 - STANDING TICKET]
-- (A) POSITIVE: Book STANDING ticket with seat_id = NULL
CALL sp_book_ticket(
    'BK-TC10', 'TK-TC10', NULL, 'STATION_COUNTER',
    2, 2, 5, NULL, 'STANDING', 'ADULT', 0,
    'CASH', NULL, 'TXN-TC10', '2026-11-29 12:00:00', @tk_tc10
);
SELECT ticket_id, ticket_code, is_standing, seat_class, seat_id FROM TICKETS WHERE ticket_id = @tk_tc10;

-- (B) NEGATIVE [EXPECT ERROR 3819]: is_standing = TRUE with seat_class = 'FIRST'
INSERT INTO TICKETS (
    ticket_code, booking_id, trip_id, boarding_station_id, alighting_station_id,
    boarding_stop_order, alighting_stop_order, seat_id, seat_class, is_standing,
    base_fare, extra_fare, total_fare, ticket_status, points_used, cash_paid
) VALUES (
    'TK-TC10-FAIL', 1, 2, 2, 5, 1, 4, NULL, 'FIRST', TRUE, 53600, 10900, 64500, 'CONFIRMED', 0, 64500
);

-- TC-11 [BR-BK-05 - TRAIN-SEAT MISMATCH]
-- NEGATIVE [EXPECT ERROR 1644]: Book Seat 5 (belongs to Train 1) on Trip 2 (operated by Train 3)
CALL sp_book_ticket(
    'BK-TC11', 'TK-TC11', 4, 'WEBSITE',
    2, 2, 5, 5, 'ECONOMY', 'ADULT', 0,
    'FOREIGN_CARD', '4111-****-****-5555', 'TXN-TC11', '2026-11-28 10:15:00', @out_tk11
);

-- ============================================================================
-- GROUP 3: PRICING, PAYMENT, SECURITY & TRANSACTION ROLLBACK (TC-12 .. TC-16)
-- ============================================================================

-- TC-12 [BR-PM-01]
-- NEGATIVE [EXPECT ERROR 3819]: Negative base_price in FARES
INSERT INTO FARES (route_id, origin_station_id, destination_station_id, train_type, seat_class, base_price, extra_fare)
VALUES (1, 1, 3, 'KTX', 'ECONOMY', -5000, 0);

-- TC-13 [BR-PM-02]
-- NEGATIVE [EXPECT ERROR 1644]: MEMBER tries using more points than points_balance
CALL sp_book_ticket(
    'BK-TC13', 'TK-TC13', 1, 'KORAIL_APP',
    2, 2, 5, 12, 'ECONOMY', 'ADULT', 999999,
    'KAKAOPAY', NULL, 'TXN-TC13', '2026-11-28 10:20:00', @out_tk13
);

-- TC-14 [BR-PM-03 - REAL TRANSACTION ROLLBACK PROOF]
-- Step A: Snapshot counts & Member 1 points BEFORE failing transaction
SELECT
    (SELECT COUNT(*) FROM BOOKINGS)        AS bookings_cnt,
    (SELECT COUNT(*) FROM TICKETS)         AS tickets_cnt,
    (SELECT COUNT(*) FROM TICKET_SEGMENTS) AS segments_cnt,
    (SELECT COUNT(*) FROM PAYMENTS)        AS payments_cnt,
    (SELECT points_balance FROM CUSTOMERS WHERE customer_id = 1) AS member1_points;

-- Step B: NEGATIVE [EXPECT ERROR 1062]: Deducts 5000 pts + inserts Booking/Ticket/Segments,
-- then fails at PAYMENTS due to duplicate gateway_txn_id 'TXN-KKP-0001' -> FULL ROLLBACK
CALL sp_book_ticket(
    'BK-TC14-RB', 'TK-TC14-RB', 1, 'KORAIL_APP',
    2, 2, 5, 12, 'ECONOMY', 'ADULT', 5000,
    'KAKAOPAY', NULL, 'TXN-KKP-0001', '2026-11-28 10:25:00', @out_tk14
);

-- Step C: Snapshot counts & Member 1 points AFTER rollback (must be 100% identical to Step A)
SELECT
    (SELECT COUNT(*) FROM BOOKINGS)        AS bookings_cnt,
    (SELECT COUNT(*) FROM TICKETS)         AS tickets_cnt,
    (SELECT COUNT(*) FROM TICKET_SEGMENTS) AS segments_cnt,
    (SELECT COUNT(*) FROM PAYMENTS)        AS payments_cnt,
    (SELECT points_balance FROM CUSTOMERS WHERE customer_id = 1) AS member1_points;

-- TC-15 [BR-PM-04 - PCI-DSS SCHEMA VERIFICATION]
-- POSITIVE: Confirm PAYMENTS stores only masked_card_no & gateway_txn_id (no raw card/PIN/ID)
SHOW COLUMNS FROM PAYMENTS;

-- TC-16 [BR-PM-05 - PRICE SNAPSHOT]
-- POSITIVE: Updating FARES for Seoul(2)->Dongdaegu(4) does not mutate TK-0005 (43,500 KRW)
UPDATE FARES SET base_price = 50000
WHERE route_id = 1 AND origin_station_id = 2 AND destination_station_id = 4
  AND train_type = 'KTX' AND seat_class = 'ECONOMY';

SELECT ticket_code, base_fare, total_fare FROM TICKETS WHERE ticket_code = 'TK-0005';

-- Restore FARES price
UPDATE FARES SET base_price = 43500
WHERE route_id = 1 AND origin_station_id = 2 AND destination_station_id = 4
  AND train_type = 'KTX' AND seat_class = 'ECONOMY';

-- ============================================================================
-- GROUP 4: POST-BOOKING CANCELLATION, EXTENSION & LOST TICKET (TC-17 .. TC-20B)
-- ============================================================================

-- TC-17 [BR-RF-01]
-- NEGATIVE [EXPECT ERROR 1644]: Cancel TK-0008 AFTER departure via WEBSITE (only Counter allowed)
CALL sp_cancel_ticket(8, 'WEBSITE', '2026-11-30 07:25:00', @pf17, @rc17, @rp17);

-- TC-18 [BR-RF-02 - CANCEL & ANTI-DOUBLE REFUND]
-- (A) POSITIVE: Cancel TK-TC08A before departure on Mon (within 24~3h => Free)
CALL sp_cancel_ticket(@tk_tc08a, 'KORAIL_APP', '2026-11-29 18:00:00', @pf18, @rc18, @rp18);
SELECT @pf18 AS penalty_fee, @rc18 AS refund_cash, @rp18 AS refund_points;

-- (B) NEGATIVE [EXPECT ERROR 1644]: Attempt Double Refund on already cancelled TK-TC08A
CALL sp_cancel_ticket(@tk_tc08a, 'KORAIL_APP', '2026-11-29 18:05:00', @pf18b, @rc18b, @rp18b);

-- TC-19 [BR-RF-03 - AUDIT HISTORY & SEAT RE-BOOKING]
-- POSITIVE: Verify TK-TC08A kept as CANCELLED, segments RELEASED, and Seat 11 re-booked for Seoul->Daejeon
SELECT ticket_id, ticket_code, ticket_status FROM TICKETS WHERE ticket_id = @tk_tc08a;
SELECT segment_id, leg_order, segment_status, active_lock_key FROM TICKET_SEGMENTS WHERE ticket_id = @tk_tc08a;

CALL sp_book_ticket(
    'BK-TC19', 'TK-TC19', 1, 'KORAIL_APP',
    2, 2, 3, 11, 'ECONOMY', 'ADULT', 5000,
    'KAKAOPAY', NULL, 'TXN-TC19', '2026-11-29 18:30:00', @tk_tc19
);
SELECT ticket_id, ticket_code, seat_id, ticket_status, points_used, cash_paid
FROM TICKETS WHERE ticket_id = @tk_tc19;

-- TC-18C [BR-RF-02 - DYNAMIC PENALTY > 0 KRW PROOF]
-- POSITIVE: Cancel @tk_tc19 at 05:00:00 (27 mins before 05:27 departure on Mon => Rule 3: 5% = 1,185 KRW)
CALL sp_cancel_ticket(@tk_tc19, 'KORAIL_APP', '2026-11-30 05:00:00', @pf18c, @rc18c, @rp18c);
SELECT @pf18c AS penalty_fee, @rc18c AS refund_cash, @rp18c AS refund_points;

-- TC-20A [BR-RF-04 - ON-BOARD EXTENSION WITH SEAT REASSIGNMENT]
-- POSITIVE: Extend TK-0001 (Trip 1, Seat 3, Seoul->Daejeon) to Busan(5);
-- Seat 3 is occupied on Daejeon->Busan by TK-0004, so fallback to Seat 5 (5C)
CALL sp_onboard_extend_ticket(
    1, 5, TRUE, 5, 'TK-TC20A', 'TOSSPAY', 'TXN-TC20A', '2026-11-29 09:40:00', @tk_tc20a
);
SELECT ticket_id, ticket_code, parent_ticket_id, issue_type, seat_id, total_fare
FROM TICKETS WHERE ticket_id = @tk_tc20a;

-- TC-20B [BR-RF-05 - LOST TICKET HANDLING]
-- (A) NEGATIVE [EXPECT ERROR 1644]: Standing ticket TK-0009 (id=9) is NOT eligible
CALL sp_handle_lost_ticket(
    9, 5, 'TK-TC20B-FAIL1', 'CASH', NULL, 'TXN-TC20B-FAIL1', TRUE, '2026-11-29 10:00:00', @tk_fail1
);

-- (B) NEGATIVE [EXPECT ERROR 1644]: Designated ticket WITHOUT attendant verification (FALSE)
CALL sp_handle_lost_ticket(
    @tk_tc08b, 12, 'TK-TC20B-FAIL2', 'CASH', NULL, 'TXN-TC20B-FAIL2', FALSE, '2026-11-30 06:00:00', @tk_fail2
);

-- (C) POSITIVE: Lost ticket TK-TC08B (Seat 11, Daejeon->Busan) reissued to Seat 12 with attendant verification
CALL sp_handle_lost_ticket(
    @tk_tc08b, 12, 'TK-TC20B', 'KOREAN_CARD', '****-****-****-8888', 'TXN-TC20B', TRUE,
    '2026-11-30 06:00:00', @tk_tc20b
);
SELECT t.ticket_id, t.ticket_code, t.parent_ticket_id, t.issue_type, t.ticket_status, t.seat_id,
       r.refund_reason, r.penalty_fee, r.refund_cash_amount, r.attendant_verified
FROM TICKETS t
LEFT JOIN REFUNDS r ON t.ticket_id = r.ticket_id
WHERE t.ticket_id IN (@tk_tc08b, @tk_tc20b);

-- ============================================================================
-- GROUP 5: INDEX USAGE VERIFICATION (EXPLAIN FOR SECTION 5.3 & 8.2)
-- ============================================================================

EXPLAIN SELECT * FROM TRIPS WHERE departure_date = '2026-11-29' AND route_id = 1;
EXPLAIN SELECT * FROM TICKET_SEGMENTS WHERE trip_id = 1 AND seat_id = 3 AND leg_order >= 2 AND leg_order < 5;
EXPLAIN SELECT * FROM TICKETS WHERE issued_at >= '2026-11-01' AND ticket_status = 'CONFIRMED';
