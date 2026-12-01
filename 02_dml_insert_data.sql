-- ============================================================================
-- KTX TICKET BOOKING DATABASE - DML SAMPLE DATA (MySQL 8.0+)
-- File: 02_dml_insert_data.sql
-- Description: Inserts realistic KORAIL reference data & synthetic test/demo
--              data across all 17 tables in Parent -> Child order.
-- ============================================================================

USE ktx_ticket_db;

-- ============================================================================
-- 1. MASTER DATA
-- ============================================================================

-- 1.1 STATIONS
INSERT INTO STATIONS (station_id, station_code, station_name, city) VALUES
(1, 'HGS', 'Haengsin',          'Goyang'),
(2, 'SEO', 'Seoul',             'Seoul'),
(3, 'DJN', 'Daejeon',           'Daejeon'),
(4, 'DDG', 'Dongdaegu',         'Daegu'),
(5, 'BUS', 'Busan',             'Busan'),
(6, 'YSN', 'Yongsan',           'Seoul'),
(7, 'GJS', 'GwangjuSongjeong',  'Gwangju');

-- 1.2 ROUTES
INSERT INTO ROUTES (route_id, route_code, route_name) VALUES
(1, 'GYEONGBU', 'Gyeongbu Line (Haengsin/Seoul - Busan)'),
(2, 'HONAM',    'Honam Line (Yongsan - GwangjuSongjeong)');

-- 1.3 TRAINS
INSERT INTO TRAINS (train_id, train_type, train_number) VALUES
(1, 'KTX-Cheongryong', '021'),
(2, 'KTX-Cheongryong', '9021'),
(3, 'KTX',             '003'),
(4, 'KTX',             '103'),
(5, 'KTX',             '405');

-- 1.4 CARRIAGES (2 sample carriages per train: 1 FIRST, 1 ECONOMY)
INSERT INTO CARRIAGES (carriage_id, train_id, carriage_no, seat_class) VALUES
(1,  1, 1,  'FIRST'),
(2,  1, 2,  'ECONOMY'),
(3,  2, 1,  'FIRST'),
(4,  2, 2,  'ECONOMY'),
(5,  3, 1,  'FIRST'),
(6,  3, 13, 'ECONOMY'),
(7,  4, 1,  'FIRST'),
(8,  4, 2,  'ECONOMY'),
(9,  5, 1,  'FIRST'),
(10, 5, 2,  'ECONOMY');

-- 1.5 SEATS (Sample seats per carriage)
INSERT INTO SEATS (seat_id, carriage_id, seat_no) VALUES
-- Train 1 (KTX-Cheongryong 021)
(1,  1, '1A'), (2,  1, '1B'),
(3,  2, '5A'), (4,  2, '5B'), (5,  2, '5C'),
-- Train 2 (KTX-Cheongryong 9021)
(6,  3, '1A'), (7,  4, '6A'), (8,  4, '6B'),
-- Train 3 (KTX 003) - includes Carriage 13 Seat 11A from screenshot
(9,  5, '1A'), (10, 6, '11A'), (11, 6, '11B'), (12, 6, '12A'),
-- Train 4 (KTX 103)
(13, 7, '1A'), (14, 8, '8A'), (15, 8, '8B'),
-- Train 5 (KTX 405 - Honam)
(16, 9, '1A'), (17, 10, '3A'), (18, 10, '3B');

-- 1.6 TRIPS (Multiple dates: Holiday Oct, Weekend/Weekday Nov, Weekday Dec)
INSERT INTO TRIPS (trip_id, route_id, train_id, trip_code, departure_date, sales_open_at, trip_status) VALUES
(1, 1, 1, 'KTX-CR-021',  '2026-11-29', '2026-09-29 07:00:00', 'DELAYED'),   -- Sun (Weekend)
(2, 1, 3, 'KTX-003',     '2026-11-30', '2026-09-30 07:00:00', 'SCHEDULED'), -- Mon (Weekday)
(3, 1, 4, 'KTX-103',     '2026-11-29', '2026-09-29 07:00:00', 'SCHEDULED'), -- Sun (Weekend)
(4, 2, 5, 'KTX-405',     '2026-10-03', '2026-08-03 07:00:00', 'COMPLETED'), -- Korean Holiday
(5, 1, 2, 'KTX-CR-9021', '2026-12-01', '2026-10-01 07:00:00', 'SCHEDULED'); -- Tue (Weekday)

-- 1.7 SCHEDULE_STOPS (stop_order 1..5 for Gyeongbu, 1..3 for Honam)
INSERT INTO SCHEDULE_STOPS
(stop_id, trip_id, station_id, stop_order, arrival_time, departure_time, estimated_arrival_time, estimated_departure_time) VALUES
-- Trip 1: KTX-Cheongryong 021 (2026-11-29) - includes real delay from screenshot
(1,  1, 1, 1, NULL,                  '2026-11-29 08:30:00', NULL,                  '2026-11-29 08:30:00'),
(2,  1, 2, 2, '2026-11-29 08:47:00', '2026-11-29 08:58:00', '2026-11-29 08:49:00', '2026-11-29 09:00:00'),
(3,  1, 3, 3, '2026-11-29 09:50:00', '2026-11-29 09:52:00', '2026-11-29 09:55:00', '2026-11-29 09:57:00'),
(4,  1, 4, 4, '2026-11-29 10:34:00', '2026-11-29 10:36:00', '2026-11-29 10:42:00', '2026-11-29 10:44:00'),
(5,  1, 5, 5, '2026-11-29 11:16:00', NULL,                  '2026-11-29 11:24:00', NULL),

-- Trip 2: KTX 003 (2026-11-30) - Seoul -> Daejeon -> Dongdaegu -> Busan
(6,  2, 2, 1, NULL,                  '2026-11-30 05:27:00', NULL,                  '2026-11-30 05:27:00'),
(7,  2, 3, 2, '2026-11-30 06:25:00', '2026-11-30 06:27:00', '2026-11-30 06:25:00', '2026-11-30 06:27:00'),
(8,  2, 4, 3, '2026-11-30 07:15:00', '2026-11-30 07:17:00', '2026-11-30 07:15:00', '2026-11-30 07:17:00'),
(9,  2, 5, 4, '2026-11-30 08:16:00', NULL,                  '2026-11-30 08:16:00', NULL),

-- Trip 3: KTX 103 (2026-11-29)
(10, 3, 2, 1, NULL,                  '2026-11-29 09:28:00', NULL,                  '2026-11-29 09:28:00'),
(11, 3, 3, 2, '2026-11-29 10:35:00', '2026-11-29 10:37:00', '2026-11-29 10:35:00', '2026-11-29 10:37:00'),
(12, 3, 4, 3, '2026-11-29 11:30:00', '2026-11-29 11:32:00', '2026-11-29 11:30:00', '2026-11-29 11:32:00'),
(13, 3, 5, 4, '2026-11-29 12:35:00', NULL,                  '2026-11-29 12:35:00', NULL),

-- Trip 4: KTX 405 (2026-10-03, Holiday - delayed 10 mins at destination)
(14, 4, 6, 1, NULL,                  '2026-10-03 10:00:00', NULL,                  '2026-10-03 10:00:00'),
(15, 4, 3, 2, '2026-10-03 10:55:00', '2026-10-03 10:57:00', '2026-10-03 11:00:00', '2026-10-03 11:02:00'),
(16, 4, 7, 3, '2026-10-03 11:50:00', NULL,                  '2026-10-03 12:00:00', NULL),

-- Trip 5: KTX-Cheongryong 9021 (2026-12-01)
(17, 5, 2, 1, NULL,                  '2026-12-01 08:58:00', NULL,                  '2026-12-01 08:58:00'),
(18, 5, 3, 2, '2026-12-01 09:50:00', '2026-12-01 09:52:00', '2026-12-01 09:50:00', '2026-12-01 09:52:00'),
(19, 5, 4, 3, '2026-12-01 10:34:00', '2026-12-01 10:36:00', '2026-12-01 10:34:00', '2026-12-01 10:36:00'),
(20, 5, 5, 4, '2026-12-01 11:16:00', NULL,                  '2026-12-01 11:16:00', NULL);

-- 1.8 FARES (Realistic KORAIL prices + intermediate segments)
INSERT INTO FARES (route_id, origin_station_id, destination_station_id, train_type, seat_class, base_price, extra_fare) VALUES
-- KTX-Cheongryong (Seoul -> Busan = 54,400 / 65,300 from screenshot)
(1, 2, 5, 'KTX-Cheongryong', 'ECONOMY',  54400, 0),
(1, 2, 5, 'KTX-Cheongryong', 'FIRST',    54400, 10900),
(1, 2, 5, 'KTX-Cheongryong', 'STANDING', 46200, 0),
(1, 1, 5, 'KTX-Cheongryong', 'ECONOMY',  57000, 0),
(1, 2, 3, 'KTX-Cheongryong', 'ECONOMY',  23700, 0),
(1, 2, 3, 'KTX-Cheongryong', 'FIRST',    23700, 9500),
(1, 3, 5, 'KTX-Cheongryong', 'ECONOMY',  36200, 0),
(1, 3, 5, 'KTX-Cheongryong', 'FIRST',    36200, 10500),
(1, 3, 5, 'KTX-Cheongryong', 'STANDING', 30800, 0),
(1, 2, 4, 'KTX-Cheongryong', 'ECONOMY',  43500, 0),
(1, 4, 5, 'KTX-Cheongryong', 'ECONOMY',  17100, 0),
-- KTX (Seoul -> Busan = 53,600 from screenshot)
(1, 2, 5, 'KTX',             'ECONOMY',  53600, 0),
(1, 2, 5, 'KTX',             'FIRST',    53600, 10900),
(1, 2, 5, 'KTX',             'STANDING', 45500, 0),
(1, 2, 3, 'KTX',             'ECONOMY',  23700, 0),
(1, 3, 5, 'KTX',             'ECONOMY',  36200, 0),
(1, 3, 5, 'KTX',             'STANDING', 30800, 0),
(1, 2, 4, 'KTX',             'ECONOMY',  43500, 0),
(1, 4, 5, 'KTX',             'ECONOMY',  17100, 0),
(1, 3, 4, 'KTX',             'ECONOMY',  19800, 0),
-- Honam KTX (Yongsan -> GwangjuSongjeong)
(2, 6, 7, 'KTX',             'ECONOMY',  46800, 0),
(2, 6, 7, 'KTX',             'FIRST',    46800, 10000),
(2, 6, 3, 'KTX',             'ECONOMY',  23500, 0),
(2, 3, 7, 'KTX',             'ECONOMY',  26000, 0);

-- 1.9 SALES_CHANNELS
INSERT INTO SALES_CHANNELS (channel_id, channel_code, channel_name, cutoff_minutes_before_dep) VALUES
(1, 'WEBSITE',         'KORAIL Website',         0),
(2, 'KORAIL_APP',      'KORAIL+ Mobile App',     0),
(3, 'VENDING_MACHINE', 'Ticket Vending Machine', 10),
(4, 'STATION_COUNTER', 'Station Ticket Counter', 0);

-- ============================================================================
-- 2. POLICY / RULE DATA
-- ============================================================================

-- 2.1 PENALTY_RULES (Official KORAIL brackets)
INSERT INTO PENALTY_RULES
(rule_id, day_type, timing_phase, min_minutes_from_dep, max_minutes_from_dep, penalty_rate, min_penalty_fee) VALUES
-- MON_THU: Before Departure
(1,  'MON_THU',         'BEFORE_DEP', 1440, NULL,  0.00, 0),     -- > 1 day (24h+): Free
(2,  'MON_THU',         'BEFORE_DEP', 180,  1440,  0.00, 0),     -- 24h ~ 3h: Free
(3,  'MON_THU',         'BEFORE_DEP', 0,    180,   0.05, 0),     -- 3h ~ Departure: 5%
-- MON_THU: After Departure
(4,  'MON_THU',         'AFTER_DEP',  0,    20,    0.15, 0),     -- < 20 min: 15%
(5,  'MON_THU',         'AFTER_DEP',  20,   60,    0.40, 0),     -- 20 ~ 60 min: 40%
(6,  'MON_THU',         'AFTER_DEP',  60,   NULL,  0.70, 0),     -- 60 min ~ Arrival: 70%
-- FRI_SUN_HOLIDAY: Before Departure
(7,  'FRI_SUN_HOLIDAY', 'BEFORE_DEP', 2880, NULL,  0.00, 400),   -- >= 2 days: 400 KRW min fee
(8,  'FRI_SUN_HOLIDAY', 'BEFORE_DEP', 1440, 2880,  0.05, 0),     -- 2 days ~ 1 day: 5%
(9,  'FRI_SUN_HOLIDAY', 'BEFORE_DEP', 180,  1440,  0.10, 0),     -- 24h ~ 3h: 10%
(10, 'FRI_SUN_HOLIDAY', 'BEFORE_DEP', 0,    180,   0.20, 0),     -- 3h ~ Departure: 20%
-- FRI_SUN_HOLIDAY: After Departure
(11, 'FRI_SUN_HOLIDAY', 'AFTER_DEP',  0,    20,    0.30, 0),     -- < 20 min: 30%
(12, 'FRI_SUN_HOLIDAY', 'AFTER_DEP',  20,   60,    0.40, 0),     -- 20 ~ 60 min: 40%
(13, 'FRI_SUN_HOLIDAY', 'AFTER_DEP',  60,   NULL,  0.70, 0);     -- 60 min ~ Arrival: 70%

-- 2.2 HOLIDAYS (Korean Public & Traditional Holidays)
INSERT INTO HOLIDAYS (holiday_date, holiday_name, is_traditional_holiday) VALUES
('2026-09-25', 'Chuseok Holiday',         TRUE),
('2026-09-26', 'Chuseok Day',             TRUE),
('2026-10-03', 'National Foundation Day', FALSE),
('2026-10-09', 'Hangeul Day',             FALSE),
('2026-12-25', 'Christmas Day',           FALSE);

-- ============================================================================
-- 3. TRANSACTION DATA
-- ============================================================================

-- 3.1 CUSTOMERS (3 identifiable types; GUEST_WEB reuses email across bookings)
INSERT INTO CUSTOMERS
(customer_id, customer_type, membership_no, full_name, phone, email, password_hash, points_balance) VALUES
(1, 'MEMBER',         'KR-10001', 'Kim Min-jun',  '010-1111-2222', 'minjun.kim@naver.com',  'Hash_MinJun_123!', 50000),
(2, 'MEMBER',         'KR-10002', 'Park Ji-soo',  '010-3333-4444', 'jisoo.park@kakao.com',  'Hash_JiSoo_456!',  60000),
(3, 'NON_MEMBER_APP', NULL,       'Lee Seo-yeon', '010-5555-6666', 'seoyeon.lee@gmail.com', 'Hash_SeoYeon_01',  0),
(4, 'GUEST_WEB',      NULL,       NULL,           NULL,            'guest.ktx@example.com', '1234567890',       0),
(5, 'GUEST_WEB',      NULL,       NULL,           NULL,            'guest.ktx@example.com', 'Abc@987654',       0),
(6, 'GUEST_WEB',      NULL,       NULL,           NULL,            'david.tran@example.com','DavidPass!2026',   0);

-- 3.2 BOOKINGS (Covers all 4 channels, 3 months Oct/Nov/Dec, and WALK_IN NULL)
INSERT INTO BOOKINGS (booking_id, booking_code, customer_id, sales_channel_id, booking_status, created_at) VALUES
(1,  'BK-20261120-001', 1,    2, 'CONFIRMED',           '2026-11-20 10:15:00'), -- MEMBER via App
(2,  'BK-20261121-002', 2,    2, 'PARTIALLY_CANCELLED', '2026-11-21 14:20:00'), -- MEMBER group booking (1 of 2 cancelled)
(3,  'BK-20261122-003', 3,    2, 'CONFIRMED',           '2026-11-22 09:00:00'), -- NON_MEMBER_APP
(4,  'BK-20261123-004', 4,    1, 'CONFIRMED',           '2026-11-23 16:40:00'), -- GUEST_WEB
(5,  'BK-20261124-005', 5,    1, 'CANCELLED',           '2026-11-24 11:00:00'), -- GUEST_WEB (cancelled, seat released)
(6,  'BK-20261125-006', NULL, 3, 'CONFIRMED',           '2026-11-25 08:10:00'), -- WALK_IN via Vending Machine
(7,  'BK-20261126-007', NULL, 4, 'CONFIRMED',           '2026-11-26 07:30:00'), -- WALK_IN via Station Counter (Standing)
(8,  'BK-20261001-008', 6,    1, 'CONFIRMED',           '2026-10-01 12:00:00'), -- Holiday booking (Lost ticket reissued & used)
(9,  'BK-20261128-009', 1,    2, 'CONFIRMED',           '2026-11-28 19:00:00'), -- Extension beyond destination (Valid)
(10, 'BK-20261129-010', NULL, 4, 'CONFIRMED',           '2026-11-29 09:20:00'), -- WALK_IN original + Illegal extension penalty
(11, 'BK-20261201-011', 2,    2, 'PARTIALLY_CANCELLED', '2026-12-01 06:10:00'); -- Dec Trip 5: 1 CONFIRMED (CHILD) + 1 CANCELLED (points > cash)

-- 3.3 TICKETS
-- Segment-based Seat Reuse examples:
--   * Seat 3 (Trip 1, Carriage 2 Seat 5A): Ticket 1 (Seoul->Daejeon, stop 2->3) & Ticket 4 (Daejeon->Busan, stop 3->5)
--   * Seat 10 (Trip 2, Carriage 13 Seat 11A): Ticket 5 (Seoul->Dongdaegu, stop 1->3) & Ticket 8 (Dongdaegu->Busan, stop 3->4)
INSERT INTO TICKETS
(ticket_id, ticket_code, booking_id, trip_id, boarding_station_id, alighting_station_id,
 boarding_stop_order, alighting_stop_order, seat_id, parent_ticket_id, seat_class, passenger_type,
 is_standing, base_fare, extra_fare, total_fare, ticket_status, issued_at, issue_type, points_used, cash_paid) VALUES
-- Ticket 1: Trip 1, Seat 3 (5A), Seoul(2)->Daejeon(3)
(1,  'TK-0001', 1,  1, 2, 3, 2, 3, 3,    NULL, 'ECONOMY',  'ADULT', FALSE, 23700, 0,     23700, 'CONFIRMED',     '2026-11-20 10:15:30', 'NORMAL',            5000,  18700),
-- Ticket 2: Trip 1, Seat 1 (1A First), Seoul(2)->Busan(5) [Group ticket 1 - CONFIRMED]
(2,  'TK-0002', 2,  1, 2, 5, 2, 5, 1,    NULL, 'FIRST',    'ADULT', FALSE, 54400, 10900, 65300, 'CONFIRMED',     '2026-11-21 14:21:00', 'NORMAL',            20000, 45300),
-- Ticket 3: Trip 1, Seat 2 (1B First), Seoul(2)->Busan(5) [Group ticket 2 - CANCELLED, penalty < cash_paid]
(3,  'TK-0003', 2,  1, 2, 5, 2, 5, 2,    NULL, 'FIRST',    'ADULT', FALSE, 54400, 10900, 65300, 'CANCELLED',     '2026-11-21 14:21:00', 'NORMAL',            40000, 25300),
-- Ticket 4: Trip 1, Seat 3 (5A REUSED!), Daejeon(3)->Busan(5)
(4,  'TK-0004', 3,  1, 3, 5, 3, 5, 3,    NULL, 'ECONOMY',  'ADULT', FALSE, 36200, 0,     36200, 'CONFIRMED',     '2026-11-22 09:01:00', 'NORMAL',            0,     36200),
-- Ticket 5: Trip 2, Seat 10 (11A), Seoul(1)->Dongdaegu(3)
(5,  'TK-0005', 4,  2, 2, 4, 1, 3, 10,   NULL, 'ECONOMY',  'ADULT', FALSE, 43500, 0,     43500, 'CONFIRMED',     '2026-11-23 16:41:00', 'NORMAL',            0,     43500),
-- Ticket 6: Trip 1, Seat 4 (5B), Seoul(2)->Busan(5) [CANCELLED, then Seat 4 re-booked by Ticket 7]
(6,  'TK-0006', 5,  1, 2, 5, 2, 5, 4,    NULL, 'ECONOMY',  'ADULT', FALSE, 54400, 0,     54400, 'CANCELLED',     '2026-11-24 11:01:00', 'NORMAL',            0,     54400),
-- Ticket 7: Trip 1, Seat 4 (5B RE-BOOKED after Ticket 6 cancelled), Haengsin(1)->Busan(5)
(7,  'TK-0007', 6,  1, 1, 5, 1, 5, 4,    NULL, 'ECONOMY',  'ADULT', FALSE, 57000, 0,     57000, 'CONFIRMED',     '2026-11-25 08:11:00', 'NORMAL',            0,     57000),
-- Ticket 8: Trip 2, Seat 10 (11A REUSED!), Dongdaegu(3)->Busan(4)
(8,  'TK-0008', 6,  2, 4, 5, 3, 4, 10,   NULL, 'ECONOMY',  'ADULT', FALSE, 17100, 0,     17100, 'CONFIRMED',     '2026-11-25 08:12:00', 'NORMAL',            0,     17100),
-- Ticket 9: Trip 1, Standing ticket (seat_id = NULL)
(9,  'TK-0009', 7,  1, 2, 5, 2, 5, NULL, NULL, 'STANDING', 'ADULT', TRUE,  46200, 0,     46200, 'CONFIRMED',     '2026-11-26 07:31:00', 'NORMAL',            0,     46200),
-- Ticket 10: Trip 4 (Holiday 2026-10-03), Seat 17 (3A), Yongsan(1)->GwangjuSongjeong(3) [Lost ticket]
(10, 'TK-0010', 8,  4, 6, 7, 1, 3, 17,   NULL, 'ECONOMY',  'ADULT', FALSE, 46800, 0,     46800, 'LOST_REISSUED', '2026-10-01 12:01:00', 'NORMAL',            0,     46800),
-- Ticket 11: Re-issued ticket linked to Ticket 10
(11, 'TK-0011', 8,  4, 6, 7, 1, 3, 18,   10,   'ECONOMY',  'ADULT', FALSE, 46800, 0,     46800, 'CONFIRMED',     '2026-10-03 09:45:00', 'LOST_REISSUE',      0,     46800),
-- Ticket 12: Trip 3, Seat 14 (8A), Seoul(1)->Daejeon(2) [Kim Min-jun original]
(12, 'TK-0012', 9,  3, 2, 3, 1, 2, 14,   NULL, 'ECONOMY',  'ADULT', FALSE, 23700, 0,     23700, 'CONFIRMED',     '2026-11-28 19:01:00', 'NORMAL',            23700, 0),
-- Ticket 13: Valid extension linked to Ticket 12 (Daejeon(2)->Busan(4), same Seat 14)
(13, 'TK-0013', 9,  3, 3, 5, 2, 4, 14,   12,   'ECONOMY',  'ADULT', FALSE, 36200, 0,     36200, 'CONFIRMED',     '2026-11-29 10:20:00', 'EXTENSION_VALID',   0,     36200),
-- Ticket 14: Trip 3, Seat 15 (8B), Seoul(1)->Daejeon(2) [WALK_IN original]
(14, 'TK-0014', 10, 3, 2, 3, 1, 2, 15,   NULL, 'ECONOMY',  'ADULT', FALSE, 23700, 0,     23700, 'CONFIRMED',     '2026-11-29 09:21:00', 'NORMAL',            0,     23700),
-- Ticket 15: Illegal extension penalty linked to Ticket 14 (Daejeon(2)->Dongdaegu(3), 50% penalty surcharge)
(15, 'TK-0015', 10, 3, 3, 4, 2, 3, 15,   14,   'ECONOMY',  'ADULT', FALSE, 19800, 9900,  29700, 'CONFIRMED',     '2026-11-29 11:10:00', 'EXTENSION_ILLEGAL', 0,     29700),
-- Ticket 16: Trip 5 (2026-12-01), Seat 7 (6A), Seoul(1)->Busan(4) [CHILD 50% discount = 27,200 KRW]
(16, 'TK-0016', 11, 5, 2, 5, 1, 4, 7,    NULL, 'ECONOMY',  'CHILD', FALSE, 27200, 0,     27200, 'CONFIRMED',     '2026-12-01 06:11:00', 'NORMAL',            0,     27200),
-- Ticket 17: Trip 5 (2026-12-01), Seat 8 (6B), Seoul(1)->Busan(4) [CANCELLED 20 mins AFTER dep -> penalty 40% = 21,760 > cash_paid 4,400!]
(17, 'TK-0017', 11, 5, 2, 5, 1, 4, 8,    NULL, 'ECONOMY',  'ADULT', FALSE, 54400, 0,     54400, 'CANCELLED',     '2026-12-01 06:11:00', 'NORMAL',            50000, 4400),
-- Ticket 18: Trip 5 (2026-12-01), Seat 6 (1A First), Seoul(1)->Busan(4) [EARLY_DISEMBARK at Daejeon -> REFUNDED]
(18, 'TK-0018', 11, 5, 2, 5, 1, 4, 6,    NULL, 'FIRST',    'ADULT', FALSE, 54400, 10900, 65300, 'REFUNDED',      '2026-12-01 06:12:00', 'NORMAL',            0,     65300);

-- 3.4 TICKET_SEGMENTS (leg_order = boarding_stop_order .. alighting_stop_order - 1)
INSERT INTO TICKET_SEGMENTS (ticket_id, trip_id, seat_id, leg_order, segment_status) VALUES
-- Ticket 1 (Trip 1, Seat 3, stop 2->3 => leg 2)
(1,  1, 3,  2, 'ACTIVE'),
-- Ticket 2 (Trip 1, Seat 1, stop 2->5 => legs 2, 3, 4)
(2,  1, 1,  2, 'ACTIVE'), (2,  1, 1,  3, 'ACTIVE'), (2,  1, 1,  4, 'ACTIVE'),
-- Ticket 3 (Trip 1, Seat 2, CANCELLED => RELEASED)
(3,  1, 2,  2, 'RELEASED'), (3,  1, 2,  3, 'RELEASED'), (3,  1, 2,  4, 'RELEASED'),
-- Ticket 4 (Trip 1, Seat 3 REUSED, stop 3->5 => legs 3, 4)
(4,  1, 3,  3, 'ACTIVE'), (4,  1, 3,  4, 'ACTIVE'),
-- Ticket 5 (Trip 2, Seat 10, stop 1->3 => legs 1, 2)
(5,  2, 10, 1, 'ACTIVE'), (5,  2, 10, 2, 'ACTIVE'),
-- Ticket 6 (Trip 1, Seat 4, CANCELLED => RELEASED)
(6,  1, 4,  2, 'RELEASED'), (6,  1, 4,  3, 'RELEASED'), (6,  1, 4,  4, 'RELEASED'),
-- Ticket 7 (Trip 1, Seat 4 RE-BOOKED, stop 1->5 => legs 1, 2, 3, 4)
(7,  1, 4,  1, 'ACTIVE'), (7,  1, 4,  2, 'ACTIVE'), (7,  1, 4,  3, 'ACTIVE'), (7,  1, 4,  4, 'ACTIVE'),
-- Ticket 8 (Trip 2, Seat 10 REUSED, stop 3->4 => leg 3)
(8,  2, 10, 3, 'ACTIVE'),
-- Ticket 10 (Trip 4, Seat 17, LOST_REISSUED => RELEASED)
(10, 4, 17, 1, 'RELEASED'), (10, 4, 17, 2, 'RELEASED'),
-- Ticket 11 (Trip 4, Seat 18, stop 1->3 => legs 1, 2)
(11, 4, 18, 1, 'ACTIVE'), (11, 4, 18, 2, 'ACTIVE'),
-- Ticket 12 (Trip 3, Seat 14, stop 1->2 => leg 1)
(12, 3, 14, 1, 'ACTIVE'),
-- Ticket 13 (Trip 3, Seat 14, stop 2->4 => legs 2, 3)
(13, 3, 14, 2, 'ACTIVE'), (13, 3, 14, 3, 'ACTIVE'),
-- Ticket 14 (Trip 3, Seat 15, stop 1->2 => leg 1)
(14, 3, 15, 1, 'ACTIVE'),
-- Ticket 15 (Trip 3, Seat 15, stop 2->3 => leg 2)
(15, 3, 15, 2, 'ACTIVE'),
-- Ticket 16 (Trip 5, Seat 7, stop 1->4 => legs 1, 2, 3)
(16, 5, 7,  1, 'ACTIVE'), (16, 5, 7,  2, 'ACTIVE'), (16, 5, 7,  3, 'ACTIVE'),
-- Ticket 17 (Trip 5, Seat 8, CANCELLED => RELEASED)
(17, 5, 8,  1, 'RELEASED'), (17, 5, 8,  2, 'RELEASED'), (17, 5, 8,  3, 'RELEASED'),
-- Ticket 18 (Trip 5, Seat 6, EARLY_DISEMBARK => leg 1 active/used, legs 2, 3 released)
(18, 5, 6,  1, 'ACTIVE'), (18, 5, 6,  2, 'RELEASED'), (18, 5, 6,  3, 'RELEASED');

-- 3.5 PAYMENTS (Covers all payment types + 1 FAILED retry)
INSERT INTO PAYMENTS
(booking_id, payment_method, points_used, cash_paid, masked_card_no, gateway_txn_id, payment_status, paid_at) VALUES
(1,  'KAKAOPAY',     5000,  18700, NULL,                  'TXN-KKP-0001', 'SUCCESS', '2026-11-20 10:15:25'),
(2,  'TOSSPAY',      60000, 70600, NULL,                  'TXN-TSP-0002', 'SUCCESS', '2026-11-21 14:20:50'),
(3,  'KOREAN_CARD',  0,     36200, '****-****-****-1234', 'TXN-KCD-0003', 'SUCCESS', '2026-11-22 09:00:50'),
(4,  'FOREIGN_CARD', 0,     43500, '4111-****-****-9999', 'TXN-FCD-0004', 'FAILED',  '2026-11-23 16:40:20'),
(4,  'FOREIGN_CARD', 0,     43500, '5500-****-****-8888', 'TXN-FCD-0005', 'SUCCESS', '2026-11-23 16:40:55'),
(5,  'FOREIGN_CARD', 0,     54400, '4111-****-****-7777', 'TXN-FCD-0006', 'SUCCESS', '2026-11-24 11:00:45'),
(6,  'KOREAN_CARD',  0,     74100, '****-****-****-5678', 'TXN-KCD-0007', 'SUCCESS', '2026-11-25 08:10:50'),
(7,  'CASH',         0,     46200, NULL,                  'TXN-CSH-0008', 'SUCCESS', '2026-11-26 07:30:40'),
(8,  'FOREIGN_CARD', 0,     46800, '4111-****-****-3333', 'TXN-FCD-0009', 'SUCCESS', '2026-10-01 12:00:50'),
(8,  'FOREIGN_CARD', 0,     46800, '4111-****-****-3333', 'TXN-FCD-0010', 'SUCCESS', '2026-10-03 09:44:50'),
(9,  'POINTS_ONLY',  23700, 0,     NULL,                  'TXN-PTS-0011', 'SUCCESS', '2026-11-28 19:00:45'),
(9,  'NAVERPAY',     0,     36200, NULL,                  'TXN-NVP-0012', 'SUCCESS', '2026-11-29 10:19:50'),
(10, 'CASH',         0,     23700, NULL,                  'TXN-CSH-0013', 'SUCCESS', '2026-11-29 09:20:45'),
(10, 'CASH',         0,     29700, NULL,                  'TXN-CSH-0014', 'SUCCESS', '2026-11-29 11:09:45'),
(11, 'KAKAOPAY',     50000, 96900, NULL,                  'TXN-KKP-0015', 'SUCCESS', '2026-12-01 06:10:45');

-- 3.6 REFUNDS (Covers group partial cancel, guest cancel, lost ticket, AFTER_DEP penalty > cash_paid, and early disembark)
INSERT INTO REFUNDS
(ticket_id, penalty_rule_id, refund_channel_id, refund_reason, penalty_rate_applied, penalty_fee,
 refund_cash_amount, refund_points_amount, refunded_at, attendant_verified) VALUES
-- Ticket 3: cancelled 5% before departure on weekend/2-1 day bracket (Rule 8: 5% of 65,300 = 3,265 KRW)
(3,  8,    2, 'CUSTOMER_CANCEL', 0.05, 3265,  22035, 40000, '2026-11-27 15:00:00', FALSE),
-- Ticket 6: cancelled > 2 days before departure on Sun (Rule 7: 400 KRW min fee)
(6,  7,    1, 'CUSTOMER_CANCEL', 0.00, 400,   54000, 0,     '2026-11-24 18:00:00', FALSE),
-- Ticket 10: lost ticket refund at Station Counter (fixed 400 KRW handling fee, penalty_rule_id = NULL, attendant_verified = TRUE)
(10, NULL, 4, 'LOST_TICKET',     0.00, 400,   46400, 0,     '2026-10-03 12:30:00', TRUE),
-- Ticket 17: cancelled 25 mins AFTER departure on Tue (Rule 5: 40% of 54,400 = 21,760 > cash_paid 4,400 => 0 cash, 32,640 pts refunded)
(17, 5,    4, 'CUSTOMER_CANCEL', 0.40, 21760, 0,     32640, '2026-12-01 09:23:00', FALSE),
-- Ticket 18: early disembarkation at Daejeon (used 33,200 First fare, 5% fee on unused 32,100 = 1,605 => refund 30,495, attendant_verified = TRUE)
(18, NULL, 4, 'EARLY_DISEMBARK', 0.05, 1605,  30495, 0,     '2026-12-01 09:55:00', TRUE);
