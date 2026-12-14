-- 05_triggers.sql  | Developer | IV: Triggers and Error Handling
-- Rules: 3 no-shows -> booking blocked for 7 days. Change the numbers below if the team decides otherwise.
-- NOTE: Audit_Log.old_values/new_values are filled with JSON_OBJECT(...). This works for JSON or TEXT columns.
USE tutorlink;

DROP TRIGGER IF EXISTS trg_attendance_bi;
DROP TRIGGER IF EXISTS trg_attendance_ai;
DROP TRIGGER IF EXISTS trg_attendance_au;
DROP TRIGGER IF EXISTS trg_attendance_bu;
DROP TRIGGER IF EXISTS trg_bookings_bi;
DROP TRIGGER IF EXISTS trg_bookings_ai_audit;
DROP TRIGGER IF EXISTS trg_bookings_au_audit;
DROP TRIGGER IF EXISTS trg_slots_bi_overlap;
DROP TRIGGER IF EXISTS trg_slots_bu_overlap;
DROP TRIGGER IF EXISTS trg_feedback_bi;
DROP TRIGGER IF EXISTS trg_apps_ai_audit;
DROP TRIGGER IF EXISTS trg_apps_au_audit;
DROP TRIGGER IF EXISTS trg_vh_ai_audit;
DROP TRIGGER IF EXISTS trg_vh_au_audit;

DELIMITER $$

-- ---------------------------------------------------------------------------
-- Error handling: refuse attendance on a cancelled booking.
-- ---------------------------------------------------------------------------
-- >>>>>>>>>> CHANGE 8 (MODIFIED): only the slot's own tutor can mark attendance
-- WHAT: the trigger now also looks up the slot's tutor and compares it with marked_by.
-- WHY : before, a tutee could mark attendance (found in testing). Feature 7: "Tutors mark each tutee".
CREATE TRIGGER trg_attendance_bi
BEFORE INSERT ON attendance
FOR EACH ROW
BEGIN
    DECLARE v_stat  VARCHAR(20);
    DECLARE v_tutor INT;
    SELECT b.booking_status, s.tutor_id INTO v_stat, v_tutor
      FROM bookings b JOIN availability_slots s ON s.slot_id = b.slot_id
     WHERE b.booking_id = NEW.booking_id;
    IF v_stat = 'Cancelled' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot mark attendance on a cancelled booking';
    END IF;
    IF v_tutor <> NEW.marked_by THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only the tutor of this session can mark attendance';
    END IF;
END$$
-- <<<<<<<<<< END CHANGE 8

-- Same rule when attendance is corrected, so an UPDATE cannot get around the insert check.
CREATE TRIGGER trg_attendance_bu
BEFORE UPDATE ON attendance
FOR EACH ROW
BEGIN
    DECLARE v_tutor INT;
    SELECT s.tutor_id INTO v_tutor
      FROM bookings b JOIN availability_slots s ON s.slot_id = b.slot_id
     WHERE b.booking_id = NEW.booking_id;
    IF v_tutor <> NEW.marked_by THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only the tutor of this session can mark attendance';
    END IF;
END$$

-- ---------------------------------------------------------------------------
-- No-show control (new attendance row)
--   Absent           -> booking becomes No-Show, no_show_count + 1, block at 3
--   Present / Late   -> booking becomes Completed
-- ---------------------------------------------------------------------------
CREATE TRIGGER trg_attendance_ai
AFTER INSERT ON attendance
FOR EACH ROW
BEGIN
    DECLARE v_tutee INT;
    DECLARE v_count INT;

    IF NEW.attendance_status = 'Absent' THEN
        SELECT tutee_id INTO v_tutee FROM bookings WHERE booking_id = NEW.booking_id;

        UPDATE bookings SET booking_status = 'No-Show' WHERE booking_id = NEW.booking_id;

        SELECT no_show_count INTO v_count FROM users WHERE user_id = v_tutee;
        SET v_count = IFNULL(v_count, 0) + 1;

        UPDATE users
           SET no_show_count = v_count,
               blocked_until = IF(v_count >= 3, DATE_ADD(NOW(), INTERVAL 7 DAY), blocked_until)
         WHERE user_id = v_tutee;
    ELSE
        UPDATE bookings SET booking_status = 'Completed' WHERE booking_id = NEW.booking_id;
    END IF;
END$$

-- ---------------------------------------------------------------------------
-- Tutor corrects attendance later: keep the booking status and the count honest.
-- (An existing block is NOT lifted automatically; the adviser can do that.)
-- ---------------------------------------------------------------------------
CREATE TRIGGER trg_attendance_au
AFTER UPDATE ON attendance
FOR EACH ROW
BEGIN
    DECLARE v_tutee INT;
    DECLARE v_count INT;

    IF OLD.attendance_status <> 'Absent' AND NEW.attendance_status = 'Absent' THEN
        SELECT tutee_id INTO v_tutee FROM bookings WHERE booking_id = NEW.booking_id;
        UPDATE bookings SET booking_status = 'No-Show' WHERE booking_id = NEW.booking_id;

        SELECT no_show_count INTO v_count FROM users WHERE user_id = v_tutee;
        SET v_count = IFNULL(v_count, 0) + 1;
        UPDATE users
           SET no_show_count = v_count,
               blocked_until = IF(v_count >= 3, DATE_ADD(NOW(), INTERVAL 7 DAY), blocked_until)
         WHERE user_id = v_tutee;

    ELSEIF OLD.attendance_status = 'Absent' AND NEW.attendance_status <> 'Absent' THEN
        SELECT tutee_id INTO v_tutee FROM bookings WHERE booking_id = NEW.booking_id;
        UPDATE bookings SET booking_status = 'Completed' WHERE booking_id = NEW.booking_id;
        UPDATE users SET no_show_count = IF(no_show_count > 0, no_show_count - 1, 0)   -- never go below 0
         WHERE user_id = v_tutee;
    END IF;
END$$

-- ---------------------------------------------------------------------------
-- Defense in depth: a direct INSERT into bookings (bypassing sp_book_slot)
-- is still refused while the tutee is blocked.
-- ---------------------------------------------------------------------------
CREATE TRIGGER trg_bookings_bi
BEFORE INSERT ON bookings
FOR EACH ROW
BEGIN
    DECLARE v_blocked DATETIME;
    SELECT blocked_until INTO v_blocked FROM users WHERE user_id = NEW.tutee_id;
    IF v_blocked IS NOT NULL AND v_blocked > NOW() THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Booking refused: tutee is blocked due to repeated no-shows';
    END IF;
END$$

-- ---------------------------------------------------------------------------
-- Audit trail for bookings (Audit_Log)
-- ---------------------------------------------------------------------------
CREATE TRIGGER trg_bookings_ai_audit
AFTER INSERT ON bookings
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, action_type, old_values, new_values, changed_by, changed_at)
    VALUES ('Bookings', NEW.booking_id, 'INSERT', NULL,
            JSON_OBJECT('slot_id', NEW.slot_id, 'tutee_id', NEW.tutee_id,
                        'booking_status', NEW.booking_status),
            CURRENT_USER(), NOW());
END$$

CREATE TRIGGER trg_bookings_au_audit
AFTER UPDATE ON bookings
FOR EACH ROW
BEGIN
    IF NOT (OLD.booking_status <=> NEW.booking_status) THEN
        INSERT INTO audit_log (table_name, record_id, action_type, old_values, new_values, changed_by, changed_at)
        VALUES ('Bookings', NEW.booking_id, 'UPDATE',
                JSON_OBJECT('booking_status', OLD.booking_status),
                JSON_OBJECT('booking_status', NEW.booking_status),
                CURRENT_USER(), NOW());
    END IF;
END$$


-- >>>>>>>>>> CHANGE 9 (NEW): a tutor cannot have two overlapping slots on the same day
-- WHAT: BEFORE INSERT and BEFORE UPDATE triggers reject a slot whose time range overlaps another live slot of the same tutor.
-- WHY : UNIQUE (tutor_id, slot_date, start_time) only stops identical start times: 9-10 and 9:30-10:30 were both accepted (found in testing).
--       The UPDATE trigger only checks when date, time or tutor change, so seat counters and status updates stay fast.
CREATE TRIGGER trg_slots_bi_overlap
BEFORE INSERT ON availability_slots
FOR EACH ROW
BEGIN
    IF NEW.slot_status <> 'Cancelled' AND EXISTS (
        SELECT 1 FROM availability_slots s
         WHERE s.tutor_id = NEW.tutor_id AND s.slot_date = NEW.slot_date
           AND s.slot_status <> 'Cancelled'
           AND NEW.start_time < s.end_time AND NEW.end_time > s.start_time) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'This tutor already has a slot that overlaps this time';
    END IF;
END$$

CREATE TRIGGER trg_slots_bu_overlap
BEFORE UPDATE ON availability_slots
FOR EACH ROW
BEGIN
    IF NEW.slot_status <> 'Cancelled'
       AND (NEW.slot_date <> OLD.slot_date OR NEW.start_time <> OLD.start_time
            OR NEW.end_time <> OLD.end_time OR NEW.tutor_id <> OLD.tutor_id)
       AND EXISTS (
        SELECT 1 FROM availability_slots s
         WHERE s.tutor_id = NEW.tutor_id AND s.slot_date = NEW.slot_date
           AND s.slot_id <> NEW.slot_id AND s.slot_status <> 'Cancelled'
           AND NEW.start_time < s.end_time AND NEW.end_time > s.start_time) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'This tutor already has a slot that overlaps this time';
    END IF;
END$$
-- <<<<<<<<<< END CHANGE 9

-- >>>>>>>>>> CHANGE 10 (NEW): feedback only for completed sessions
-- WHAT: BEFORE INSERT on feedback requires the booking to be Completed (the attendance trigger sets Completed for Present/Late).
-- WHY : a 5-star rating was accepted on a cancelled booking (found in testing). Feature 9: tutees rate sessions they attended.
CREATE TRIGGER trg_feedback_bi
BEFORE INSERT ON feedback
FOR EACH ROW
BEGIN
    DECLARE v_stat VARCHAR(20);
    SELECT booking_status INTO v_stat FROM bookings WHERE booking_id = NEW.booking_id;
    IF v_stat IS NULL OR v_stat <> 'Completed' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Feedback is only allowed for a completed session';
    END IF;
END$$
-- <<<<<<<<<< END CHANGE 10

-- >>>>>>>>>> CHANGE 11 (NEW): audit triggers for tutor_applications and volunteer_hours
-- WHAT: AFTER INSERT / AFTER UPDATE triggers write old and new values to audit_log (same style as the bookings audit).
-- WHY : only bookings were audited; approvals and hour credits (the two things an adviser certifies) left no trail.
CREATE TRIGGER trg_apps_ai_audit
AFTER INSERT ON tutor_applications
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, action_type, old_values, new_values, changed_by, changed_at)
    VALUES ('Tutor_Applications', NEW.application_id, 'INSERT', NULL,
            JSON_OBJECT('applicant_id', NEW.applicant_id, 'subject_id', NEW.subject_id, 'status', NEW.status),
            CURRENT_USER(), NOW());
END$$

CREATE TRIGGER trg_apps_au_audit
AFTER UPDATE ON tutor_applications
FOR EACH ROW
BEGIN
    IF NOT (OLD.status <=> NEW.status) THEN
        INSERT INTO audit_log (table_name, record_id, action_type, old_values, new_values, changed_by, changed_at)
        VALUES ('Tutor_Applications', NEW.application_id, 'UPDATE',
                JSON_OBJECT('status', OLD.status),
                JSON_OBJECT('status', NEW.status, 'reviewed_by', NEW.reviewed_by),
                CURRENT_USER(), NOW());
    END IF;
END$$

CREATE TRIGGER trg_vh_ai_audit
AFTER INSERT ON volunteer_hours
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, action_type, old_values, new_values, changed_by, changed_at)
    VALUES ('Volunteer_Hours', NEW.credit_id, 'INSERT', NULL,
            JSON_OBJECT('tutor_id', NEW.tutor_id, 'slot_id', NEW.slot_id,
                        'hours_credited', NEW.hours_credited, 'verification_status', NEW.verification_status),
            CURRENT_USER(), NOW());
END$$

CREATE TRIGGER trg_vh_au_audit
AFTER UPDATE ON volunteer_hours
FOR EACH ROW
BEGIN
    IF NOT (OLD.verification_status <=> NEW.verification_status) THEN
        INSERT INTO audit_log (table_name, record_id, action_type, old_values, new_values, changed_by, changed_at)
        VALUES ('Volunteer_Hours', NEW.credit_id, 'UPDATE',
                JSON_OBJECT('verification_status', OLD.verification_status),
                JSON_OBJECT('verification_status', NEW.verification_status, 'verified_by', NEW.verified_by),
                CURRENT_USER(), NOW());
    END IF;
END$$
-- <<<<<<<<<< END CHANGE 11

DELIMITER ;