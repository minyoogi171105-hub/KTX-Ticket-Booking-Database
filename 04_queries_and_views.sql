-- ============================================================================
-- KTX TICKET BOOKING DATABASE - VIEWS & ANALYTICAL QUERIES (MySQL 8.0+)
-- File: 04_queries_and_views.sql
-- Description: Creates 3 business VIEWs and executes Basic + Complex SQL
--              queries (JOIN, CTE, Window Functions) answering BQ-01 .. BQ-07.
-- ============================================================================

USE ktx_ticket_db;

-- ============================================================================
-- PART 1: DATABASE VIEWS (7.2)
-- ============================================================================

-- View 1: Available seats for every valid (trip, boarding_station, alighting_station) segment
CREATE OR REPLACE VIEW v_available_seats_by_segment AS
SELECT
    t.trip_id,
    t.trip_code,
    t.departure_date,
    tr.train_type,
    sb.station_id   AS boarding_station_id,
    stb.station_name AS boarding_station,
    sb.stop_order   AS boarding_stop_order,
    sa.station_id   AS alighting_station_id,
    sta.station_name AS alighting_station,
    sa.stop_order   AS alighting_stop_order,
    c.carriage_no,
    c.seat_class,
    s.seat_id,
    s.seat_no
FROM TRIPS t
JOIN TRAINS tr         ON t.train_id = tr.train_id
JOIN SCHEDULE_STOPS sb ON t.trip_id = sb.trip_id
JOIN SCHEDULE_STOPS sa ON t.trip_id = sa.trip_id AND sa.stop_order > sb.stop_order
JOIN STATIONS stb      ON sb.station_id = stb.station_id
JOIN STATIONS sta      ON sa.station_id = sta.station_id
JOIN CARRIAGES c       ON tr.train_id = c.train_id
JOIN SEATS s           ON c.carriage_id = s.carriage_id
WHERE t.trip_status IN ('SCHEDULED', 'DELAYED')
  AND NOT EXISTS (
      SELECT 1
      FROM TICKET_SEGMENTS ts
      WHERE ts.trip_id = t.trip_id
        AND ts.seat_id = s.seat_id
        AND ts.segment_status = 'ACTIVE'
        AND ts.leg_order >= sb.stop_order
        AND ts.leg_order <  sa.stop_order
  );

-- View 2: Route, Train Type & Seat Class Revenue Summary (Gross vs Refunds vs Net)
CREATE OR REPLACE VIEW v_route_revenue_summary AS
SELECT
    DATE_FORMAT(tk.issued_at, '%Y-%m') AS revenue_month,
    r.route_code,
    tr.train_type,
    tk.seat_class,
    COUNT(tk.ticket_id)                AS total_tickets_issued,
    SUM(tk.base_fare)                  AS gross_base_fare,
    SUM(tk.extra_fare)                 AS gross_extra_fare,
    SUM(tk.total_fare)                 AS gross_total_fare,
    COALESCE(SUM(rf.refund_cash_amount + rf.refund_points_amount), 0) AS total_refunded_value,
    COALESCE(SUM(rf.penalty_fee), 0)   AS total_penalty_collected,
    SUM(tk.total_fare) - COALESCE(SUM(rf.refund_cash_amount + rf.refund_points_amount), 0) AS net_revenue
FROM TICKETS tk
JOIN TRIPS t         ON tk.trip_id = t.trip_id
JOIN ROUTES r        ON t.route_id = r.route_id
JOIN TRAINS tr       ON t.train_id = tr.train_id
LEFT JOIN REFUNDS rf ON tk.ticket_id = rf.ticket_id
WHERE tk.ticket_status <> 'PENDING'
GROUP BY DATE_FORMAT(tk.issued_at, '%Y-%m'), r.route_code, tr.train_type, tk.seat_class;

-- View 3: Trip & Stop Delay Performance
CREATE OR REPLACE VIEW v_trip_delay_performance AS
SELECT
    t.trip_id,
    t.trip_code,
    t.departure_date,
    tr.train_type,
    st.station_name,
    ss.stop_order,
    ss.arrival_time,
    ss.estimated_arrival_time,
    TIMESTAMPDIFF(MINUTE, ss.arrival_time, ss.estimated_arrival_time) AS arrival_delay_mins,
    ss.departure_time,
    ss.estimated_departure_time,
    TIMESTAMPDIFF(MINUTE, ss.departure_time, ss.estimated_departure_time) AS departure_delay_mins
FROM SCHEDULE_STOPS ss
JOIN TRIPS t     ON ss.trip_id = t.trip_id
JOIN TRAINS tr   ON t.train_id = tr.train_id
JOIN STATIONS st ON ss.station_id = st.station_id;

-- Quick View checks
SELECT * FROM v_available_seats_by_segment WHERE trip_id = 1 AND boarding_station = 'Seoul' AND alighting_station = 'Busan';
SELECT * FROM v_route_revenue_summary ORDER BY revenue_month, net_revenue DESC;
SELECT * FROM v_trip_delay_performance WHERE arrival_delay_mins > 0 OR departure_delay_mins > 0;

-- ============================================================================
-- PART 2: BASIC SQL QUERIES (CORE LOOKUPS)
-- ============================================================================

-- Q00A: Search available trains & fares from Seoul to Busan on 2026-11-29
SELECT
    t.trip_code,
    tr.train_type,
    sb.departure_time,
    sa.arrival_time,
    TIMEDIFF(sa.arrival_time, sb.departure_time) AS travel_time,
    (fe.base_price + fe.extra_fare)              AS economy_fare,
    (ff.base_price + ff.extra_fare)              AS first_class_fare,
    COUNT(DISTINCT CASE WHEN v.seat_class = 'ECONOMY' THEN v.seat_id END) AS available_economy_seats,
    COUNT(DISTINCT CASE WHEN v.seat_class = 'FIRST'   THEN v.seat_id END) AS available_first_seats
FROM TRIPS t
JOIN TRAINS tr         ON t.train_id = tr.train_id
JOIN SCHEDULE_STOPS sb ON t.trip_id = sb.trip_id
JOIN SCHEDULE_STOPS sa ON t.trip_id = sa.trip_id AND sa.stop_order > sb.stop_order
JOIN STATIONS stb      ON sb.station_id = stb.station_id AND stb.station_name = 'Seoul'
JOIN STATIONS sta      ON sa.station_id = sta.station_id AND sta.station_name = 'Busan'
LEFT JOIN FARES fe     ON fe.route_id = t.route_id AND fe.origin_station_id = stb.station_id
                      AND fe.destination_station_id = sta.station_id
                      AND fe.train_type = tr.train_type AND fe.seat_class = 'ECONOMY'
LEFT JOIN FARES ff     ON ff.route_id = t.route_id AND ff.origin_station_id = stb.station_id
                      AND ff.destination_station_id = sta.station_id
                      AND ff.train_type = tr.train_type AND ff.seat_class = 'FIRST'
LEFT JOIN v_available_seats_by_segment v
       ON v.trip_id = t.trip_id
      AND v.boarding_station_id = stb.station_id
      AND v.alighting_station_id = sta.station_id
WHERE t.departure_date = '2026-11-29'
GROUP BY t.trip_id, t.trip_code, tr.train_type, sb.departure_time, sa.arrival_time,
         fe.base_price, fe.extra_fare, ff.base_price, ff.extra_fare
ORDER BY sb.departure_time;

-- Q00B: [MY TICKET] Guest Web ticket lookup (case-sensitive password check)
SELECT
    b.booking_code,
    tk.ticket_code,
    t.trip_code,
    t.departure_date,
    stb.station_name AS boarding_station,
    sta.station_name AS alighting_station,
    tk.seat_class,
    tk.total_fare,
    tk.ticket_status
FROM CUSTOMERS c
JOIN BOOKINGS b   ON c.customer_id = b.customer_id
JOIN TICKETS tk   ON b.booking_id = tk.booking_id
JOIN TRIPS t      ON tk.trip_id = t.trip_id
JOIN STATIONS stb ON tk.boarding_station_id = stb.station_id
JOIN STATIONS sta ON tk.alighting_station_id = sta.station_id
WHERE c.email = 'guest.ktx@example.com'
  AND c.password_hash = '1234567890';

-- ============================================================================
-- PART 3: COMPLEX SQL QUERIES ANSWERING BQ-01 .. BQ-07 (7.1)
-- ============================================================================

-- Q01 (BQ-01): Monthly Net Revenue & First-Class Extra Fare Contribution with Ranking
WITH MonthlyRevenue AS (
    SELECT
        revenue_month,
        route_code,
        train_type,
        seat_class,
        total_tickets_issued,
        gross_base_fare,
        gross_extra_fare,
        gross_total_fare,
        total_refunded_value,
        net_revenue
    FROM v_route_revenue_summary
)
SELECT
    revenue_month,
    route_code,
    train_type,
    seat_class,
    total_tickets_issued,
    gross_base_fare,
    gross_extra_fare,
    gross_total_fare,
    total_refunded_value,
    net_revenue,
    ROUND(gross_extra_fare * 100.0 / NULLIF(SUM(gross_total_fare) OVER (PARTITION BY revenue_month), 0), 2) AS extra_fare_pct_of_gross,
    ROUND(net_revenue * 100.0 / NULLIF(SUM(net_revenue) OVER (PARTITION BY revenue_month), 0), 2)           AS net_revenue_share_pct,
    RANK() OVER (PARTITION BY revenue_month ORDER BY net_revenue DESC) AS monthly_rank
FROM MonthlyRevenue
ORDER BY revenue_month, monthly_rank;

-- Q02 (BQ-02): Seat Occupancy Rate & Segment-based Seat Reuse Gain per Trip
-- Excludes EXTENSION_VALID / EXTENSION_ILLEGAL so same-passenger extensions are not counted as new seat reuse
WITH TripCapacity AS (
    SELECT
        t.trip_id,
        t.trip_code,
        t.departure_date,
        COUNT(DISTINCT s.seat_id) AS physical_seats,
        (SELECT MAX(stop_order) - 1 FROM SCHEDULE_STOPS ss WHERE ss.trip_id = t.trip_id) AS total_legs
    FROM TRIPS t
    JOIN CARRIAGES c ON t.train_id = c.train_id
    JOIN SEATS s     ON c.carriage_id = s.carriage_id
    GROUP BY t.trip_id, t.trip_code, t.departure_date
),
TripUsage AS (
    SELECT
        tk.trip_id,
        COUNT(DISTINCT CASE WHEN tk.is_standing = FALSE AND tk.ticket_status = 'CONFIRMED'
                             AND tk.issue_type IN ('NORMAL', 'LOST_REISSUE') THEN tk.ticket_id END) AS confirmed_seated_tickets,
        COUNT(DISTINCT CASE WHEN tk.is_standing = FALSE AND tk.ticket_status = 'CONFIRMED'
                             AND tk.issue_type IN ('NORMAL', 'LOST_REISSUE') THEN tk.seat_id END)   AS unique_seats_used,
        (SELECT COUNT(*) FROM TICKET_SEGMENTS ts WHERE ts.trip_id = tk.trip_id AND ts.segment_status = 'ACTIVE') AS active_seat_legs
    FROM TICKETS tk
    GROUP BY tk.trip_id
)
SELECT
    tc.trip_code,
    tc.departure_date,
    tc.physical_seats,
    (tc.physical_seats * tc.total_legs) AS total_seat_leg_capacity,
    COALESCE(tu.active_seat_legs, 0)    AS active_seat_legs,
    ROUND(COALESCE(tu.active_seat_legs, 0) * 100.0 / NULLIF(tc.physical_seats * tc.total_legs, 0), 2) AS segment_occupancy_pct,
    COALESCE(tu.confirmed_seated_tickets, 0) AS confirmed_seated_tickets,
    COALESCE(tu.unique_seats_used, 0)        AS unique_seats_used,
    (COALESCE(tu.confirmed_seated_tickets, 0) - COALESCE(tu.unique_seats_used, 0)) AS extra_passengers_via_reuse
FROM TripCapacity tc
LEFT JOIN TripUsage tu ON tc.trip_id = tu.trip_id
ORDER BY extra_passengers_via_reuse DESC, segment_occupancy_pct DESC;

-- Q03 (BQ-03): Peak Departure Hours & Hottest Origin-Destination Segments (incl. Standing)
SELECT
    HOUR(ss.departure_time) AS departure_hour,
    stb.station_name        AS boarding_station,
    sta.station_name        AS alighting_station,
    COUNT(tk.ticket_id)     AS total_tickets,
    SUM(CASE WHEN tk.is_standing = TRUE THEN 1 ELSE 0 END) AS standing_tickets,
    DENSE_RANK() OVER (ORDER BY COUNT(tk.ticket_id) DESC)  AS demand_rank
FROM TICKETS tk
JOIN SCHEDULE_STOPS ss ON tk.trip_id = ss.trip_id AND tk.boarding_stop_order = ss.stop_order
JOIN STATIONS stb      ON tk.boarding_station_id = stb.station_id
JOIN STATIONS sta      ON tk.alighting_station_id = sta.station_id
WHERE tk.ticket_status IN ('CONFIRMED', 'REFUNDED')
GROUP BY HOUR(ss.departure_time), stb.station_name, sta.station_name
ORDER BY total_tickets DESC, departure_hour;

-- Q04 (BQ-04): Sales Channel, Payment Method Distribution & Member Points Usage
SELECT
    sc.channel_name,
    p.payment_method,
    COUNT(DISTINCT p.booking_id) AS successful_bookings,
    SUM(p.cash_paid)             AS total_cash_paid,
    SUM(p.points_used)           AS total_points_used,
    ROUND(SUM(p.points_used) * 100.0 / NULLIF(SUM(p.cash_paid + p.points_used), 0), 2) AS points_usage_pct,
    ROUND(SUM(p.cash_paid + p.points_used) * 100.0 / SUM(SUM(p.cash_paid + p.points_used)) OVER (), 2) AS share_of_total_pct
FROM PAYMENTS p
JOIN BOOKINGS b        ON p.booking_id = b.booking_id
JOIN SALES_CHANNELS sc ON b.sales_channel_id = sc.channel_id
WHERE p.payment_status = 'SUCCESS'
GROUP BY sc.channel_name, p.payment_method
ORDER BY total_cash_paid + total_points_used DESC;

-- Q05 (BQ-05): Cancellation & Penalty Analysis (MON_THU vs FRI_SUN_HOLIDAY & Timing Phase)
WITH TicketCancelContext AS (
    SELECT
        tk.ticket_id,
        tk.ticket_status,
        ss.departure_time,
        CASE
            WHEN DAYOFWEEK(ss.departure_time) IN (1, 6, 7)
              OR EXISTS (SELECT 1 FROM HOLIDAYS h WHERE h.holiday_date = DATE(ss.departure_time))
            THEN 'FRI_SUN_HOLIDAY'
            ELSE 'MON_THU'
        END AS day_type,
        rf.refund_reason,
        pr.timing_phase,
        rf.penalty_fee
    FROM TICKETS tk
    JOIN SCHEDULE_STOPS ss     ON tk.trip_id = ss.trip_id AND tk.boarding_stop_order = ss.stop_order
    LEFT JOIN REFUNDS rf       ON tk.ticket_id = rf.ticket_id
    LEFT JOIN PENALTY_RULES pr ON rf.penalty_rule_id = pr.rule_id
    WHERE tk.ticket_status <> 'PENDING'
)
SELECT
    day_type,
    COALESCE(timing_phase, 'N/A (No Cancel / Fixed)') AS timing_phase,
    COUNT(ticket_id) AS tickets_in_phase,
    SUM(COUNT(ticket_id)) OVER (PARTITION BY day_type) AS total_day_type_tickets,
    SUM(CASE WHEN refund_reason = 'CUSTOMER_CANCEL' THEN 1 ELSE 0 END) AS cancelled_tickets,
    ROUND(
        SUM(CASE WHEN refund_reason = 'CUSTOMER_CANCEL' THEN 1 ELSE 0 END) * 100.0
        / NULLIF(SUM(COUNT(ticket_id)) OVER (PARTITION BY day_type), 0),
        2
    ) AS cancel_rate_of_day_type_pct,
    COALESCE(SUM(CASE WHEN refund_reason = 'CUSTOMER_CANCEL' THEN penalty_fee ELSE 0 END), 0) AS cancel_penalty_revenue
FROM TicketCancelContext
GROUP BY day_type, COALESCE(timing_phase, 'N/A (No Cancel / Fixed)')
ORDER BY day_type, cancel_penalty_revenue DESC;

-- Q06 (BQ-06): Train & Stop Delay Frequency and Average Delay Minutes
SELECT
    trip_code,
    departure_date,
    train_type,
    COUNT(CASE WHEN arrival_delay_mins > 0 OR departure_delay_mins > 0 THEN 1 END) AS delayed_stops_count,
    ROUND(AVG(GREATEST(COALESCE(arrival_delay_mins, 0), COALESCE(departure_delay_mins, 0))), 1) AS avg_delay_mins,
    MAX(GREATEST(COALESCE(arrival_delay_mins, 0), COALESCE(departure_delay_mins, 0))) AS max_delay_mins
FROM v_trip_delay_performance
GROUP BY trip_id, trip_code, departure_date, train_type
HAVING delayed_stops_count > 0
ORDER BY avg_delay_mins DESC;

-- Q07 (BQ-07): Post-booking Special Cases (Early Disembark, Valid/Illegal Extension, Lost Ticket)
SELECT
    CASE
        WHEN tk.issue_type <> 'NORMAL' THEN tk.issue_type
        ELSE rf.refund_reason
    END AS special_case_type,
    COUNT(tk.ticket_id) AS case_count,
    SUM(tk.total_fare)  AS total_ticket_value,
    SUM(CASE WHEN tk.issue_type = 'EXTENSION_ILLEGAL' THEN tk.extra_fare ELSE 0 END) AS illegal_penalty_surcharge,
    COALESCE(SUM(rf.penalty_fee), 0) AS refund_handling_fee,
    COALESCE(SUM(rf.refund_cash_amount + rf.refund_points_amount), 0) AS total_refunded_out
FROM TICKETS tk
LEFT JOIN REFUNDS rf ON tk.ticket_id = rf.ticket_id
WHERE tk.issue_type <> 'NORMAL'
   OR rf.refund_reason IN ('EARLY_DISEMBARK', 'LOST_TICKET')
GROUP BY
    CASE
        WHEN tk.issue_type <> 'NORMAL' THEN tk.issue_type
        ELSE rf.refund_reason
    END
ORDER BY case_count DESC;
