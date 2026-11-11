-- =====================================================================
-- University Data Platform: schema (DDL)
-- Database: university_db (PostgreSQL)
-- Tables are created in dependency order: a table is only created
-- after every table it references with a FOREIGN KEY.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Independent tables (no foreign keys)
-- ---------------------------------------------------------------------

CREATE TABLE departments (
    department_id    INTEGER      PRIMARY KEY,
    department_name  VARCHAR(100) NOT NULL UNIQUE,
    building         VARCHAR(50)  NOT NULL,
    phone            VARCHAR(20)
);

CREATE TABLE registration_periods (
    period_id   INTEGER     PRIMARY KEY,
    semester    VARCHAR(30) NOT NULL,
    start_date  DATE        NOT NULL,
    end_date    DATE        NOT NULL,
    CONSTRAINT ck_periods_dates CHECK (end_date > start_date)
);

CREATE TABLE students (
    student_id       INTEGER      PRIMARY KEY,
    first_name       VARCHAR(50)  NOT NULL,
    last_name        VARCHAR(50)  NOT NULL,
    email            VARCHAR(120) NOT NULL UNIQUE,
    enrollment_date  DATE         NOT NULL DEFAULT CURRENT_DATE
);

-- ---------------------------------------------------------------------
-- 2. Tables that depend on departments
-- ---------------------------------------------------------------------

CREATE TABLE courses (
    course_id      INTEGER      PRIMARY KEY,
    course_code    VARCHAR(10)  NOT NULL UNIQUE,
    title          VARCHAR(100) NOT NULL,
    credits        INTEGER      NOT NULL,
    department_id  INTEGER      NOT NULL,
    CONSTRAINT ck_courses_credits CHECK (credits > 0),
    CONSTRAINT fk_courses_department
        FOREIGN KEY (department_id) REFERENCES departments (department_id)
        ON DELETE RESTRICT
);

CREATE TABLE professors (
    professor_id   INTEGER      PRIMARY KEY,
    first_name     VARCHAR(50)  NOT NULL,
    last_name      VARCHAR(50)  NOT NULL,
    email          VARCHAR(120) NOT NULL UNIQUE,
    department_id  INTEGER      NOT NULL,
    CONSTRAINT fk_professors_department
        FOREIGN KEY (department_id) REFERENCES departments (department_id)
        ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- 3. Tables that depend on courses
-- ---------------------------------------------------------------------

-- Self-referencing many-to-many: a course can require other courses
CREATE TABLE course_prerequisites (
    course_id               INTEGER      NOT NULL,
    prerequisite_course_id  INTEGER      NOT NULL,
    min_grade               NUMERIC(5,2) NOT NULL DEFAULT 40,
    CONSTRAINT pk_course_prerequisites
        PRIMARY KEY (course_id, prerequisite_course_id),
    CONSTRAINT fk_prereq_course
        FOREIGN KEY (course_id) REFERENCES courses (course_id)
        ON DELETE RESTRICT,
    CONSTRAINT fk_prereq_required
        FOREIGN KEY (prerequisite_course_id) REFERENCES courses (course_id)
        ON DELETE RESTRICT,
    CONSTRAINT ck_prereq_not_self CHECK (course_id <> prerequisite_course_id),
    CONSTRAINT ck_prereq_min_grade CHECK (min_grade BETWEEN 0 AND 100)
);

CREATE TABLE modules (
    module_id    INTEGER      PRIMARY KEY,
    module_code  VARCHAR(10)  NOT NULL UNIQUE,
    title        VARCHAR(100) NOT NULL,
    course_id    INTEGER      NOT NULL,
    CONSTRAINT fk_modules_course
        FOREIGN KEY (course_id) REFERENCES courses (course_id)
        ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- 4. Class groups (module + professor + period)
-- ---------------------------------------------------------------------

CREATE TABLE class_groups (
    group_id      INTEGER     PRIMARY KEY,
    schedule      VARCHAR(50) NOT NULL,
    location      VARCHAR(50) NOT NULL,
    module_id     INTEGER     NOT NULL,
    professor_id  INTEGER     NOT NULL,
    period_id     INTEGER     NOT NULL,
    CONSTRAINT fk_groups_module
        FOREIGN KEY (module_id) REFERENCES modules (module_id)
        ON DELETE RESTRICT,
    CONSTRAINT fk_groups_professor
        FOREIGN KEY (professor_id) REFERENCES professors (professor_id)
        ON DELETE RESTRICT,
    CONSTRAINT fk_groups_period
        FOREIGN KEY (period_id) REFERENCES registration_periods (period_id)
        ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- 5. Registrations and grades
-- ---------------------------------------------------------------------

CREATE TABLE registrations (
    registration_id    INTEGER     PRIMARY KEY,
    registration_date  DATE        NOT NULL DEFAULT CURRENT_DATE,
    status             VARCHAR(20) NOT NULL DEFAULT 'Registered',
    student_id         INTEGER     NOT NULL,
    group_id           INTEGER     NOT NULL,
    CONSTRAINT ck_registrations_status
        CHECK (status IN ('Registered', 'Completed', 'Dropped')),
    CONSTRAINT uq_registrations_student_group
        UNIQUE (student_id, group_id),
    CONSTRAINT fk_registrations_student
        FOREIGN KEY (student_id) REFERENCES students (student_id)
        ON DELETE RESTRICT,
    CONSTRAINT fk_registrations_group
        FOREIGN KEY (group_id) REFERENCES class_groups (group_id)
        ON DELETE RESTRICT
);

-- One grade per registration (1:1), deleted together with its registration
CREATE TABLE grades (
    grade_id         INTEGER      PRIMARY KEY,
    grade_value      NUMERIC(5,2) NOT NULL,
    grade_date       DATE         NOT NULL,
    registration_id  INTEGER      NOT NULL UNIQUE,
    CONSTRAINT ck_grades_value CHECK (grade_value BETWEEN 0 AND 100),
    CONSTRAINT fk_grades_registration
        FOREIGN KEY (registration_id) REFERENCES registrations (registration_id)
        ON DELETE CASCADE
);

-- ---------------------------------------------------------------------
-- 6. Indexes on foreign key columns
-- PostgreSQL does NOT index foreign keys automatically.
-- Columns already covered by a PRIMARY KEY or UNIQUE constraint
-- (e.g. grades.registration_id, registrations.student_id) need no extra index.
-- ---------------------------------------------------------------------

CREATE INDEX idx_courses_department    ON courses (department_id);
CREATE INDEX idx_professors_department ON professors (department_id);
CREATE INDEX idx_prereq_required       ON course_prerequisites (prerequisite_course_id);
CREATE INDEX idx_modules_course        ON modules (course_id);
CREATE INDEX idx_groups_module         ON class_groups (module_id);
CREATE INDEX idx_groups_professor      ON class_groups (professor_id);
CREATE INDEX idx_groups_period         ON class_groups (period_id);
CREATE INDEX idx_registrations_group   ON registrations (group_id);

COMMIT;