-- TutorLink | Multi-Table Query Demos | Business Analyst
USE tutorlink;

-- 1. INNER JOIN: every booking with tutee, tutor, and subject
SELECT b.booking_id,
       CONCAT(tutee.first_name, ' ', tutee.last_name) AS tutee,
       CONCAT(tutor.first_name, ' ', tutor.last_name) AS tutor,
       s.subject_name,
       a.slot_date,
       a.start_time,
       b.booking_status
FROM bookings b
INNER JOIN users tutee          ON tutee.user_id = b.tutee_id
INNER JOIN availability_slots a ON a.slot_id = b.slot_id
INNER JOIN users tutor          ON tutor.user_id = a.tutor_id
INNER JOIN subjects s           ON s.subject_id = a.subject_id
ORDER BY a.slot_date, a.start_time;

-- 2. LEFT JOIN: approved tutor-subject pairs with no slot posted yet
SELECT CONCAT(u.first_name, ' ', u.last_name) AS tutor,
       s.subject_name
FROM tutor_subjects ts
JOIN users u    ON u.user_id = ts.tutor_id
JOIN subjects s ON s.subject_id = ts.subject_id
LEFT JOIN availability_slots a
       ON a.tutor_id = ts.tutor_id AND a.subject_id = ts.subject_id
WHERE a.slot_id IS NULL;

-- 3. LEFT JOIN: every slot with its active booking count (slots with none show 0)
SELECT a.slot_id,
       s.subject_name,
       a.slot_date,
       a.slot_status,
       COUNT(b.booking_id) AS active_bookings
FROM availability_slots a
JOIN subjects s ON s.subject_id = a.subject_id
LEFT JOIN bookings b ON b.slot_id = a.slot_id AND b.booking_status <> 'Cancelled'
GROUP BY a.slot_id, s.subject_name, a.slot_date, a.slot_status
ORDER BY a.slot_date;

-- 4. Average rating per tutor (4-table join with aggregate)
SELECT CONCAT(tutor.first_name, ' ', tutor.last_name) AS tutor,
       ROUND(AVG(f.rating), 2) AS average_rating,
       COUNT(f.feedback_id)    AS total_reviews
FROM feedback f
JOIN bookings b           ON b.booking_id = f.booking_id
JOIN availability_slots a ON a.slot_id = b.slot_id
JOIN users tutor          ON tutor.user_id = a.tutor_id
GROUP BY tutor.user_id, tutor.first_name, tutor.last_name
ORDER BY average_rating DESC;

-- 5. Absences, joined across attendance, bookings, users, slots, and subjects
SELECT CONCAT(u.first_name, ' ', u.last_name) AS tutee,
       s.subject_name,
       a.slot_date,
       att.attendance_status
FROM attendance att
JOIN bookings b           ON b.booking_id = att.booking_id
JOIN users u              ON u.user_id = b.tutee_id
JOIN availability_slots a ON a.slot_id = b.slot_id
JOIN subjects s           ON s.subject_id = a.subject_id
WHERE att.attendance_status = 'Absent'
ORDER BY a.slot_date;