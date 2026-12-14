-- transaction_and_subquery.sql | Developer | IV: Subqueries and Transactions
-- Run in your SQL client AFTER ./build.sh and 03_sample_data.sql.
-- Ids below match 03_sample_data.sql: slot 5 = open (3 seats, 0 taken), slot 1 = full (3/3), tutee 5 = Kyla.
SET @tutee      = 5;
SET @slot_open  = 5;
SET @slot_full  = 1;
USE tutorlink;

-- If the sample dates have already passed, move the open slot to 2 days from now so booking is allowed.
UPDATE availability_slots SET slot_date = CURDATE() + INTERVAL 2 DAY
 WHERE slot_id = @slot_open AND TIMESTAMP(slot_date, start_time) <= NOW();

-- ======================= PART 1: SUBQUERIES =======================

-- 1) Scalar subquery in HAVING: tutors whose average rating beats the overall average.
SELECT s.tutor_id, ROUND(AVG(f.rating), 2) AS tutor_avg
FROM feedback f
JOIN bookings b            ON b.booking_id = f.booking_id
JOIN availability_slots s  ON s.slot_id    = b.slot_id
GROUP BY s.tutor_id
HAVING AVG(f.rating) > (SELECT AVG(rating) FROM feedback);

-- 2) Correlated subquery: does the stored seats_taken match the real number of non-cancelled bookings (Booked, Completed, No-Show all hold a seat)?
--    (Should return no rows. Any row = the counter drifted.)
SELECT s.slot_id, s.seats_taken,
       (SELECT COUNT(*) FROM bookings b
         WHERE b.slot_id = s.slot_id AND b.booking_status <> 'Cancelled') AS actual_booked
FROM availability_slots s
WHERE s.seats_taken <> (SELECT COUNT(*) FROM bookings b
                         WHERE b.slot_id = s.slot_id AND b.booking_status <> 'Cancelled');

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

-- ======================= PART 3: ERROR HANDLING AND WORKFLOWS =======================
-- Run one statement at a time on a fresh ./build.sh. Lines marked "expect" must FAIL.
CALL sp_book_slot(2, 5, NULL);        -- expect: Only a tutee can book a session
INSERT INTO attendance (booking_id, attendance_status, marked_by) VALUES (8, 'Present', 6);   -- expect: Only the tutor of this session
INSERT INTO feedback (booking_id, rating) VALUES (9, 5);                                      -- expect: only for a completed session
INSERT INTO availability_slots (tutor_id, subject_id, slot_date, start_time, end_time, delivery_mode, location_or_link)
SELECT tutor_id, subject_id, slot_date, ADDTIME(start_time, '00:30:00'), end_time, 'Room', 'R1'
  FROM availability_slots WHERE slot_id = 4;                                                  -- expect: overlaps

-- Tutor application: apply, then the adviser (user 1) approves. The tutee becomes a tutor.
CALL sp_apply_tutor(10, 2, 1.50, 'I can help with programming.');
SET @app = (SELECT application_id FROM tutor_applications WHERE applicant_id = 10 AND subject_id = 2);
CALL sp_review_application(@app, 1, 'Approved', NULL);
SELECT * FROM tutor_subjects WHERE tutor_id = 10;

-- Volunteer hours: a finished session, attendance, claim, then verify.
INSERT INTO availability_slots (tutor_id, subject_id, slot_date, start_time, end_time, delivery_mode, location_or_link, seats_taken)
VALUES (11, 2, CURDATE() - INTERVAL 1 DAY, '09:00', '11:00', 'Room', 'Room 101', 1);
SET @slot = LAST_INSERT_ID();
INSERT INTO bookings (slot_id, tutee_id) VALUES (@slot, 6);
INSERT INTO attendance (booking_id, attendance_status, marked_by) VALUES (LAST_INSERT_ID(), 'Present', 11);
CALL sp_credit_volunteer_hours(11, @slot);
SET @credit = (SELECT credit_id FROM volunteer_hours WHERE slot_id = @slot);
CALL sp_verify_volunteer_hours(@credit, 1, 'Verified');
CALL sp_credit_volunteer_hours(11, @slot);   -- expect: already credited
SELECT table_name, action_type, new_values FROM audit_log ORDER BY audit_id DESC LIMIT 6;