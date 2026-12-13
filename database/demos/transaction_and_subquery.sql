-- transaction_and_subquery.sql | Developer | IV: Subqueries and Transactions
-- Run in your SQL client AFTER ./build.sh and 03_sample_data.sql.
-- Fill in these ids from 03_sample_data.sql before running Part 2:
SET @tutee      = 2;   -- an Active tutee with no booking on the slots below, not blocked
SET @slot_open  = 2;   -- a future slot with at least one free seat
SET @slot_full  = 1;   -- a future slot where seats_taken = max_tutees
USE tutorlink;

-- ======================= PART 1: SUBQUERIES =======================

-- 1) Scalar subquery in HAVING: tutors whose average rating beats the overall average.
SELECT s.tutor_id, ROUND(AVG(f.rating), 2) AS tutor_avg
FROM feedback f
JOIN bookings b            ON b.booking_id = f.booking_id
JOIN availability_slots s  ON s.slot_id    = b.slot_id
GROUP BY s.tutor_id
HAVING AVG(f.rating) > (SELECT AVG(rating) FROM feedback);

-- 2) Correlated subquery: does the stored seats_taken match the real number of active bookings?
--    (Should return no rows. Any row = the counter drifted.)
SELECT s.slot_id, s.seats_taken,
       (SELECT COUNT(*) FROM bookings b
         WHERE b.slot_id = s.slot_id AND b.booking_status = 'Booked') AS actual_booked
FROM availability_slots s
WHERE s.seats_taken <> (SELECT COUNT(*) FROM bookings b
                         WHERE b.slot_id = s.slot_id AND b.booking_status = 'Booked');

-- 3) NOT EXISTS + subquery on Roles: tutees who have never booked anything.
SELECT u.user_id, u.first_name, u.last_name
FROM users u
WHERE u.role_id = (SELECT role_id FROM roles WHERE role_name = 'Tutee')
  AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.tutee_id = u.user_id);

-- 4) Derived table + scalar subquery: subjects requested more than the average subject.
SELECT r.subject_id, r.requests
FROM (SELECT s.subject_id, COUNT(*) AS requests
        FROM bookings b JOIN availability_slots s ON s.slot_id = b.slot_id
       GROUP BY s.subject_id) AS r
WHERE r.requests > (SELECT AVG(x.requests)
                      FROM (SELECT COUNT(*) AS requests
                              FROM bookings b JOIN availability_slots s ON s.slot_id = b.slot_id
                             GROUP BY s.subject_id) AS x);

-- 5) IN subquery: approved tutors that currently have NO open future slot.
SELECT ts.tutor_id, ts.subject_id
FROM tutor_subjects ts
WHERE ts.tutor_id NOT IN (SELECT tutor_id FROM availability_slots
                           WHERE slot_status = 'Open'
                             AND TIMESTAMP(slot_date, start_time) > NOW());

-- ======================= PART 2: TRANSACTIONS =======================

-- A) Successful booking = COMMIT. Seats go up by 1, slot flips to Full if it was the last seat.
CALL sp_book_slot(@tutee, @slot_open, 'Need help with limits');
SELECT slot_id, seats_taken, max_tutees, slot_status FROM availability_slots WHERE slot_id = @slot_open;
SELECT booking_id, booking_status FROM bookings WHERE tutee_id = @tutee AND slot_id = @slot_open;

-- B) Failed booking = ROLLBACK. Expect: ERROR 1644 (45000): Slot is full
--    Afterwards nothing changed: seats_taken is the same as before.
CALL sp_book_slot(@tutee, @slot_full, 'This should fail');
SELECT slot_id, seats_taken, slot_status FROM availability_slots WHERE slot_id = @slot_full;

-- C) Cancellation reopens the seat (and a Full slot becomes Open again).
SET @bid = (SELECT booking_id FROM bookings WHERE tutee_id = @tutee AND slot_id = @slot_open AND booking_status = 'Booked');
CALL sp_cancel_booking(@bid, @tutee);
SELECT slot_id, seats_taken, slot_status FROM availability_slots WHERE slot_id = @slot_open;

-- D) Atomic rebook: if the new slot is full, the old booking is KEPT (everything rolls back).
CALL sp_book_slot(@tutee, @slot_open, 'for rebook demo');
SET @bid = (SELECT booking_id FROM bookings WHERE tutee_id = @tutee AND slot_id = @slot_open AND booking_status = 'Booked');
CALL sp_rebook_slot(@bid, @tutee, @slot_full, NULL);          -- expect: Slot is full
SELECT booking_id, slot_id, booking_status FROM bookings WHERE booking_id = @bid;   -- still Booked on the old slot

-- E) Manual transaction with SAVEPOINT (shows partial rollback).
START TRANSACTION;
  UPDATE bookings SET topic_notes = 'step 1' WHERE booking_id = @bid;
  SAVEPOINT after_step1;
  UPDATE bookings SET topic_notes = 'step 2 (will be undone)' WHERE booking_id = @bid;
  ROLLBACK TO SAVEPOINT after_step1;
COMMIT;
SELECT booking_id, topic_notes FROM bookings WHERE booking_id = @bid;   -- 'step 1'

-- Cleanup for the next run
CALL sp_cancel_booking(@bid, @tutee);
