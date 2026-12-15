-- TutorLink | Views and Stored Procedures | Business Analyst
USE tutorlink;

-- 1. Most-requested subjects (cancelled bookings do not count)
CREATE OR REPLACE VIEW v_most_requested_subjects AS
SELECT s.subject_code,
       s.subject_name,
       s.department,
       COUNT(b.booking_id) AS total_bookings
FROM subjects s
JOIN availability_slots a ON a.subject_id = s.subject_id
JOIN bookings b           ON b.slot_id = a.slot_id
WHERE b.booking_status <> 'Cancelled'
GROUP BY s.subject_id, s.subject_code, s.subject_name, s.department
ORDER BY total_bookings DESC;

-- 2. Tutor workload
CREATE OR REPLACE VIEW v_tutor_workload AS
SELECT u.user_id AS tutor_id,
       CONCAT(u.first_name, ' ', u.last_name) AS tutor_name,
       COUNT(a.slot_id) AS sessions_posted,
       COALESCE(SUM(a.seats_taken), 0) AS total_seats_taken,
       (SELECT COALESCE(SUM(v.hours_credited), 0)
        FROM volunteer_hours v
        WHERE v.tutor_id = u.user_id
          AND v.verification_status = 'Verified') AS verified_hours
FROM users u
JOIN roles r ON r.role_id = u.role_id AND r.role_name = 'Tutor'
LEFT JOIN availability_slots a ON a.tutor_id = u.user_id AND a.slot_status <> 'Cancelled'
GROUP BY u.user_id, u.first_name, u.last_name;

-- 3. Session attendance
CREATE OR REPLACE VIEW v_session_attendance AS
SELECT a.slot_id,
       a.slot_date,
       a.start_time,
       s.subject_code,
       s.subject_name,
       COUNT(b.booking_id) AS bookings_count,
       COALESCE(SUM(att.attendance_status = 'Present'), 0) AS present_count,
       COALESCE(SUM(att.attendance_status = 'Late'), 0)    AS late_count,
       COALESCE(SUM(att.attendance_status = 'Absent'), 0)  AS absent_count
FROM availability_slots a
JOIN subjects s ON s.subject_id = a.subject_id
LEFT JOIN bookings b     ON b.slot_id = a.slot_id AND b.booking_status <> 'Cancelled'
LEFT JOIN attendance att ON att.booking_id = b.booking_id
GROUP BY a.slot_id, a.slot_date, a.start_time, s.subject_code, s.subject_name;

-- 4. Safe tutor view: no tutee name, school ID, email, or phone
CREATE OR REPLACE VIEW v_tutor_safe_sessions AS
SELECT a.tutor_id,
       a.slot_id,
       s.subject_name,
       a.slot_date,
       a.start_time,
       a.end_time,
       a.delivery_mode,
       a.location_or_link,
       CONCAT('Tutee #', b.booking_id) AS tutee_label,
       b.booking_status,
       att.attendance_status,
       b.topic_notes
FROM availability_slots a
JOIN subjects s ON s.subject_id = a.subject_id
JOIN bookings b ON b.slot_id = a.slot_id AND b.booking_status <> 'Cancelled'
LEFT JOIN attendance att ON att.booking_id = b.booking_id;

-- 5. Verified volunteer hours per tutor (used for the certification export)
CREATE OR REPLACE VIEW v_volunteer_hours_certification AS
SELECT u.school_id,
       u.first_name,
       u.last_name,
       COUNT(v.credit_id)    AS verified_sessions,
       SUM(v.hours_credited) AS verified_hours
FROM volunteer_hours v
JOIN users u ON u.user_id = v.tutor_id
WHERE v.verification_status = 'Verified'
GROUP BY u.user_id, u.school_id, u.first_name, u.last_name;

-- 6. Average rating per tutor (tutors with no reviews yet show 0 reviews and a NULL average)
CREATE OR REPLACE VIEW v_tutor_ratings AS
SELECT u.user_id AS tutor_id,
       CONCAT(u.first_name, ' ', u.last_name) AS tutor_name,
       COUNT(f.feedback_id)   AS total_reviews,
       ROUND(AVG(f.rating), 2) AS average_rating
FROM users u
JOIN roles r ON r.role_id = u.role_id AND r.role_name = 'Tutor'
LEFT JOIN availability_slots a ON a.tutor_id = u.user_id
LEFT JOIN bookings b           ON b.slot_id = a.slot_id
LEFT JOIN feedback f           ON f.booking_id = b.booking_id
GROUP BY u.user_id, u.first_name, u.last_name;

-- Stored procedures
DROP PROCEDURE IF EXISTS sp_volunteer_hours_report;
DROP PROCEDURE IF EXISTS sp_top_subjects;
DROP PROCEDURE IF EXISTS sp_process_import;

DELIMITER //

CREATE PROCEDURE sp_volunteer_hours_report(IN p_tutor_id INT UNSIGNED)
BEGIN
    SELECT CONCAT(u.first_name, ' ', u.last_name) AS tutor_name,
           s.subject_name,
           a.slot_date,
           a.start_time,
           a.end_time,
           v.hours_credited,
           v.verification_status
    FROM volunteer_hours v
    JOIN users u              ON u.user_id = v.tutor_id
    JOIN availability_slots a ON a.slot_id = v.slot_id
    JOIN subjects s           ON s.subject_id = a.subject_id
    WHERE v.tutor_id = p_tutor_id
    ORDER BY a.slot_date, a.start_time;
END //

CREATE PROCEDURE sp_top_subjects(IN p_limit INT)
BEGIN
    SELECT *
    FROM v_most_requested_subjects
    ORDER BY total_bookings DESC
    LIMIT p_limit;
END //

-- Validates and moves the staged CSV rows of ONE import type into the real tables.
-- Rejected rows are reported with a reason, and every checked row is marked processed.
CREATE PROCEDURE sp_process_import(IN p_import_type VARCHAR(20))
BEGIN
    DECLARE v_total    INT DEFAULT 0;
    DECLARE v_imported INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_import_type NOT IN ('ClassList', 'SubjectCatalog') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Import type must be ClassList or SubjectCatalog';
    END IF;

    START TRANSACTION;

    SELECT COUNT(*) INTO v_total
    FROM import_staging
    WHERE import_type = p_import_type AND is_processed = 0
    FOR UPDATE;

    -- One verdict per staged row: reason is NULL when the row is valid.
    DROP TEMPORARY TABLE IF EXISTS tmp_import_check;
    CREATE TEMPORARY TABLE tmp_import_check AS
    SELECT st.staging_id,
           CASE
             WHEN p_import_type = 'SubjectCatalog' THEN
               CASE
                 WHEN st.subject_code IS NULL OR TRIM(st.subject_code) = ''
                   OR st.subject_name IS NULL OR TRIM(st.subject_name) = ''
                   OR st.department   IS NULL OR TRIM(st.department)   = ''
                      THEN 'Missing subject code, name, or department'
                 WHEN EXISTS (SELECT 1 FROM subjects s
                              WHERE s.subject_code = st.subject_code)
                      THEN 'Subject code already exists'
                 WHEN EXISTS (SELECT 1 FROM import_staging d
                              WHERE d.import_type = 'SubjectCatalog' AND d.is_processed = 0
                                AND d.subject_code = st.subject_code
                                AND d.staging_id < st.staging_id)
                      THEN 'Duplicate subject code in this file'
                 ELSE NULL
               END
             ELSE
               CASE
                 WHEN st.school_id  IS NULL OR TRIM(st.school_id)  = ''
                   OR st.first_name IS NULL OR TRIM(st.first_name) = ''
                   OR st.last_name  IS NULL OR TRIM(st.last_name)  = ''
                   OR st.email      IS NULL OR TRIM(st.email)      = ''
                      THEN 'Missing school ID, name, or email'
                 WHEN st.email NOT LIKE '%_@_%._%'
                      THEN 'Invalid email format'
                 WHEN EXISTS (SELECT 1 FROM users u
                              WHERE u.email = st.email OR u.school_id = st.school_id)
                      THEN 'Email or school ID already registered'
                 WHEN EXISTS (SELECT 1 FROM import_staging d
                              WHERE d.import_type = 'ClassList' AND d.is_processed = 0
                                AND d.staging_id < st.staging_id
                                AND (d.email = st.email OR d.school_id = st.school_id))
                      THEN 'Duplicate row in this file'
                 ELSE NULL
               END
           END AS reason
    FROM import_staging st
    WHERE st.import_type = p_import_type AND st.is_processed = 0;

    -- Result set 1: the rejected rows and why
    SELECT st.staging_id,
           CONCAT_WS(' / ', st.school_id, st.email, st.subject_code) AS rejected_row,
           c.reason
    FROM tmp_import_check c
    JOIN import_staging st ON st.staging_id = c.staging_id
    WHERE c.reason IS NOT NULL
    ORDER BY st.staging_id;

    -- Move only the valid rows into the real tables
    IF p_import_type = 'SubjectCatalog' THEN
        INSERT INTO subjects (subject_code, subject_name, department)
        SELECT TRIM(st.subject_code), TRIM(st.subject_name), TRIM(st.department)
        FROM import_staging st
        JOIN tmp_import_check c ON c.staging_id = st.staging_id
        WHERE c.reason IS NULL;
    ELSE
        INSERT INTO users (role_id, school_id, first_name, last_name, email, password_hash)
        SELECT (SELECT role_id FROM roles WHERE role_name = 'Tutee'),
               TRIM(st.school_id), TRIM(st.first_name), TRIM(st.last_name), TRIM(st.email),
               'IMPORTED_RESET_REQUIRED'
        FROM import_staging st
        JOIN tmp_import_check c ON c.staging_id = st.staging_id
        WHERE c.reason IS NULL;
    END IF;
    SET v_imported = ROW_COUNT();

    -- Every checked row is now handled
    UPDATE import_staging st
    JOIN tmp_import_check c ON c.staging_id = st.staging_id
    SET st.is_processed = 1;

    DROP TEMPORARY TABLE tmp_import_check;

    COMMIT;

    -- Result set 2: summary
    SELECT p_import_type AS import_type,
           v_total AS rows_checked,
           v_imported AS rows_imported,
           v_total - v_imported AS rows_rejected;
END //

DELIMITER ;