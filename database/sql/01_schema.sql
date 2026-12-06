CREATE DATABASE IF NOT EXISTS tutorlink
  DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE tutorlink;

CREATE TABLE roles (
  role_id    TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
  role_name  VARCHAR(20)      NOT NULL,
  PRIMARY KEY (role_id),
  UNIQUE KEY uq_roles_name (role_name)
) ENGINE=InnoDB;

CREATE TABLE users (
  user_id         INT UNSIGNED     NOT NULL AUTO_INCREMENT,
  role_id         TINYINT UNSIGNED NOT NULL,
  school_id       VARCHAR(20)      NOT NULL,
  first_name      VARCHAR(50)      NOT NULL,
  last_name       VARCHAR(50)      NOT NULL,
  email           VARCHAR(100)     NOT NULL,
  password_hash   VARCHAR(255)     NOT NULL,
  phone           VARCHAR(20)      NULL,
  account_status  ENUM('Active','Suspended','Deactivated') NOT NULL DEFAULT 'Active',
  no_show_count   TINYINT UNSIGNED NOT NULL DEFAULT 0,
  blocked_until   DATETIME         NULL,
  created_at      DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at      DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id),
  UNIQUE KEY uq_users_email (email),
  UNIQUE KEY uq_users_school_id (school_id),
  CONSTRAINT chk_users_email CHECK (email LIKE '%_@_%._%'),
  CONSTRAINT fk_users_role FOREIGN KEY (role_id) REFERENCES roles (role_id)
    ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE subjects (
  subject_id    SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
  subject_code  VARCHAR(15)       NOT NULL,
  subject_name  VARCHAR(100)      NOT NULL,
  department    VARCHAR(60)       NOT NULL,
  is_active     TINYINT(1)        NOT NULL DEFAULT 1,
  PRIMARY KEY (subject_id),
  UNIQUE KEY uq_subjects_code (subject_code),
  CONSTRAINT chk_subjects_active CHECK (is_active IN (0,1))
) ENGINE=InnoDB;

CREATE TABLE tutor_applications (
  application_id    INT UNSIGNED      NOT NULL AUTO_INCREMENT,
  applicant_id      INT UNSIGNED      NOT NULL,
  subject_id        SMALLINT UNSIGNED NOT NULL,
  grade_in_subject  DECIMAL(3,2)      NOT NULL,   -- 1.00 (best) to 5.00; adjust to your school's scale
  statement         VARCHAR(500)      NULL,
  status            ENUM('Pending','Approved','Rejected') NOT NULL DEFAULT 'Pending',
  reviewed_by       INT UNSIGNED      NULL,
  reviewed_at       DATETIME          NULL,
  remarks           VARCHAR(255)      NULL,
  applied_at        DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
  is_open           TINYINT GENERATED ALWAYS AS (IF(status <> 'Rejected', 1, NULL)) STORED,
  PRIMARY KEY (application_id),
  UNIQUE KEY uq_one_open_application (applicant_id, subject_id, is_open),
  CONSTRAINT chk_app_grade CHECK (grade_in_subject BETWEEN 1.00 AND 5.00),
  CONSTRAINT chk_app_review CHECK (
    (status = 'Pending' AND reviewed_by IS NULL AND reviewed_at IS NULL)
    OR (status <> 'Pending' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL)),
  CONSTRAINT fk_app_applicant FOREIGN KEY (applicant_id) REFERENCES users (user_id),
  CONSTRAINT fk_app_subject   FOREIGN KEY (subject_id)   REFERENCES subjects (subject_id),
  CONSTRAINT fk_app_reviewer  FOREIGN KEY (reviewed_by)  REFERENCES users (user_id)
) ENGINE=InnoDB;

CREATE TABLE tutor_subjects (
  tutor_id     INT UNSIGNED      NOT NULL,
  subject_id   SMALLINT UNSIGNED NOT NULL,
  approved_on  DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (tutor_id, subject_id),
  CONSTRAINT fk_ts_tutor   FOREIGN KEY (tutor_id)   REFERENCES users (user_id),
  CONSTRAINT fk_ts_subject FOREIGN KEY (subject_id) REFERENCES subjects (subject_id)
) ENGINE=InnoDB;

CREATE TABLE availability_slots (
  slot_id           INT UNSIGNED      NOT NULL AUTO_INCREMENT,
  tutor_id          INT UNSIGNED      NOT NULL,
  subject_id        SMALLINT UNSIGNED NOT NULL,
  slot_date         DATE              NOT NULL,
  start_time        TIME              NOT NULL,
  end_time          TIME              NOT NULL,
  delivery_mode     ENUM('Room','Online') NOT NULL,
  location_or_link  VARCHAR(255)      NOT NULL,
  max_tutees        TINYINT UNSIGNED  NOT NULL DEFAULT 1,
  seats_taken       TINYINT UNSIGNED  NOT NULL DEFAULT 0,
  slot_status       ENUM('Open','Full','Cancelled','Completed') NOT NULL DEFAULT 'Open',
  created_at        DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (slot_id),
  UNIQUE KEY uq_slot_tutor_time (tutor_id, slot_date, start_time),
  CONSTRAINT chk_slot_times CHECK (end_time > start_time),
  CONSTRAINT chk_slot_max   CHECK (max_tutees BETWEEN 1 AND 10),
  CONSTRAINT chk_slot_seats CHECK (seats_taken <= max_tutees),
  -- a slot marked Full must actually have every seat taken
  CONSTRAINT chk_slot_full  CHECK (slot_status <> 'Full' OR seats_taken = max_tutees),
  -- a tutor can only post slots for subjects they were approved for
  CONSTRAINT fk_slot_tutor_subject FOREIGN KEY (tutor_id, subject_id)
    REFERENCES tutor_subjects (tutor_id, subject_id)
) ENGINE=InnoDB;

CREATE TABLE bookings (
  booking_id      INT UNSIGNED NOT NULL AUTO_INCREMENT,
  slot_id         INT UNSIGNED NOT NULL,
  tutee_id        INT UNSIGNED NOT NULL,
  booking_status  ENUM('Booked','Cancelled','Completed','No-Show') NOT NULL DEFAULT 'Booked',
  booked_at       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  cancelled_at    DATETIME     NULL,
  topic_notes     VARCHAR(255) NULL,
  -- 1 while the booking is not cancelled, NULL when cancelled (lets a tutee rebook the same slot)
  is_active       TINYINT GENERATED ALWAYS AS (IF(booking_status <> 'Cancelled', 1, NULL)) STORED,
  PRIMARY KEY (booking_id),
  UNIQUE KEY uq_one_active_booking (slot_id, tutee_id, is_active),
  CONSTRAINT chk_booking_cancel CHECK (
    (booking_status = 'Cancelled' AND cancelled_at IS NOT NULL)
    OR (booking_status <> 'Cancelled' AND cancelled_at IS NULL)),
  CONSTRAINT fk_booking_slot  FOREIGN KEY (slot_id)  REFERENCES availability_slots (slot_id),
  CONSTRAINT fk_booking_tutee FOREIGN KEY (tutee_id) REFERENCES users (user_id)
) ENGINE=InnoDB;

CREATE TABLE attendance (
  attendance_id      INT UNSIGNED NOT NULL AUTO_INCREMENT,
  booking_id         INT UNSIGNED NOT NULL,
  attendance_status  ENUM('Present','Absent','Late') NOT NULL,
  marked_by          INT UNSIGNED NOT NULL,
  marked_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  remarks            VARCHAR(255) NULL,
  PRIMARY KEY (attendance_id),
  UNIQUE KEY uq_attendance_booking (booking_id),
  CONSTRAINT fk_att_booking FOREIGN KEY (booking_id) REFERENCES bookings (booking_id),
  CONSTRAINT fk_att_marker  FOREIGN KEY (marked_by)  REFERENCES users (user_id)
) ENGINE=InnoDB;

CREATE TABLE feedback (
  feedback_id   INT UNSIGNED     NOT NULL AUTO_INCREMENT,
  booking_id    INT UNSIGNED     NOT NULL,
  rating        TINYINT UNSIGNED NOT NULL,
  comments      VARCHAR(500)     NULL,
  submitted_at  DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (feedback_id),
  UNIQUE KEY uq_feedback_booking (booking_id),
  CONSTRAINT chk_feedback_rating CHECK (rating BETWEEN 1 AND 5),
  CONSTRAINT fk_feedback_booking FOREIGN KEY (booking_id) REFERENCES bookings (booking_id)
) ENGINE=InnoDB;

CREATE TABLE volunteer_hours (
  credit_id            INT UNSIGNED NOT NULL AUTO_INCREMENT,
  tutor_id             INT UNSIGNED NOT NULL,
  slot_id              INT UNSIGNED NOT NULL,
  hours_credited       DECIMAL(4,2) NOT NULL,
  verification_status  ENUM('Pending','Verified','Rejected') NOT NULL DEFAULT 'Pending',
  verified_by          INT UNSIGNED NULL,
  credited_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  verified_at          DATETIME     NULL,
  PRIMARY KEY (credit_id),
  UNIQUE KEY uq_credit_per_slot (slot_id),
  CONSTRAINT chk_vh_hours CHECK (hours_credited > 0 AND hours_credited <= 8),
  CONSTRAINT chk_vh_verify CHECK (
    (verification_status = 'Pending' AND verified_by IS NULL AND verified_at IS NULL)
    OR (verification_status <> 'Pending' AND verified_by IS NOT NULL AND verified_at IS NOT NULL)),
  CONSTRAINT fk_vh_tutor    FOREIGN KEY (tutor_id)    REFERENCES users (user_id),
  CONSTRAINT fk_vh_slot     FOREIGN KEY (slot_id)     REFERENCES availability_slots (slot_id),
  CONSTRAINT fk_vh_verifier FOREIGN KEY (verified_by) REFERENCES users (user_id)
) ENGINE=InnoDB;

CREATE TABLE audit_log (
  audit_id     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  table_name   VARCHAR(64)     NOT NULL,
  record_id    VARCHAR(64)     NOT NULL,
  action_type  ENUM('INSERT','UPDATE','DELETE') NOT NULL,
  old_values   JSON            NULL,
  new_values   JSON            NULL,
  changed_by   VARCHAR(100)    NOT NULL DEFAULT (CURRENT_USER()),
  changed_at   DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (audit_id)
) ENGINE=InnoDB;

CREATE TABLE import_staging (
  staging_id      INT UNSIGNED NOT NULL AUTO_INCREMENT,
  import_type     ENUM('ClassList','SubjectCatalog') NOT NULL,
  school_id       VARCHAR(20)  NULL,
  first_name      VARCHAR(50)  NULL,
  last_name       VARCHAR(50)  NULL,
  email           VARCHAR(100) NULL,
  subject_code    VARCHAR(15)  NULL,
  subject_name    VARCHAR(100) NULL,
  department      VARCHAR(60)  NULL,
  imported_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  is_processed    TINYINT(1)   NOT NULL DEFAULT 0,
  PRIMARY KEY (staging_id),
  CONSTRAINT chk_staging_processed CHECK (is_processed IN (0,1))
) ENGINE=InnoDB;

INSERT INTO roles (role_name) VALUES ('Tutee'), ('Tutor'), ('Adviser');