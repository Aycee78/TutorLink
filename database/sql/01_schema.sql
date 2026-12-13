CREATE DATABASE IF NOT EXISTS tutorlink;
USE tutorlink;

CREATE TABLE roles (
    role_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    role_name VARCHAR(20) NOT NULL UNIQUE
);

CREATE TABLE users (
    user_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    role_id INT UNSIGNED NOT NULL,
    school_id VARCHAR(20) NOT NULL UNIQUE,
    first_name VARCHAR(50) NOT NULL,
    last_name VARCHAR(50) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE CHECK (email LIKE '%_@_%._%'),
    password_hash VARCHAR(255) NOT NULL,
    phone VARCHAR(20) NULL,
    account_status ENUM('Active','Suspended','Deactivated') NOT NULL DEFAULT 'Active',
    no_show_count INT UNSIGNED NOT NULL DEFAULT 0,
    blocked_until DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (role_id) REFERENCES roles (role_id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE subjects (
    subject_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    subject_code VARCHAR(15) NOT NULL UNIQUE,
    subject_name VARCHAR(100) NOT NULL,
    department VARCHAR(60) NOT NULL,
    is_active INT NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))
);

CREATE TABLE tutor_applications (
    application_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    applicant_id INT UNSIGNED NOT NULL,
    subject_id INT UNSIGNED NOT NULL,
    grade_in_subject DECIMAL(3,2) NOT NULL CHECK (grade_in_subject BETWEEN 1.00 AND 5.00),
    statement VARCHAR(500) NULL,
    status ENUM('Pending','Approved','Rejected') NOT NULL DEFAULT 'Pending',
    reviewed_by INT UNSIGNED NULL,
    reviewed_at DATETIME NULL,
    remarks VARCHAR(255) NULL,
    applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (applicant_id, subject_id),
    CONSTRAINT chk_app_review CHECK (
        (status = 'Pending' AND reviewed_by IS NULL AND reviewed_at IS NULL)
        OR
        (status <> 'Pending' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL)
    ),
    FOREIGN KEY (applicant_id) REFERENCES users (user_id),
    FOREIGN KEY (subject_id) REFERENCES subjects (subject_id),
    FOREIGN KEY (reviewed_by) REFERENCES users (user_id)
);

CREATE TABLE tutor_subjects (
    tutor_id INT UNSIGNED NOT NULL,
    subject_id INT UNSIGNED NOT NULL,
    approved_on DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (tutor_id, subject_id),
    FOREIGN KEY (tutor_id) REFERENCES users (user_id),
    FOREIGN KEY (subject_id) REFERENCES subjects (subject_id)
);

CREATE TABLE availability_slots (
    slot_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    tutor_id INT UNSIGNED NOT NULL,
    subject_id INT UNSIGNED NOT NULL,
    slot_date DATE NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    delivery_mode ENUM('Room','Online') NOT NULL,
    location_or_link VARCHAR(255) NOT NULL,
    max_tutees INT UNSIGNED NOT NULL DEFAULT 1 CHECK (max_tutees BETWEEN 1 AND 10),
    seats_taken INT UNSIGNED NOT NULL DEFAULT 0,
    slot_status ENUM('Open','Full','Cancelled','Completed') NOT NULL DEFAULT 'Open',
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (tutor_id, slot_date, start_time),
    CHECK (end_time > start_time),
    CHECK (seats_taken <= max_tutees),
    CHECK (slot_status <> 'Full' OR seats_taken = max_tutees),
    FOREIGN KEY (tutor_id, subject_id)
        REFERENCES tutor_subjects (tutor_id, subject_id)
);

CREATE TABLE bookings (
    booking_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    slot_id INT UNSIGNED NOT NULL,
    tutee_id INT UNSIGNED NOT NULL,
    booking_status ENUM('Booked','Cancelled','Completed','No-Show') NOT NULL DEFAULT 'Booked',
    booked_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    cancelled_at DATETIME NULL,
    topic_notes VARCHAR(255) NULL,
    UNIQUE (slot_id, tutee_id),
    CHECK (
        (booking_status = 'Cancelled' AND cancelled_at IS NOT NULL)
        OR
        (booking_status <> 'Cancelled' AND cancelled_at IS NULL)
    ),
    FOREIGN KEY (slot_id) REFERENCES availability_slots (slot_id),
    FOREIGN KEY (tutee_id) REFERENCES users (user_id)
);

CREATE TABLE attendance (
    attendance_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    booking_id INT UNSIGNED NOT NULL UNIQUE,
    attendance_status ENUM('Present','Absent','Late') NOT NULL,
    marked_by INT UNSIGNED NOT NULL,
    marked_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    remarks VARCHAR(255) NULL,
    FOREIGN KEY (booking_id) REFERENCES bookings (booking_id),
    FOREIGN KEY (marked_by) REFERENCES users (user_id)
);

CREATE TABLE feedback (
    feedback_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    booking_id INT UNSIGNED NOT NULL UNIQUE,
    rating INT UNSIGNED NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comments VARCHAR(500) NULL,
    submitted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (booking_id) REFERENCES bookings (booking_id)
);

CREATE TABLE volunteer_hours (
    credit_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    tutor_id INT UNSIGNED NOT NULL,
    slot_id INT UNSIGNED NOT NULL UNIQUE,
    hours_credited DECIMAL(4,2) NOT NULL CHECK (hours_credited > 0 AND hours_credited <= 8),
    verification_status ENUM('Pending','Verified','Rejected') NOT NULL DEFAULT 'Pending',
    verified_by INT UNSIGNED NULL,
    credited_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    verified_at DATETIME NULL,
    CONSTRAINT chk_vh_verify CHECK (
        (verification_status = 'Pending' AND verified_by IS NULL AND verified_at IS NULL)
        OR
        (verification_status <> 'Pending' AND verified_by IS NOT NULL AND verified_at IS NOT NULL)
    ),
    FOREIGN KEY (tutor_id) REFERENCES users (user_id),
    FOREIGN KEY (slot_id) REFERENCES availability_slots (slot_id),
    FOREIGN KEY (verified_by) REFERENCES users (user_id)
);

CREATE TABLE audit_log (
    audit_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    table_name VARCHAR(64) NOT NULL,
    record_id VARCHAR(64) NOT NULL,
    action_type ENUM('INSERT','UPDATE','DELETE') NOT NULL,
    old_values JSON NULL,
    new_values JSON NULL,
    changed_by VARCHAR(100) NOT NULL,
    changed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE import_staging (
    staging_id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    import_type ENUM('ClassList','SubjectCatalog') NOT NULL,
    school_id VARCHAR(20) NULL,
    first_name VARCHAR(50) NULL,
    last_name VARCHAR(50) NULL,
    email VARCHAR(100) NULL,
    subject_code VARCHAR(15) NULL,
    subject_name VARCHAR(100) NULL,
    department VARCHAR(60) NULL,
    imported_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    is_processed INT NOT NULL DEFAULT 0 CHECK (is_processed IN (0,1))
);

INSERT INTO roles (role_name) VALUES ('Tutee'), ('Tutor'), ('Adviser');