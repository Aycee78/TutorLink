-- concurrency.sql | Developer | V: Concurrency Control
-- Open TWO sessions (two query tabs in Workbench/DBeaver, each with its own connection).
-- Run the steps in the order shown, one session at a time. Take a screenshot at each (!) mark.
--
-- Setup: pick a future slot with max_tutees = 1, seats_taken = 0, slot_status = 'Open'.
-- Pick two different Active, unblocked tutees. Replace these numbers with ids from 03_sample_data.sql:
--   slot = 5, tutee A = 2, tutee B = 3
USE tutorlink;

-- =====================================================================
-- DEMO 1: row lock (SELECT ... FOR UPDATE) prevents double-booking
-- =====================================================================
-- [Session A] step 1
START TRANSACTION;
SELECT slot_id, max_tutees, seats_taken, slot_status
  FROM availability_slots WHERE slot_id = 5 FOR UPDATE;      -- A now holds the lock

-- [Session B] step 2  (while A is still open)
START TRANSACTION;
SELECT slot_id, max_tutees, seats_taken, slot_status
  FROM availability_slots WHERE slot_id = 5 FOR UPDATE;      -- (!) B WAITS here, spinner shows

-- [Session A] step 3
INSERT INTO bookings (slot_id, tutee_id, booking_status, booked_at) VALUES (5, 2, 'Booked', NOW());
UPDATE availability_slots SET seats_taken = 1, slot_status = 'Full' WHERE slot_id = 5;
COMMIT;                                                       -- lock released

-- [Session B] step 4  (its SELECT now returns)
-- (!) B sees seats_taken = 1 and slot_status = 'Full' -> it must NOT book.
ROLLBACK;

-- Cleanup: [A]
DELETE FROM bookings WHERE slot_id = 5 AND tutee_id = 2;
UPDATE availability_slots SET seats_taken = 0, slot_status = 'Open' WHERE slot_id = 5;

-- =====================================================================
-- DEMO 2: the SAME race WITHOUT the lock (shows why the lock matters)
-- =====================================================================
-- [A] START TRANSACTION;  SELECT seats_taken FROM availability_slots WHERE slot_id = 5;   -- 0, looks free
-- [B] START TRANSACTION;  SELECT seats_taken FROM availability_slots WHERE slot_id = 5;   -- 0, looks free
-- [A] INSERT INTO bookings (slot_id, tutee_id, booking_status, booked_at) VALUES (5, 2, 'Booked', NOW());
-- [A] UPDATE availability_slots SET seats_taken = 1, slot_status = 'Full' WHERE slot_id = 5;  COMMIT;
-- [B] INSERT INTO bookings (slot_id, tutee_id, booking_status, booked_at) VALUES (5, 3, 'Booked', NOW());
-- [B] UPDATE availability_slots SET seats_taken = 1, slot_status = 'Full' WHERE slot_id = 5;  COMMIT;
-- (!) Result: 2 active bookings on a 1-seat slot, and seats_taken still says 1. Overbooked + lost update.
--     Check:  SELECT COUNT(*) FROM bookings WHERE slot_id = 5 AND booking_status = 'Booked';
-- Cleanup:
-- DELETE FROM bookings WHERE slot_id = 5;
-- UPDATE availability_slots SET seats_taken = 0, slot_status = 'Open' WHERE slot_id = 5;

-- =====================================================================
-- DEMO 3: the real procedure from two sessions (the fix in action)
-- =====================================================================
-- [A] CALL sp_book_slot(2, 5, 'session A');
-- [B] CALL sp_book_slot(3, 5, 'session B');     -- run right after A; exactly one succeeds
-- (!) The loser gets: ERROR 1644 (45000): Slot is full
-- Check:  SELECT seats_taken, slot_status FROM availability_slots WHERE slot_id = 5;   -- 1, Full
-- Cleanup: CALL sp_cancel_booking(<booking_id>, <tutee_id>);

-- =====================================================================
-- DEMO 4: deadlock (optional, good for the report)
-- =====================================================================
-- Two slots needed: 5 and 6.
-- [A] START TRANSACTION;  SELECT slot_id FROM availability_slots WHERE slot_id = 5 FOR UPDATE;
-- [B] START TRANSACTION;  SELECT slot_id FROM availability_slots WHERE slot_id = 6 FOR UPDATE;
-- [A] SELECT slot_id FROM availability_slots WHERE slot_id = 6 FOR UPDATE;   -- waits for B
-- [B] SELECT slot_id FROM availability_slots WHERE slot_id = 5 FOR UPDATE;   -- (!) ERROR 1213 Deadlock; MySQL rolls one back
-- Fix used in sp_rebook_slot: ALWAYS lock slots in ascending slot_id order (LEAST first, then GREATEST).
-- Cleanup: ROLLBACK; in both sessions.

-- =====================================================================
-- DEMO 5: isolation level used
-- =====================================================================
SELECT @@transaction_isolation;      -- REPEATABLE-READ (MySQL default)
