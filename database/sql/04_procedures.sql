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
DROP PROCEDURE IF EXISTS sp_apply_tutor;
DROP PROCEDURE IF EXISTS sp_review_application;
DROP PROCEDURE IF EXISTS sp_credit_volunteer_hours;
DROP PROCEDURE IF EXISTS sp_verify_volunteer_hours;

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
    DECLARE v_role      VARCHAR(20);   -- CHANGE 3: role of the person booking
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
    -- >>>>>>>>>> CHANGE 3 (MODIFIED): only a Tutee can book a session
    -- WHAT: also reads the user's role and refuses anyone who is not a Tutee.
    -- WHY : before, a tutor or an adviser could book a seat (found in testing). Feature 5 says "a tutee books a slot".
    --       To let tutors book too, change the test to: v_role = 'Adviser'.
    SELECT u.account_status, u.blocked_until, r.role_name INTO v_acct, v_blocked, v_role
      FROM users u JOIN roles r ON r.role_id = u.role_id
     WHERE u.user_id = p_tutee_id;

    IF v_acct IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tutee does not exist';
    END IF;
    IF v_role <> 'Tutee' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only a tutee can book a session';
    END IF;
    -- <<<<<<<<<< END CHANGE 3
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

-- >>>>>>>>>> CHANGE 4 (NEW): sp_apply_tutor
-- WHAT: A student applies to tutor a subject. A previously Rejected application is reset to Pending (one UPDATE, so chk_app_review passes).
-- WHY : Feature 2 had no way to apply. UNIQUE (applicant_id, subject_id) blocks a second row, so re-applying must update the rejected row.
CREATE PROCEDURE sp_apply_tutor(IN p_applicant_id INT, IN p_subject_id INT,
                                 IN p_grade DECIMAL(3,2), IN p_statement VARCHAR(500))
BEGIN
    DECLARE v_role   VARCHAR(20)  DEFAULT NULL;
    DECLARE v_active INT          DEFAULT NULL;
    DECLARE v_app_id INT          DEFAULT NULL;
    DECLARE v_status VARCHAR(20)  DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT r.role_name INTO v_role
      FROM users u JOIN roles r ON r.role_id = u.role_id
     WHERE u.user_id = p_applicant_id;
    IF v_role IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Applicant does not exist';
    END IF;
    IF v_role = 'Adviser' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An adviser cannot apply to be a tutor';
    END IF;
    IF p_grade < 1.00 OR p_grade > 5.00 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Grade must be between 1.00 and 5.00';
    END IF;

    SELECT is_active INTO v_active FROM subjects WHERE subject_id = p_subject_id;
    IF v_active IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Subject does not exist';
    END IF;
    IF v_active = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Subject is not open for tutoring';
    END IF;
    IF EXISTS (SELECT 1 FROM tutor_subjects WHERE tutor_id = p_applicant_id AND subject_id = p_subject_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Already an approved tutor for this subject';
    END IF;

    SELECT application_id, status INTO v_app_id, v_status
      FROM tutor_applications
     WHERE applicant_id = p_applicant_id AND subject_id = p_subject_id
       FOR UPDATE;

    IF v_status IN ('Pending', 'Approved') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An application for this subject already exists';
    END IF;

    IF v_status = 'Rejected' THEN
        UPDATE tutor_applications
           SET status = 'Pending', grade_in_subject = p_grade, statement = p_statement,
               reviewed_by = NULL, reviewed_at = NULL, remarks = NULL, applied_at = NOW()
         WHERE application_id = v_app_id;
    ELSE
        INSERT INTO tutor_applications (applicant_id, subject_id, grade_in_subject, statement)
        VALUES (p_applicant_id, p_subject_id, p_grade, p_statement);
    END IF;

    COMMIT;
END$$
-- <<<<<<<<<< END CHANGE 4

-- >>>>>>>>>> CHANGE 5 (NEW): sp_review_application
-- WHAT: The adviser approves or rejects an application. Approval inserts the tutor_subjects row and promotes a Tutee to Tutor, all in one transaction.
-- WHY : Feature 2: before, approving only changed the status. The tutor was never linked to the subject, so they could not post slots (test: 0 rows in tutor_subjects).
CREATE PROCEDURE sp_review_application(IN p_application_id INT, IN p_adviser_id INT,
                                        IN p_decision VARCHAR(10), IN p_remarks VARCHAR(255))
BEGIN
    DECLARE v_role      VARCHAR(20) DEFAULT NULL;
    DECLARE v_status    VARCHAR(20) DEFAULT NULL;
    DECLARE v_applicant INT         DEFAULT NULL;
    DECLARE v_subject   INT         DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    IF p_decision NOT IN ('Approved', 'Rejected') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Decision must be Approved or Rejected';
    END IF;

    SELECT r.role_name INTO v_role
      FROM users u JOIN roles r ON r.role_id = u.role_id
     WHERE u.user_id = p_adviser_id;
    IF v_role IS NULL OR v_role <> 'Adviser' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an adviser can review applications';
    END IF;

    SELECT status, applicant_id, subject_id INTO v_status, v_applicant, v_subject
      FROM tutor_applications WHERE application_id = p_application_id FOR UPDATE;
    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Application does not exist';
    END IF;
    IF v_status <> 'Pending' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Application was already reviewed';
    END IF;
    IF p_decision = 'Rejected' AND (p_remarks IS NULL OR TRIM(p_remarks) = '') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A rejection needs a reason in remarks';
    END IF;

    -- status, reviewer and time change in ONE statement so chk_app_review is satisfied
    UPDATE tutor_applications
       SET status = p_decision, reviewed_by = p_adviser_id, reviewed_at = NOW(), remarks = p_remarks
     WHERE application_id = p_application_id;

    IF p_decision = 'Approved' THEN
        INSERT INTO tutor_subjects (tutor_id, subject_id) VALUES (v_applicant, v_subject);
        UPDATE users
           SET role_id = (SELECT role_id FROM roles WHERE role_name = 'Tutor')
         WHERE user_id = v_applicant
           AND role_id = (SELECT role_id FROM roles WHERE role_name = 'Tutee');
    END IF;

    COMMIT;
END$$
-- <<<<<<<<<< END CHANGE 5

-- >>>>>>>>>> CHANGE 6 (NEW): sp_credit_volunteer_hours
-- WHAT: A tutor claims volunteer hours for a finished session. Checks ownership, that the session ended, that someone attended and that it was not credited before; then inserts the credit and marks the slot Completed in one transaction.
-- WHY : Feature 10 says hours are credited by a stored procedure. The sample data inserted credits by hand, so the real workflow did not exist.
CREATE PROCEDURE sp_credit_volunteer_hours(IN p_tutor_id INT, IN p_slot_id INT)
BEGIN
    DECLARE v_slot_tutor INT          DEFAULT NULL;
    DECLARE v_start      DATETIME;
    DECLARE v_end        DATETIME;
    DECLARE v_slot_stat  VARCHAR(20);
    DECLARE v_credit     INT          DEFAULT NULL;
    DECLARE v_attended   INT          DEFAULT 0;
    DECLARE v_hours      DECIMAL(4,2);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT tutor_id, TIMESTAMP(slot_date, start_time), TIMESTAMP(slot_date, end_time), slot_status
      INTO v_slot_tutor, v_start, v_end, v_slot_stat
      FROM availability_slots WHERE slot_id = p_slot_id FOR UPDATE;

    IF v_slot_tutor IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Slot does not exist';
    END IF;
    IF v_slot_tutor <> p_tutor_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only the tutor of this session can claim its hours';
    END IF;
    IF v_slot_stat = 'Cancelled' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A cancelled session earns no hours';
    END IF;
    IF v_end > NOW() THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The session has not ended yet';
    END IF;

    SELECT credit_id INTO v_credit FROM volunteer_hours WHERE slot_id = p_slot_id;
    IF v_credit IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Hours were already credited for this session';
    END IF;

    SELECT COUNT(*) INTO v_attended
      FROM bookings b JOIN attendance a ON a.booking_id = b.booking_id
     WHERE b.slot_id = p_slot_id AND a.attendance_status IN ('Present', 'Late');
    IF v_attended = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No tutee attended, so there are no hours to credit';
    END IF;

    SET v_hours = LEAST(TIMESTAMPDIFF(MINUTE, v_start, v_end) / 60, 8);

    INSERT INTO volunteer_hours (tutor_id, slot_id, hours_credited)
    VALUES (p_tutor_id, p_slot_id, v_hours);

    UPDATE availability_slots SET slot_status = 'Completed' WHERE slot_id = p_slot_id;

    COMMIT;

    SELECT LAST_INSERT_ID() AS credit_id, v_hours AS hours_credited, 'Pending' AS verification_status;
END$$
-- <<<<<<<<<< END CHANGE 6

-- >>>>>>>>>> CHANGE 7 (NEW): sp_verify_volunteer_hours
-- WHAT: The adviser verifies or rejects a pending credit; verifier and time are set in the same UPDATE.
-- WHY : chk_vh_verify demands verified_by and verified_at for any non-Pending credit, and only an adviser should be able to verify (feature 10, certification export).
CREATE PROCEDURE sp_verify_volunteer_hours(IN p_credit_id INT, IN p_adviser_id INT, IN p_decision VARCHAR(10))
BEGIN
    DECLARE v_role   VARCHAR(20) DEFAULT NULL;
    DECLARE v_status VARCHAR(20) DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    IF p_decision NOT IN ('Verified', 'Rejected') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Decision must be Verified or Rejected';
    END IF;

    SELECT r.role_name INTO v_role
      FROM users u JOIN roles r ON r.role_id = u.role_id
     WHERE u.user_id = p_adviser_id;
    IF v_role IS NULL OR v_role <> 'Adviser' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an adviser can verify volunteer hours';
    END IF;

    SELECT verification_status INTO v_status
      FROM volunteer_hours WHERE credit_id = p_credit_id FOR UPDATE;
    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Credit does not exist';
    END IF;
    IF v_status <> 'Pending' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This credit was already decided';
    END IF;

    UPDATE volunteer_hours
       SET verification_status = p_decision, verified_by = p_adviser_id, verified_at = NOW()
     WHERE credit_id = p_credit_id;

    COMMIT;
END$$
-- <<<<<<<<<< END CHANGE 7

DELIMITER ;