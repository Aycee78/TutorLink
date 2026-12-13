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

-- Stored procedures
DROP PROCEDURE IF EXISTS sp_volunteer_hours_report;
DROP PROCEDURE IF EXISTS sp_top_subjects;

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

DELIMITER ;