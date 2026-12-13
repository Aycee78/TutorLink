-- 05_triggers.sql  | Developer | IV: Triggers and Error Handling
-- Rules: 3 no-shows -> booking blocked for 7 days. Change the numbers below if the team decides otherwise.
-- NOTE: Audit_Log.old_values/new_values are filled with JSON_OBJECT(...). This works for JSON or TEXT columns.
USE tutorlink;

DROP TRIGGER IF EXISTS trg_attendance_bi;
DROP TRIGGER IF EXISTS trg_attendance_ai;
DROP TRIGGER IF EXISTS trg_attendance_au;
DROP TRIGGER IF EXISTS trg_bookings_bi;
DROP TRIGGER IF EXISTS trg_bookings_ai_audit;
DROP TRIGGER IF EXISTS trg_bookings_au_audit;

DELIMITER $$

-- ---------------------------------------------------------------------------
-- Error handling: refuse attendance on a cancelled booking.
-- ---------------------------------------------------------------------------
CREATE TRIGGER trg_attendance_bi
BEFORE INSERT ON attendance
FOR EACH ROW
BEGIN
    DECLARE v_stat VARCHAR(20);
    SELECT booking_status INTO v_stat FROM bookings WHERE booking_id = NEW.booking_id;
    IF v_stat = 'Cancelled' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot mark attendance on a cancelled booking';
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
        UPDATE users SET no_show_count = IF(no_show_count > 0, no_show_count - 1, 0)   -- column is UNSIGNED: never go below 0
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

DELIMITER ;