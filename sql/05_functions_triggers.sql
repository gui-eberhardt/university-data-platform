-- =====================================================================
-- Guilherme University Data Platform: functions and triggers
-- Run AFTER 01_schema.sql and 02_load_data.sql.
-- The script can be run more than once: it uses CREATE OR REPLACE,
-- CREATE TABLE IF NOT EXISTS and DROP TRIGGER IF EXISTS.
-- Section 3 contains tests: run each test block on its own.
--
-- All functions live in the schema guilherme_university, named after the university.
-- A schema is a namespace inside the database: it groups the university's
-- business logic and keeps it apart from the tables in public.
-- Functions are called with the schema name: guilherme_university.fn_student_average(1)
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS guilherme_university;


-- =====================================================================
-- Section 1: FUNCTIONS
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1.1  Scalar function (returns one value), written in plain SQL
-- Business question: What is the average grade of a given student?
-- Returns NULL when the student has no grades yet.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.fn_student_average(p_student_id INT)
RETURNS NUMERIC
LANGUAGE sql
AS $$
    SELECT ROUND(AVG(gr.grade_value), 2)
    FROM registrations AS r
    INNER JOIN grades AS gr ON r.registration_id = gr.registration_id
    WHERE r.student_id = p_student_id;
$$;

-- Usage:
SELECT guilherme_university.fn_student_average(1) AS average_student_1;

SELECT s.student_id, s.first_name, s.last_name,
       guilherme_university.fn_student_average(s.student_id) AS average_grade
FROM students AS s
ORDER BY average_grade DESC NULLS LAST
LIMIT 10;


-- ---------------------------------------------------------------------
-- 1.2  Table function (returns a result set), written in plain SQL
-- Business question: What is each professor's workload in a given semester?
-- A table function is used in the FROM clause, like a table with parameters.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.fn_professor_workload(p_semester VARCHAR)
RETURNS TABLE (
    professor_id   INT,
    professor_name TEXT,
    total_groups   BIGINT,
    total_students BIGINT
)
LANGUAGE sql
AS $$
    SELECT p.professor_id,
           p.first_name || ' ' || p.last_name,
           COUNT(DISTINCT g.group_id),
           COUNT(DISTINCT r.student_id)
    FROM professors AS p
    INNER JOIN class_groups         AS g  ON p.professor_id = g.professor_id
    INNER JOIN registration_periods AS rp ON g.period_id    = rp.period_id
    LEFT  JOIN registrations        AS r  ON g.group_id     = r.group_id
                                         AND r.status <> 'Dropped'
    WHERE rp.semester = p_semester
    GROUP BY p.professor_id, p.first_name, p.last_name
    ORDER BY COUNT(DISTINCT r.student_id) DESC;
$$;

-- Usage:
SELECT * FROM guilherme_university.fn_professor_workload('2026-27 Semester 1');


-- ---------------------------------------------------------------------
-- 1.3  PL/pgSQL function with variables and IF logic
-- Business question: Can a given student enrol in a given course,
--                    based on its direct prerequisites?
-- Rule: for every prerequisite course, the student needs at least one grade
--       >= min_grade in a module of that prerequisite course.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.fn_is_eligible(p_student_id INT, p_course_id INT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_missing INT;
BEGIN
    -- Count the prerequisites the student has NOT yet passed
    SELECT COUNT(*)
    INTO v_missing
    FROM course_prerequisites AS cp
    WHERE cp.course_id = p_course_id
      AND NOT EXISTS (
          SELECT 1
          FROM modules AS m
          INNER JOIN class_groups  AS g  ON m.module_id = g.module_id
          INNER JOIN registrations AS r  ON g.group_id  = r.group_id
          INNER JOIN grades        AS gr ON r.registration_id = gr.registration_id
          WHERE m.course_id    = cp.prerequisite_course_id
            AND r.student_id   = p_student_id
            AND gr.grade_value >= cp.min_grade
      );

    IF v_missing = 0 THEN
        RETURN TRUE;   -- no prerequisites missing (or the course has none)
    ELSE
        RETURN FALSE;
    END IF;
END;
$$;

-- Usage: eligibility of every student for every course that has prerequisites
SELECT c.course_code, s.student_id, s.first_name, s.last_name,
       guilherme_university.fn_is_eligible(s.student_id, c.course_id) AS is_eligible
FROM courses AS c
CROSS JOIN students AS s
WHERE c.course_id IN (SELECT course_id FROM course_prerequisites)
ORDER BY c.course_code, s.student_id;



-- =====================================================================
-- Section 2: TRIGGERS
-- A trigger has two parts:
--   1. a trigger function (RETURNS trigger) with the logic
--   2. the trigger itself, which says WHEN (BEFORE/AFTER), on WHICH event
--      (INSERT/UPDATE/DELETE) and on WHICH table the function runs.
-- Inside the function, NEW is the row after the change and OLD the row before.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 2.1  BEFORE trigger that blocks invalid data
-- Business question: How do we stop grades being recorded for students
--                    who dropped the module?
-- RAISE EXCEPTION cancels the INSERT or UPDATE.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.trg_fn_block_grade_on_dropped()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
BEGIN
    SELECT status INTO v_status
    FROM registrations
    WHERE registration_id = NEW.registration_id;

    IF v_status = 'Dropped' THEN
        RAISE EXCEPTION 'Registration % is Dropped: a grade cannot be recorded',
                        NEW.registration_id;
    END IF;

    RETURN NEW;   -- allow the change
END;
$$;

DROP TRIGGER IF EXISTS trg_block_grade_on_dropped ON grades;
CREATE TRIGGER trg_block_grade_on_dropped
BEFORE INSERT OR UPDATE OF registration_id ON grades   -- new grade, or grade moved to another registration
FOR EACH ROW
EXECUTE FUNCTION guilherme_university.trg_fn_block_grade_on_dropped();


-- ---------------------------------------------------------------------
-- 2.2  AFTER trigger that keeps an audit trail
-- Business question: Who changed a grade, when, and from what value to what value?
-- The audit table uses an IDENTITY column (PostgreSQL auto-numbering).
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS grade_audit (
    audit_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    grade_id    INT          NOT NULL,
    old_value   NUMERIC(5,2) NOT NULL,
    new_value   NUMERIC(5,2) NOT NULL,
    changed_by  TEXT         NOT NULL DEFAULT current_user,
    changed_at  TIMESTAMP    NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION guilherme_university.trg_fn_audit_grade_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO grade_audit (grade_id, old_value, new_value)
    VALUES (OLD.grade_id, OLD.grade_value, NEW.grade_value);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_grade_change ON grades;
CREATE TRIGGER trg_audit_grade_change
AFTER UPDATE OF grade_value ON grades
FOR EACH ROW
WHEN (OLD.grade_value IS DISTINCT FROM NEW.grade_value)   -- only real changes
EXECUTE FUNCTION guilherme_university.trg_fn_audit_grade_change();


-- ---------------------------------------------------------------------
-- 2.3  AFTER trigger that updates another table
-- Business question: How do we keep the registration status up to date
--                    automatically when a grade is recorded?
-- When a grade is inserted, the registration moves from 'Registered' to 'Completed'.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.trg_fn_complete_registration()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE registrations
    SET status = 'Completed'
    WHERE registration_id = NEW.registration_id
      AND status = 'Registered';
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_complete_registration ON grades;
CREATE TRIGGER trg_complete_registration
AFTER INSERT ON grades
FOR EACH ROW
EXECUTE FUNCTION guilherme_university.trg_fn_complete_registration();



-- =====================================================================
-- Section 2b: CLEAN-UP of old versions
-- Earlier versions of this script created the functions in public.
-- The triggers now use the guilherme_university versions, so the old ones can go.
-- (IF EXISTS: no error when they were never created.)
-- =====================================================================
DROP FUNCTION IF EXISTS public.fn_student_average(INT);
DROP FUNCTION IF EXISTS public.fn_professor_workload(VARCHAR);
DROP FUNCTION IF EXISTS public.fn_is_eligible(INT, INT);
DROP FUNCTION IF EXISTS public.trg_fn_block_grade_on_dropped();
DROP FUNCTION IF EXISTS public.trg_fn_audit_grade_change();
DROP FUNCTION IF EXISTS public.trg_fn_complete_registration();

-- Check: the functions of the university schema
SELECT routine_name, routine_type
FROM information_schema.routines
WHERE routine_schema = 'guilherme_university'
ORDER BY routine_name;



-- =====================================================================
-- Section 3: TRIGGER TESTS
-- Tests 3.2 and 3.3 run inside BEGIN ... ROLLBACK, so the data goes back
-- to how it was. Take the screenshot BEFORE the ROLLBACK runs
-- (select and run the lines up to the last SELECT, then run ROLLBACK).
-- =====================================================================


-- 3.1  Trigger 2.1: MUST FAIL with "Registration ... is Dropped"
-- Tries to add a grade to a Dropped registration that has no grade yet.
-- If no such registration exists, the INSERT adds 0 rows and nothing happens.
INSERT INTO grades (grade_id, grade_value, grade_date, registration_id)
SELECT (SELECT MAX(grade_id) + 1 FROM grades), 65, CURRENT_DATE, r.registration_id
FROM registrations AS r
LEFT JOIN grades AS gr ON r.registration_id = gr.registration_id
WHERE r.status = 'Dropped' AND gr.grade_id IS NULL
LIMIT 1;


-- 3.2  Trigger 2.2: changing a grade creates a row in grade_audit
BEGIN;
UPDATE grades
SET grade_value = CASE WHEN grade_value >= 50 THEN grade_value - 5
                       ELSE grade_value + 5 END
WHERE grade_id = (SELECT MIN(grade_id) FROM grades);
SELECT * FROM grade_audit ORDER BY audit_id DESC;
ROLLBACK;


-- 3.3  Trigger 2.3: inserting a grade marks the registration as Completed
BEGIN;
INSERT INTO grades (grade_id, grade_value, grade_date, registration_id)
SELECT (SELECT MAX(grade_id) + 1 FROM grades), 72, CURRENT_DATE, r.registration_id
FROM registrations AS r
LEFT JOIN grades AS gr ON r.registration_id = gr.registration_id
WHERE r.status = 'Registered' AND gr.grade_id IS NULL
ORDER BY r.registration_id
LIMIT 1;
SELECT r.registration_id, r.status, gr.grade_value
FROM registrations AS r
INNER JOIN grades AS gr ON r.registration_id = gr.registration_id
WHERE gr.grade_id = (SELECT MAX(grade_id) FROM grades);
ROLLBACK;
