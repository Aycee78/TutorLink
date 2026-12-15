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

-- STEP 2: validate and move the rows (shows the rejected rows, then a summary)
CALL sp_process_import('SubjectCatalog');
CALL sp_process_import('ClassList');

-- STEP 3: verify (expect 2 subjects and 2 tutees)
SELECT COUNT(*) AS imported_subjects
FROM subjects WHERE subject_code IN ('CHEM101', 'ECON101');
SELECT COUNT(*) AS imported_tutees
FROM users WHERE school_id IN ('2024-00301', '2024-00302');

-- EXPORT: verified volunteer hours for certification
SELECT * FROM v_volunteer_hours_certification;

-- To save the export as a file, run this in Git Bash (not inside MySQL):
-- mysql -u root -p tutorlink --batch -e "SELECT * FROM v_volunteer_hours_certification" > volunteer_hours_report.tsv