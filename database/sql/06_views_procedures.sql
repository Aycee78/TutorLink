-- TutorLink | Views and Stored Procedures | Business Analyst

-- 1. Most-requested subjects
CREATE OR REPLACE VIEW v_most_requested_subjects AS
SELECT s.subject_code,
       s.subject_name,
       COUNT(b.booking_id) AS total_bookings
FROM subjects s
JOIN availability_slots a ON a.subject_id = s.subject_id
JOIN bookings b           ON b.slot_id = a.slot_id
WHERE b.booking_status = 'Booked'
GROUP BY s.subject_id, s.subject_code, s.subject_name
ORDER BY total_bookings DESC;

-- 2. Tutor workload
CREATE OR REPLACE VIEW v_tutor_workload AS
SELECT u.user_id AS tutor_id,
       u.full_name AS tutor_name,
       COUNT(DISTINCT a.slot_id) AS sessions_posted,
       COALESCE(SUM(a.seats_taken), 0) AS total_tutees_booked,
       COALESCE((SELECT SUM(v.hours_credited)
                 FROM volunteer_hours v
                 WHERE v.tutor_id = u.user_id), 0) AS total_volunteer_hours
FROM users u
LEFT JOIN availability_slots a ON a.tutor_id = u.user_id
WHERE u.role = 'tutor'
GROUP BY u.user_id, u.full_name;

-- 3. Session attendance
CREATE OR REPLACE VIEW v_session_attendance AS
SELECT a.slot_id,
       a.slot_start,
       s.subject_name,
       SUM(b.attendance_status = 'Present') AS present_count,
       SUM(b.attendance_status = 'Late')    AS late_count,
       SUM(b.attendance_status = 'Absent')  AS absent_count
FROM availability_slots a
JOIN subjects s ON s.subject_id = a.subject_id
JOIN bookings b ON b.slot_id = a.slot_id
WHERE b.booking_status = 'Booked'
GROUP BY a.slot_id, a.slot_start, s.subject_name;

-- 4. Safe tutor view (no tutee names, emails, or student numbers)
CREATE OR REPLACE VIEW v_tutor_safe_sessions AS
SELECT a.tutor_id,
       a.slot_id,
       s.subject_name,
       a.slot_start,
       a.location,
       CONCAT('Tutee #', b.booking_id) AS tutee_label,
       b.attendance_status
FROM availability_slots a
JOIN subjects s ON s.subject_id = a.subject_id
JOIN bookings b ON b.slot_id = a.slot_id
WHERE b.booking_status = 'Booked';

-- Stored procedures
DELIMITER //

CREATE PROCEDURE sp_volunteer_hours_report(IN p_tutor_id INT)
BEGIN
    SELECT u.full_name AS tutor_name,
           s.subject_name,
           a.slot_start,
           v.hours_credited
    FROM volunteer_hours v
    JOIN users u              ON u.user_id = v.tutor_id
    JOIN availability_slots a ON a.slot_id = v.slot_id
    JOIN subjects s           ON s.subject_id = a.subject_id
    WHERE v.tutor_id = p_tutor_id
    ORDER BY a.slot_start;
END //

CREATE PROCEDURE sp_top_subjects(IN p_limit INT)
BEGIN
    SELECT * FROM v_most_requested_subjects LIMIT p_limit;
END //

DELIMITER ;