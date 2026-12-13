-- 04_procedures.sql  | Developer | IV: Subqueries and Transactions
-- Written against the data dictionary (Roles, Users, Availability_Slots, Bookings, ...).
-- Design: seats_taken is a stored counter, so every change to it happens inside a
-- transaction that holds a row lock on the slot (SELECT ... FOR UPDATE).
USE tutorlink;

DROP PROCEDURE IF EXISTS sp_book_slot;
DROP PROCEDURE IF EXISTS sp_cancel_booking;
DROP PROCEDURE IF EXISTS sp_rebook_slot;
DROP PROCEDURE IF EXISTS sp_book_core;
DROP PROCEDURE IF EXISTS sp_cancel_core;

DELIMITER $$

-- ---------------------------------------------------------------------------
-- INTERNAL helper: the booking logic WITHOUT transaction control.
-- Only call it from a procedure that already did START TRANSACTION.
-- ---------------------------------------------------------------------------
CREATE PROCEDURE sp_book_core(IN p_tutee_id INT, IN p_slot_id INT, IN p_topic_notes VARCHAR(255))
BEGIN
    DECLARE v_tutor     INT;
    DECLARE v_max       INT;
    DECLARE v_seats     INT;
    DECLARE v_slot_stat VARCHAR(20);
    DECLARE v_start     DATETIME;
    DECLARE v_blocked   DATETIME;
    DECLARE v_acct      VARCHAR(20);
    DECLARE v_bid       INT DEFAULT NULL;
    DECLARE v_bstat     VARCHAR(20) DEFAULT NULL;
    DECLARE v_new_seats INT;

    -- 1) Lock the slot row. Anyone else booking/cancelling this slot waits here.
    SELECT tutor_id, max_tutees, seats_taken, slot_status, TIMESTAMP(slot_date, start_time)
      INTO v_tutor, v_max, v_seats, v_slot_stat, v_start
      FROM availability_slots
     WHERE slot_id = p_slot_id
       FOR UPDATE;

    IF v_max IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Slot does not exist';
    END IF;
    IF v_slot_stat = 'Full' OR v_seats >= v_max THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Slot is full';
    END IF;
    IF v_slot_stat <> 'Open' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Slot is not open for booking';
    END IF;
    IF v_start <= NOW() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Slot has already started';
    END IF;
    IF v_tutor = p_tutee_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A tutor cannot book their own slot';
    END IF;

    -- 2) Is the tutee allowed to book?
    SELECT account_status, blocked_until INTO v_acct, v_blocked
      FROM users WHERE user_id = p_tutee_id;

    IF v_acct IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tutee does not exist';
    END IF;
    IF v_acct <> 'Active' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account is not active';
    END IF;
    IF v_blocked IS NOT NULL AND v_blocked > NOW() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tutee is temporarily blocked from booking (no-shows)';
    END IF;

    -- 3) Existing booking for this slot?
    SELECT booking_id, booking_status INTO v_bid, v_bstat
      FROM bookings
     WHERE slot_id = p_slot_id AND tutee_id = p_tutee_id
     ORDER BY booking_id DESC LIMIT 1;

    IF v_bstat = 'Booked' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tutee already booked this slot';
    END IF;

    IF v_bstat = 'Cancelled' THEN
        -- re-activate the cancelled row (avoids clashing with a UNIQUE (slot_id, tutee_id))
        UPDATE bookings
           SET booking_status = 'Booked', booked_at = NOW(), cancelled_at = NULL,
               topic_notes = p_topic_notes
         WHERE booking_id = v_bid;
    ELSE
        INSERT INTO bookings (slot_id, tutee_id, booking_status, booked_at, topic_notes)
        VALUES (p_slot_id, p_tutee_id, 'Booked', NOW(), p_topic_notes);
    END IF;

    -- 4) Take the seat; flip the slot to Full when the last seat goes.
    SET v_new_seats = v_seats + 1;
    UPDATE availability_slots
       SET seats_taken = v_new_seats,
           slot_status = IF(v_new_seats >= v_max, 'Full', 'Open')
     WHERE slot_id = p_slot_id;
END$$

-- ---------------------------------------------------------------------------
-- INTERNAL helper: cancellation logic WITHOUT transaction control.
-- ---------------------------------------------------------------------------
CREATE PROCEDURE sp_cancel_core(IN p_booking_id INT, IN p_tutee_id INT)
BEGIN
    DECLARE v_slot      INT DEFAULT NULL;
    DECLARE v_bstat     VARCHAR(20);
    DECLARE v_seats     INT;
    DECLARE v_slot_stat VARCHAR(20);
    DECLARE v_start     DATETIME;

    -- Find the slot first, then lock slot BEFORE booking (same order as booking = no deadlock).
    SELECT slot_id INTO v_slot
      FROM bookings WHERE booking_id = p_booking_id AND tutee_id = p_tutee_id;
    IF v_slot IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Booking not found for this tutee';
    END IF;

    SELECT seats_taken, slot_status, TIMESTAMP(slot_date, start_time)
      INTO v_seats, v_slot_stat, v_start
      FROM availability_slots WHERE slot_id = v_slot FOR UPDATE;

    SELECT booking_status INTO v_bstat
      FROM bookings WHERE booking_id = p_booking_id FOR UPDATE;

    IF v_bstat <> 'Booked' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active booking can be cancelled';
    END IF;
    IF v_start <= NOW() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot cancel after the session has started';
    END IF;

    UPDATE bookings
       SET booking_status = 'Cancelled', cancelled_at = NOW()
     WHERE booking_id = p_booking_id;

    -- Free the seat; a Full slot reopens automatically.
    UPDATE availability_slots
       SET seats_taken = GREATEST(v_seats - 1, 0),
           slot_status = IF(v_slot_stat = 'Full', 'Open', v_slot_stat)
     WHERE slot_id = v_slot;
END$$

-- ---------------------------------------------------------------------------
-- PUBLIC: book a seat (all-or-nothing)
-- ---------------------------------------------------------------------------
CREATE PROCEDURE sp_book_slot(IN p_tutee_id INT, IN p_slot_id INT, IN p_topic_notes VARCHAR(255))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;     -- undo any partial work
        RESIGNAL;     -- hand the original error back to the caller
    END;

    START TRANSACTION;
    CALL sp_book_core(p_tutee_id, p_slot_id, p_topic_notes);
    COMMIT;
END$$

-- ---------------------------------------------------------------------------
-- PUBLIC: cancel a booking (the freed seat reopens automatically)
-- ---------------------------------------------------------------------------
CREATE PROCEDURE sp_cancel_booking(IN p_booking_id INT, IN p_tutee_id INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
    CALL sp_cancel_core(p_booking_id, p_tutee_id);
    COMMIT;
END$$

-- ---------------------------------------------------------------------------
-- PUBLIC: rebook = cancel old booking + book new slot, truly atomic.
-- If the new slot is full, the old booking is kept (whole thing rolls back).
-- Both slot rows are locked in ascending slot_id order to avoid deadlocks.
-- ---------------------------------------------------------------------------
CREATE PROCEDURE sp_rebook_slot(IN p_booking_id INT, IN p_tutee_id INT,
                                IN p_new_slot_id INT, IN p_topic_notes VARCHAR(255))
BEGIN
    DECLARE v_old_slot INT DEFAULT NULL;
    DECLARE v_lock     INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT slot_id INTO v_old_slot
      FROM bookings WHERE booking_id = p_booking_id AND tutee_id = p_tutee_id;
    IF v_old_slot IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Booking not found for this tutee';
    END IF;
    IF v_old_slot = p_new_slot_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Already booked on this slot';
    END IF;

    SELECT slot_id INTO v_lock FROM availability_slots
     WHERE slot_id = LEAST(v_old_slot, p_new_slot_id) FOR UPDATE;
    SELECT slot_id INTO v_lock FROM availability_slots
     WHERE slot_id = GREATEST(v_old_slot, p_new_slot_id) FOR UPDATE;

    CALL sp_cancel_core(p_booking_id, p_tutee_id);
    CALL sp_book_core(p_tutee_id, p_new_slot_id, p_topic_notes);

    COMMIT;
END$$

DELIMITER ;
