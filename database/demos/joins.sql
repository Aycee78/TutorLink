-- TutorLink | Multi-Table Query Demos | Business Analyst

-- 1. INNER JOIN: every booking with tutee, tutor, and subject
SELECT b.booking_id,
       tutee.full_name AS tutee,
       tutor.full_name AS tutor,
       s.subject_name,
       a.slot_start
FROM bookings b
INNER JOIN users tutee          ON tutee.user_id = b.tutee_id
INNER JOIN availability_slots a ON a.slot_id = b.slot_id
INNER JOIN users tutor          ON tutor.user_id = a.tutor_id
INNER JOIN subjects s           ON s.subject_id = a.subject_id;

-- 2. LEFT JOIN: tutors with no sessions yet
SELECT u.full_name, a.slot_id
FROM users u
LEFT JOIN availability_slots a ON a.tutor_id = u.user_id
WHERE u.role = 'tutor' AND a.slot_id IS NULL;

-- 3. LEFT JOIN: subjects nobody has booked
SELECT s.subject_name
FROM subjects s
LEFT JOIN availability_slots a ON a.subject_id = s.subject_id
LEFT JOIN bookings b           ON b.slot_id = a.slot_id AND b.booking_status = 'Booked'
WHERE b.booking_id IS NULL;

-- 4. Average rating per tutor (4-table join with aggregate)
SELECT tutor.full_name AS tutor,
       ROUND(AVG(f.rating), 2) AS average_rating,
       COUNT(f.feedback_id) AS total_reviews
FROM feedback f
JOIN bookings b           ON b.booking_id = f.booking_id
JOIN availability_slots a ON a.slot_id = b.slot_id
JOIN users tutor          ON tutor.user_id = a.tutor_id
GROUP BY tutor.user_id, tutor.full_name
ORDER BY average_rating DESC;

-- 5. Tutees with absences (no-show candidates)
SELECT u.full_name, COUNT(*) AS absences
FROM bookings b
JOIN users u ON u.user_id = b.tutee_id
WHERE b.attendance_status = 'Absent'
GROUP BY u.user_id, u.full_name
HAVING COUNT(*) >= 1;