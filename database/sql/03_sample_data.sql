-- TutorLink | Sample Data | Business Analyst
-- Run AFTER 01_schema.sql and 02_indexes.sql (before the triggers in 05_triggers.sql)
-- roles are seeded in 01_schema.sql: 1 = Tutee, 2 = Tutor, 3 = Adviser
USE tutorlink;

SET @sample_hash = 'SAMPLE_HASH_NOT_A_REAL_PASSWORD';

-- Users: 1 adviser, 4 tutors (2, 3, 4, 11), 6 tutees (5 to 10)
-- All accounts are Active (the column default). no_show_count matches the two No-Show bookings below.
INSERT INTO users (user_id, role_id, school_id, first_name, last_name, email, password_hash, no_show_count) VALUES
(1,  3, 'ADV-0001',   'Maria',  'Santos',   'msantos@pup.edu.ph',   @sample_hash, 0),
(2,  2, '2023-00101', 'Carlo',  'Reyes',    'creyes@pup.edu.ph',    @sample_hash, 0),
(3,  2, '2023-00102', 'Bianca', 'Dizon',    'bdizon@pup.edu.ph',    @sample_hash, 0),
(4,  2, '2022-00077', 'Andrei', 'Lim',      'alim@pup.edu.ph',      @sample_hash, 0),
(5,  1, '2024-00201', 'Kyla',   'Navarro',  'knavarro@pup.edu.ph',  @sample_hash, 0),
(6,  1, '2024-00202', 'Jomar',  'Pascual',  'jpascual@pup.edu.ph',  @sample_hash, 0),
(7,  1, '2024-00203', 'Trixie', 'Mendoza',  'tmendoza@pup.edu.ph',  @sample_hash, 0),
(8,  1, '2024-00204', 'Paolo',  'Garcia',   'pgarcia@pup.edu.ph',   @sample_hash, 0),
(9,  1, '2024-00205', 'Lea',    'Domingo',  'ldomingo@pup.edu.ph',  @sample_hash, 1),
(10, 1, '2024-00206', 'Rico',   'Santiago', 'rsantiago@pup.edu.ph', @sample_hash, 1),
(11, 2, '2023-00150', 'Dennis', 'Uy',       'duy@pup.edu.ph',       @sample_hash, 0);

INSERT INTO subjects (subject_id, subject_code, subject_name, department) VALUES
(1, 'MATH101', 'Calculus I',                  'Mathematics'),
(2, 'COMP101', 'Introduction to Programming', 'Computer Science'),
(3, 'STAT101', 'Statistics',                  'Mathematics'),
(4, 'PHYS101', 'Physics I',                   'Physics'),
(5, 'ENGL101', 'Communication Skills',        'Languages');

-- Tutor applications: mostly Approved, one Pending, one Rejected
INSERT INTO tutor_applications
(applicant_id, subject_id, grade_in_subject, statement, status, reviewed_by, reviewed_at, remarks) VALUES
(2,  1, 1.25, 'Calculus I grade of 1.25, happy to help classmates.', 'Approved', 1,    '2026-09-02 10:00:00', NULL),
(2,  3, 1.50, 'Enjoy explaining statistics.',                        'Approved', 1,    '2026-09-02 10:05:00', NULL),
(3,  2, 1.00, 'Programming tutor in my org.',                        'Approved', 1,    '2026-09-03 09:00:00', NULL),
(3,  5, 1.25, 'Writing and speech coach.',                           'Approved', 1,    '2026-09-03 09:05:00', NULL),
(4,  1, 1.50, 'Peer tutor since first year.',                        'Approved', 1,    '2026-09-04 11:00:00', NULL),
(4,  4, 1.75, 'Physics lab assistant.',                              'Approved', 1,    '2026-09-04 11:05:00', NULL),
(4,  3, 1.75, 'Also interested in statistics.',                      'Pending',  NULL, NULL,                  NULL),
(3,  4, 2.50, 'Would like to tutor physics.',                        'Rejected', 1,    '2026-09-05 14:00:00', 'Grade below the tutoring requirement.'),
(11, 2, 1.25, 'Can tutor programming fundamentals.',                 'Approved', 1,    '2026-09-06 10:00:00', NULL);

-- Approved tutor-subject pairs only (the Pending and Rejected applications get no row here)
INSERT INTO tutor_subjects (tutor_id, subject_id, approved_on) VALUES
(2,  1, '2026-09-02 10:00:00'),
(2,  3, '2026-09-02 10:05:00'),
(3,  2, '2026-09-03 09:00:00'),
(3,  5, '2026-09-03 09:05:00'),
(4,  1, '2026-09-04 11:00:00'),
(4,  4, '2026-09-04 11:05:00'),
(11, 2, '2026-09-06 10:00:00');

-- Slots
--   1 = upcoming Friday-afternoon slot, FULL (3/3)      5 = upcoming, OPEN with free seats (0/3)
--   2, 3, 7 = completed sessions                        4 = upcoming, open (1/3)    6 = upcoming, full (2/2)
INSERT INTO availability_slots
(slot_id, tutor_id, subject_id, slot_date, start_time, end_time, delivery_mode, location_or_link, max_tutees, seats_taken, slot_status) VALUES
(1, 2, 1, '2026-12-18', '15:00:00', '17:00:00', 'Room',   'Room 301',                               3, 3, 'Full'),
(2, 2, 3, '2026-11-28', '09:00:00', '11:00:00', 'Online', 'https://meet.example.com/stat101-nov28', 4, 2, 'Completed'),
(3, 3, 2, '2026-11-24', '13:00:00', '15:00:00', 'Room',   'Room 205',                               2, 2, 'Completed'),
(4, 4, 4, '2026-12-21', '10:00:00', '12:00:00', 'Room',   'Room 110',                               3, 1, 'Open'),
(5, 4, 1, '2026-12-22', '14:00:00', '16:00:00', 'Online', 'https://meet.example.com/math101-dec22', 3, 0, 'Open'),
(6, 3, 5, '2026-12-17', '13:00:00', '15:00:00', 'Room',   'Room 207',                               2, 2, 'Full'),
(7, 2, 1, '2026-11-20', '15:00:00', '17:00:00', 'Room',   'Room 301',                               3, 3, 'Completed');

-- Bookings. Only 'Cancelled' rows have cancelled_at. Tutees 5 and 6 have no booking on slots 1 or 5.
INSERT INTO bookings (booking_id, slot_id, tutee_id, booking_status, booked_at, cancelled_at, topic_notes) VALUES
(1,  7, 5,  'Completed', '2026-11-15 09:00:00', NULL,                  'Limits and continuity'),
(2,  7, 6,  'Completed', '2026-11-15 09:30:00', NULL,                  'Derivatives'),
(3,  7, 7,  'Completed', '2026-11-16 10:00:00', NULL,                  'Review before midterms'),
(4,  2, 8,  'Completed', '2026-11-22 08:00:00', NULL,                  'Probability basics'),
(5,  2, 9,  'No-Show',   '2026-11-22 08:15:00', NULL,                  'Hypothesis testing'),
(6,  3, 5,  'Completed', '2026-11-18 16:00:00', NULL,                  'Loops and functions'),
(7,  3, 10, 'No-Show',   '2026-11-18 16:30:00', NULL,                  'Debugging help'),
(8,  4, 6,  'Booked',    '2026-12-10 08:30:00', NULL,                  'Kinematics'),
(9,  5, 7,  'Cancelled', '2026-12-08 10:00:00', '2026-12-09 12:00:00', 'Integrals'),
(10, 6, 8,  'Booked',    '2026-12-11 09:00:00', NULL,                  'Essay structure'),
(11, 6, 9,  'Booked',    '2026-12-11 09:10:00', NULL,                  'Speech practice'),
(12, 1, 7,  'Booked',    '2026-12-10 09:00:00', NULL,                  'Midterm review'),
(13, 1, 8,  'Booked',    '2026-12-10 09:20:00', NULL,                  'Derivative drills'),
(14, 1, 9,  'Booked',    '2026-12-10 09:40:00', NULL,                  'Limits practice');

-- Attendance is only marked for sessions that already happened (marked_by = the tutor)
INSERT INTO attendance (booking_id, attendance_status, marked_by, marked_at) VALUES
(1, 'Present', 2, '2026-11-20 17:05:00'),
(2, 'Present', 2, '2026-11-20 17:05:00'),
(3, 'Late',    2, '2026-11-20 17:05:00'),
(4, 'Present', 2, '2026-11-28 11:05:00'),
(5, 'Absent',  2, '2026-11-28 11:05:00'),
(6, 'Present', 3, '2026-11-24 15:05:00'),
(7, 'Absent',  3, '2026-11-24 15:05:00');

INSERT INTO feedback (booking_id, rating, comments, submitted_at) VALUES
(1, 5, 'Made limits finally make sense.', '2026-11-20 18:00:00'),
(2, 4, 'Clear explanations.',             '2026-11-20 18:10:00'),
(3, 4, 'Great even though I was late.',   '2026-11-20 18:20:00'),
(4, 5, 'Very patient tutor.',             '2026-11-28 12:00:00'),
(6, 5, 'Debugging tips were gold.',       '2026-11-24 16:00:00');

-- Two verified credits and one still pending adviser verification
INSERT INTO volunteer_hours
(tutor_id, slot_id, hours_credited, verification_status, verified_by, credited_at, verified_at) VALUES
(2, 7, 2.00, 'Verified', 1,    '2026-11-20 17:30:00', '2026-11-21 09:00:00'),
(2, 2, 2.00, 'Verified', 1,    '2026-11-28 11:30:00', '2026-11-29 09:00:00'),
(3, 3, 2.00, 'Pending',  NULL, '2026-11-24 15:30:00', NULL);