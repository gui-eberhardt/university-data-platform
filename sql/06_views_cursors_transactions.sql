-- =====================================================================
-- Guilherme University Data Platform: views, cursors and transactions
-- Run AFTER 01, 02 and 05 (section 2 uses guilherme_university.fn_student_average from 05).
--
-- IMPORTANT: run sections 2.1 and 3 in the pgAdmin Query Tool, step by step.
-- A transaction (and a SQL cursor) lives inside ONE session: BEGIN, the
-- statements and COMMIT/ROLLBACK must all run on the same connection.
-- =====================================================================


-- =====================================================================
-- Section 1: VIEWS
-- A view is a saved query with a name. It stores no data: every time you
-- SELECT from it, PostgreSQL runs the query underneath.
-- Uses: hide complexity, give a stable interface to reports/Tableau,
-- and restrict what users can see (security).
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1.1  Simplify a complex join
-- Business question: What is the full academic record (transcript) of each student?
-- Joins 7 tables once, so advisors can query it like a single table.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_student_transcript AS
SELECT s.student_id,
       s.first_name || ' ' || s.last_name AS student_name,
       c.course_code,
       m.module_code,
       m.title        AS module_title,
       rp.semester,
       r.status       AS registration_status,
       gr.grade_value,
       CASE
           WHEN gr.grade_value IS NULL THEN 'No grade yet'
           WHEN gr.grade_value >= 70   THEN 'First'
           WHEN gr.grade_value >= 60   THEN '2:1'
           WHEN gr.grade_value >= 50   THEN '2:2'
           WHEN gr.grade_value >= 40   THEN 'Pass'
           ELSE 'Fail'
       END            AS grade_band
FROM registrations AS r
INNER JOIN students             AS s  ON r.student_id = s.student_id
INNER JOIN class_groups         AS g  ON r.group_id   = g.group_id
INNER JOIN modules              AS m  ON g.module_id  = m.module_id
INNER JOIN courses              AS c  ON m.course_id  = c.course_id
INNER JOIN registration_periods AS rp ON g.period_id  = rp.period_id
LEFT  JOIN grades               AS gr ON r.registration_id = gr.registration_id;

-- Usage: the transcript of student 1, as simple as a one-table query
SELECT * FROM vw_student_transcript
WHERE student_id = 1
ORDER BY semester, module_code;


-- ---------------------------------------------------------------------
-- 1.2  Aggregated KPIs (ready for Tableau)
-- Business question: What are the key performance indicators of each module?
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_module_kpis AS
SELECT m.module_id,
       m.module_code,
       m.title                                              AS module_title,
       c.course_code,
       d.department_name,
       COUNT(r.registration_id)                             AS total_registrations,
       COUNT(*) FILTER (WHERE r.status = 'Dropped')         AS total_dropped,
       COUNT(gr.grade_id)                                   AS total_grades,
       ROUND(AVG(gr.grade_value), 2)                        AS average_grade,
       ROUND(100.0 * COUNT(*) FILTER (WHERE gr.grade_value >= 40)
             / NULLIF(COUNT(gr.grade_id), 0), 1)            AS pass_rate_pct
FROM modules AS m
INNER JOIN courses       AS c  ON m.course_id     = c.course_id
INNER JOIN departments   AS d  ON c.department_id = d.department_id
LEFT  JOIN class_groups  AS g  ON m.module_id     = g.module_id
LEFT  JOIN registrations AS r  ON g.group_id      = r.group_id
LEFT  JOIN grades        AS gr ON r.registration_id = gr.registration_id
GROUP BY m.module_id, m.module_code, m.title, c.course_code, d.department_name;

-- Usage: modules with the lowest pass rate first
SELECT * FROM vw_module_kpis
ORDER BY pass_rate_pct ASC NULLS LAST;


-- ---------------------------------------------------------------------
-- 1.3  Security view (data masking)
-- Business question: How can staff see the student directory without
--                    exposing full personal email addresses?
-- In 07_security_indexes.sql, some roles will get access to this view only,
-- not to the students table.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_student_directory AS
SELECT student_id,
       first_name,
       LEFT(last_name, 1) || '.'                                   AS last_initial,
       LEFT(email, 2) || '***@' || SPLIT_PART(email, '@', 2)       AS masked_email,
       EXTRACT(YEAR FROM enrollment_date)::INT                     AS enrollment_year
FROM students;

-- Usage:
SELECT * FROM vw_student_directory ORDER BY student_id LIMIT 10;



-- ---------------------------------------------------------------------
-- 1.4  MATERIALIZED VIEW (stored result, refreshed on demand)
-- Business question: How does each department perform overall
--                    (students, registrations, average grade, pass rate)?
-- Unlike a normal view, a materialized view STORES its result like a table:
-- reading it is fast, but it does not change until REFRESH is run
-- (for example every night after the grades are loaded).
-- DROP ... IF EXISTS keeps the script safe to re-run.
-- ---------------------------------------------------------------------
DROP MATERIALIZED VIEW IF EXISTS mv_department_summary;
CREATE MATERIALIZED VIEW mv_department_summary AS
SELECT d.department_name,
       COUNT(DISTINCT c.course_id)                         AS courses,
       COUNT(DISTINCT r.student_id)                        AS students,
       COUNT(r.registration_id)                            AS registrations,
       COUNT(gr.grade_id)                                  AS grades,
       ROUND(AVG(gr.grade_value), 2)                       AS average_grade,
       ROUND(100.0 * COUNT(*) FILTER (WHERE gr.grade_value >= 40)
             / NULLIF(COUNT(gr.grade_id), 0), 1)           AS pass_rate_pct
FROM departments AS d
LEFT JOIN courses       AS c  ON d.department_id = c.department_id
LEFT JOIN modules       AS m  ON c.course_id     = m.course_id
LEFT JOIN class_groups  AS g  ON m.module_id     = g.module_id
LEFT JOIN registrations AS r  ON g.group_id      = r.group_id
LEFT JOIN grades        AS gr ON r.registration_id = gr.registration_id
GROUP BY d.department_id, d.department_name;

-- Usage: a query that reads the stored result
SELECT department_name, students, average_grade, pass_rate_pct
FROM mv_department_summary
ORDER BY pass_rate_pct DESC NULLS LAST;

-- After new grades arrive, the stored result is updated with:
REFRESH MATERIALIZED VIEW mv_department_summary;



-- =====================================================================
-- Section 2: CURSORS
-- A cursor walks through a result set row by row (or in batches), instead
-- of returning everything at once. Useful for large results and for
-- row-by-row processing.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 2.1  SQL cursor: read results in batches
-- Business question: How can advisors work through the list of at-risk
--                    students five at a time?
-- A SQL cursor only exists inside a transaction: run from BEGIN to COMMIT,
-- one statement at a time, in the pgAdmin Query Tool.
-- ---------------------------------------------------------------------
BEGIN;

DECLARE cur_at_risk CURSOR FOR
    SELECT s.student_id,
           s.first_name || ' ' || s.last_name AS student_name,
           guilherme_university.fn_student_average(s.student_id) AS average_grade
    FROM students AS s
    WHERE guilherme_university.fn_student_average(s.student_id) < 50
    ORDER BY average_grade;

FETCH 5 FROM cur_at_risk;      -- first batch: the 5 lowest averages
FETCH 5 FROM cur_at_risk;      -- next batch
CLOSE cur_at_risk;

COMMIT;


-- ---------------------------------------------------------------------
-- 2.2  EXPLICIT cursor in PL/pgSQL: row-by-row processing with business rules
-- Business question: Which students should receive an academic warning
--                    letter, and how serious should it be?
-- Rule: 1 failed module (grade below 40) = First warning, 2 or more = Final warning.
-- Explicit cursor steps: DECLARE -> OPEN -> FETCH in a LOOP -> CLOSE.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.fn_academic_warnings()
RETURNS TABLE (
    student_id     INT,
    student_name   TEXT,
    failed_modules INT,
    warning_level  TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    cur_students CURSOR FOR
        SELECT s.student_id, s.first_name || ' ' || s.last_name AS full_name
        FROM students AS s
        ORDER BY s.student_id;
    v_student  RECORD;
    v_failed   INT;
BEGIN
    OPEN cur_students;

    LOOP
        FETCH cur_students INTO v_student;
        EXIT WHEN NOT FOUND;               -- stop when there are no more rows

        -- Count this student's failed grades (below 40)
        SELECT COUNT(*) INTO v_failed
        FROM registrations AS r
        INNER JOIN grades AS gr ON r.registration_id = gr.registration_id
        WHERE r.student_id = v_student.student_id
          AND gr.grade_value < 40;

        IF v_failed >= 1 THEN
            student_id     := v_student.student_id;
            student_name   := v_student.full_name;
            failed_modules := v_failed;
            warning_level  := CASE WHEN v_failed >= 2 THEN 'Final warning'
                                   ELSE 'First warning' END;
            RETURN NEXT;                   -- add this row to the result
        END IF;
    END LOOP;

    CLOSE cur_students;
END;
$$;

-- Usage:
SELECT * FROM guilherme_university.fn_academic_warnings();


-- ---------------------------------------------------------------------
-- 2.3  IMPLICIT cursor: FOR ... IN SELECT ... LOOP
-- Business question: Which courses have low demand this semester and need
--                    a marketing push (fewer than 10 active registrations)?
-- Here PostgreSQL opens, fetches and closes the cursor automatically:
-- no DECLARE, OPEN, FETCH or CLOSE. Compare with the explicit cursor in 2.2.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guilherme_university.fn_course_demand_report(p_semester VARCHAR)
RETURNS TABLE (
    course_code          VARCHAR,
    course_title         VARCHAR,
    active_registrations INT,
    demand_flag          TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_course RECORD;
BEGIN
    FOR v_course IN                         -- implicit cursor over the courses
        SELECT c.course_id, c.course_code, c.title
        FROM courses AS c
        ORDER BY c.course_code
    LOOP
        SELECT COUNT(*) INTO active_registrations
        FROM registrations AS r
        INNER JOIN class_groups         AS g  ON r.group_id  = g.group_id
        INNER JOIN modules              AS m  ON g.module_id = m.module_id
        INNER JOIN registration_periods AS rp ON g.period_id = rp.period_id
        WHERE m.course_id = v_course.course_id
          AND rp.semester = p_semester
          AND r.status   <> 'Dropped';

        course_code  := v_course.course_code;
        course_title := v_course.title;
        demand_flag  := CASE WHEN active_registrations < 10 THEN 'Low demand'
                             ELSE 'OK' END;
        RETURN NEXT;
    END LOOP;
END;
$$;

-- Usage:
SELECT * FROM guilherme_university.fn_course_demand_report('2026-27 Semester 1');

-- Clean-up: earlier versions created fn_academic_warnings in public
DROP FUNCTION IF EXISTS public.fn_academic_warnings();



-- =====================================================================
-- Section 3: TRANSACTION (with a SAVEPOINT)
-- Business question: How do we move a student to another group of the same
--                    module safely, so that the student is never left
--                    in both groups or in none?
-- ACID: the two changes (drop the old registration, create the new one)
-- happen together or not at all (Atomicity).
-- Run ONE STATEMENT AT A TIME in the pgAdmin Query Tool.
-- The script ends with ROLLBACK so the data stays as loaded from the CSVs;
-- replace it with COMMIT to make the transfer permanent.
-- =====================================================================

BEGIN;

-- Step 1: choose a transfer: a 'Registered' student without a grade, and another
-- group of the same module in the same period where they are not registered yet.
CREATE TEMP TABLE transfer_plan ON COMMIT DROP AS
SELECT r.registration_id,
       r.student_id,
       r.group_id  AS old_group_id,
       g2.group_id AS new_group_id
FROM registrations AS r
INNER JOIN class_groups AS g1 ON r.group_id = g1.group_id
INNER JOIN class_groups AS g2 ON g2.module_id = g1.module_id
                             AND g2.period_id = g1.period_id
                             AND g2.group_id <> g1.group_id
WHERE r.status = 'Registered'
  AND NOT EXISTS (SELECT 1 FROM grades AS gr
                  WHERE gr.registration_id = r.registration_id)
  AND NOT EXISTS (SELECT 1 FROM registrations AS x
                  WHERE x.student_id = r.student_id
                    AND x.group_id   = g2.group_id)
ORDER BY r.registration_id
LIMIT 1;

SELECT * FROM transfer_plan;   -- if this returns 0 rows, no transfer is possible

-- Step 2: drop the old registration
UPDATE registrations
SET status = 'Dropped'
WHERE registration_id = (SELECT registration_id FROM transfer_plan);

-- Step 3: create the new registration
INSERT INTO registrations (registration_id, registration_date, status, student_id, group_id)
SELECT (SELECT MAX(registration_id) + 1 FROM registrations),
       CURRENT_DATE, 'Registered', student_id, new_group_id
FROM transfer_plan;

-- Step 4: mark a safe point
SAVEPOINT after_transfer;

-- Step 5: a mistake: register the same student in the same group again.
-- EXPECTED TO FAIL: violates unique constraint "uq_registrations_student_group".
-- After an error, the whole transaction is blocked until we roll back.
INSERT INTO registrations (registration_id, registration_date, status, student_id, group_id)
SELECT (SELECT MAX(registration_id) + 1 FROM registrations),
       CURRENT_DATE, 'Registered', student_id, new_group_id
FROM transfer_plan;

-- Step 6: undo only the mistake; steps 2 and 3 are kept
ROLLBACK TO SAVEPOINT after_transfer;

-- Step 7: check: the old registration is Dropped and the new one is Registered
SELECT r.registration_id, r.student_id, r.group_id, r.status
FROM registrations AS r
INNER JOIN transfer_plan AS t ON r.student_id = t.student_id
WHERE r.group_id IN (t.old_group_id, t.new_group_id)
ORDER BY r.registration_id;

-- Step 8: end the transaction (COMMIT to keep, ROLLBACK to undo everything)
ROLLBACK;
