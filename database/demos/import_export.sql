-- TutorLink | Data Import/Export Demo | Business Analyst
-- Run from the repo root so the CSV paths resolve:
--   mysql --local-infile=1 -u root -p
-- If LOAD DATA is blocked, run once as admin: SET GLOBAL local_infile = 1;
USE tutorlink;

-- STEP 1: load both CSV files into the staging table (nothing touches real tables yet)
LOAD DATA LOCAL INFILE 'database/demos/data/subjects.csv'
INTO TABLE import_staging
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(subject_code, subject_name, @department)
SET department  = TRIM(TRAILING '\r' FROM @department),
    import_type = 'SubjectCatalog';

LOAD DATA LOCAL INFILE 'database/demos/data/class_list.csv'
INTO TABLE import_staging
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(school_id, first_name, last_name, @email)
SET email       = TRIM(TRAILING '\r' FROM @email),
    import_type = 'ClassList';

-- STEP 2: show which rows will be rejected, and why
SELECT st.subject_code AS rejected_row, 'Subject code already exists' AS reason
FROM import_staging st
JOIN subjects s ON s.subject_code = st.subject_code
WHERE st.import_type = 'SubjectCatalog' AND st.is_processed = 0
UNION ALL
SELECT st.email, 'Invalid email format'
FROM import_staging st
WHERE st.import_type = 'ClassList' AND st.is_processed = 0
  AND st.email NOT LIKE '%_@_%._%'
UNION ALL
SELECT st.email, 'Email or school ID already registered'
FROM import_staging st
JOIN users u ON u.email = st.email OR u.school_id = st.school_id
WHERE st.import_type = 'ClassList' AND st.is_processed = 0;

-- STEP 3: move only the valid rows into the real tables
INSERT INTO subjects (subject_code, subject_name, department)
SELECT st.subject_code, st.subject_name, st.department
FROM import_staging st
WHERE st.import_type = 'SubjectCatalog'
  AND st.is_processed = 0
  AND NOT EXISTS (SELECT 1 FROM subjects s WHERE s.subject_code = st.subject_code);

INSERT INTO users (role_id, school_id, first_name, last_name, email, password_hash)
SELECT (SELECT role_id FROM roles WHERE role_name = 'Tutee'),
       st.school_id, st.first_name, st.last_name, st.email,
       'IMPORTED_RESET_REQUIRED'
FROM import_staging st
WHERE st.import_type = 'ClassList'
  AND st.is_processed = 0
  AND st.email LIKE '%_@_%._%'
  AND NOT EXISTS (SELECT 1 FROM users u
                  WHERE u.email = st.email OR u.school_id = st.school_id);

-- STEP 4: mark every staged row as processed
UPDATE import_staging SET is_processed = 1 WHERE is_processed = 0;

-- STEP 5: verify (expect 2 subjects and 2 tutees)
SELECT COUNT(*) AS imported_subjects
FROM subjects WHERE subject_code IN ('CHEM101', 'ECON101');
SELECT COUNT(*) AS imported_tutees
FROM users WHERE school_id IN ('2024-00301', '2024-00302');

-- EXPORT: verified volunteer hours for certification
SELECT * FROM v_volunteer_hours_certification;

-- To save the export as a file, run this in Git Bash (not inside MySQL):
-- mysql -u root -p tutorlink --batch -e "SELECT * FROM v_volunteer_hours_certification" > volunteer_hours_report.tsv