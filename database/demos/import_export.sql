-- TutorLink | Data Import/Export Demo | Business Analyst
-- Start the client from the repo root with: mysql --local-infile=1 -u root -p
-- If needed, run once as admin: SET GLOBAL local_infile = 1;

-- IMPORT 1: subject catalog
LOAD DATA LOCAL INFILE 'database/demos/data/subjects.csv'
INTO TABLE subjects
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(subject_code, subject_name);

-- IMPORT 2: class list (all imported users become tutees)
LOAD DATA LOCAL INFILE 'database/demos/data/class_list.csv'
INTO TABLE users
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(full_name, email, student_no)
SET role = 'tutee';

-- Verify the import
SELECT COUNT(*) AS imported_subjects FROM subjects WHERE subject_code IN ('CHEM101','ECON101');
SELECT COUNT(*) AS imported_tutees   FROM users    WHERE student_no IN ('2024-00301','2024-00302');

-- EXPORT: volunteer-hour report for certification (the query to export)
SELECT u.full_name, u.student_no, SUM(v.hours_credited) AS total_hours
FROM volunteer_hours v
JOIN users u ON u.user_id = v.tutor_id
GROUP BY u.user_id, u.full_name, u.student_no;

-- To save it as a file, run this in Git Bash (not inside MySQL):
-- mysql -u root -p tutorlink -e "SELECT u.full_name, u.student_no, SUM(v.hours_credited) AS total_hours FROM volunteer_hours v JOIN users u ON u.user_id = v.tutor_id GROUP BY u.user_id, u.full_name, u.student_no" > volunteer_hours_report.tsv