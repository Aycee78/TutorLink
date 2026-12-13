-- TutorLink | Sample Data | Business Analyst

INSERT INTO users (user_id, full_name, email, role, student_no) VALUES
(1,  'Prof. Maria Santos', 'msantos@pup.edu.ph',   'adviser', NULL),
(2,  'Carlo Reyes',        'creyes@pup.edu.ph',    'tutor',   '2023-00101'),
(3,  'Bianca Dizon',       'bdizon@pup.edu.ph',    'tutor',   '2023-00102'),
(4,  'Andrei Lim',         'alim@pup.edu.ph',      'tutor',   '2022-00077'),
(5,  'Kyla Navarro',       'knavarro@pup.edu.ph',  'tutee',   '2024-00201'),
(6,  'Jomar Pascual',      'jpascual@pup.edu.ph',  'tutee',   '2024-00202'),
(7,  'Trixie Mendoza',     'tmendoza@pup.edu.ph',  'tutee',   '2024-00203'),
(8,  'Paolo Garcia',       'pgarcia@pup.edu.ph',   'tutee',   '2024-00204'),
(9,  'Lea Domingo',        'ldomingo@pup.edu.ph',  'tutee',   '2024-00205'),
(10, 'Rico Santiago',      'rsantiago@pup.edu.ph', 'tutee',   '2024-00206');

INSERT INTO subjects (subject_id, subject_code, subject_name) VALUES
(1, 'MATH101', 'Calculus I'),
(2, 'COMP101', 'Introduction to Programming'),
(3, 'STAT101', 'Statistics'),
(4, 'PHYS101', 'Physics I'),
(5, 'ENGL101', 'Communication Skills');

INSERT INTO tutor_subjects (tutor_id, subject_id, status) VALUES
(2, 1, 'Approved'),
(2, 3, 'Approved'),
(3, 2, 'Approved'),
(3, 5, 'Approved'),
(4, 1, 'Approved'),
(4, 4, 'Approved'),
(4, 3, 'Pending');

INSERT INTO availability_slots
(slot_id, tutor_id, subject_id, slot_start, slot_end, location, max_tutees, seats_taken) VALUES
(1, 2, 1, '2026-11-27 15:00:00', '2026-11-27 17:00:00', 'Room 301', 3, 3),
(2, 2, 3, '2026-11-28 09:00:00', '2026-11-28 11:00:00', 'Online',   4, 2),
(3, 3, 2, '2026-11-24 13:00:00', '2026-11-24 15:00:00', 'Room 205', 2, 2),
(4, 4, 4, '2026-12-14 10:00:00', '2026-12-14 12:00:00', 'Room 110', 3, 1),
(5, 4, 1, '2026-12-15 14:00:00', '2026-12-15 16:00:00', 'Online',   3, 0);

INSERT INTO bookings (booking_id, slot_id, tutee_id, booking_status, attendance_status) VALUES
(1, 1, 5,  'Booked',    'Present'),
(2, 1, 6,  'Booked',    'Present'),
(3, 1, 7,  'Booked',    'Late'),
(4, 2, 8,  'Booked',    'Present'),
(5, 2, 9,  'Booked',    'Absent'),
(6, 3, 5,  'Booked',    'Present'),
(7, 3, 10, 'Booked',    'Absent'),
(8, 4, 6,  'Booked',    NULL),
(9, 5, 7,  'Cancelled', NULL);

INSERT INTO feedback (booking_id, rating, comment) VALUES
(1, 5, 'Made limits finally make sense.'),
(2, 4, 'Clear explanations.'),
(3, 4, 'Great even though I was late.'),
(4, 5, 'Very patient tutor.'),
(6, 5, 'Debugging tips were gold.');

INSERT INTO volunteer_hours (tutor_id, slot_id, hours_credited) VALUES
(2, 1, 2.00),
(2, 2, 2.00),
(3, 3, 2.00);