-- =====================================================================
-- Guilherme University Data Platform: security (roles) and performance (index + EXPLAIN)
-- Run AFTER 01, 02, 05 and 06 (the roles use the views from 06).
-- Run in the pgAdmin Query Tool. Run the tests (1.3 and section 2) one
-- statement at a time.
-- =====================================================================


-- =====================================================================
-- Section 1: ROLES AND PRIVILEGES
-- Principle of least privilege: each role gets only what its job needs.
--
-- These are GROUP roles (NOLOGIN): nobody logs in as them directly.
-- Real users would be created with LOGIN and added to a group, e.g.:
--   CREATE ROLE mary LOGIN PASSWORD '...' IN ROLE academic_staff;
-- Passwords are never stored in a script that goes to Git.
--
-- Roles belong to the whole PostgreSQL server, not to one database, so
-- each CREATE ROLE is wrapped in a block that skips it if it already exists.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1.1  Create the five roles
-- ---------------------------------------------------------------------

-- Registry office: manages all academic records
DO $$ BEGIN
    CREATE ROLE registrar_admin NOLOGIN;
EXCEPTION WHEN duplicate_object THEN RAISE NOTICE 'Role registrar_admin already exists';
END $$;

-- Professors: read teaching data, record and correct grades
DO $$ BEGIN
    CREATE ROLE academic_staff NOLOGIN;
EXCEPTION WHEN duplicate_object THEN RAISE NOTICE 'Role academic_staff already exists';
END $$;

-- Student advisors: see transcripts and a masked student directory only
DO $$ BEGIN
    CREATE ROLE student_advisor NOLOGIN;
EXCEPTION WHEN duplicate_object THEN RAISE NOTICE 'Role student_advisor already exists';
END $$;

-- Data analysts: aggregated KPIs and catalogue tables, no personal data
DO $$ BEGIN
    CREATE ROLE data_analyst NOLOGIN;
EXCEPTION WHEN duplicate_object THEN RAISE NOTICE 'Role data_analyst already exists';
END $$;

-- Auditors: read-only access to grades and the grade change history
DO $$ BEGIN
    CREATE ROLE auditor NOLOGIN;
EXCEPTION WHEN duplicate_object THEN RAISE NOTICE 'Role auditor already exists';
END $$;


-- ---------------------------------------------------------------------
-- 1.2  Grant privileges
-- Start from zero (REVOKE), then grant only what each role needs.
-- ---------------------------------------------------------------------
REVOKE ALL ON ALL TABLES IN SCHEMA public
    FROM registrar_admin, academic_staff, student_advisor, data_analyst, auditor;

GRANT USAGE ON SCHEMA public, guilherme_university
    TO registrar_admin, academic_staff, student_advisor, data_analyst, auditor;

-- Registrar admin: read and change data in every table and view (no DDL)
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO registrar_admin;

-- Academic staff: read teaching data, record and correct grades
GRANT SELECT ON courses, modules, class_groups, registration_periods,
                registrations, vw_student_transcript
    TO academic_staff;
GRANT SELECT, INSERT, UPDATE ON grades TO academic_staff;
-- Needed by the triggers from 05, which run with the privileges of the user:
GRANT INSERT ON grade_audit TO academic_staff;              -- audit trigger 2.2
GRANT UPDATE (status) ON registrations TO academic_staff;   -- trigger 2.3 (one column only)

-- Student advisor: views only, never the base tables
GRANT SELECT ON vw_student_transcript, vw_student_directory TO student_advisor;

-- Data analyst: aggregated KPIs and non-personal catalogue tables
GRANT SELECT ON vw_module_kpis, departments, courses, modules TO data_analyst;

-- Auditor: read-only, grades and their change history
GRANT SELECT ON grades, grade_audit TO auditor;


-- ---------------------------------------------------------------------
-- 1.3  Test the privileges
-- SET ROLE makes the session act as that role. ALWAYS finish with RESET ROLE.
-- If a test fails, run RESET ROLE before anything else.
-- ---------------------------------------------------------------------

-- Test A: data_analyst can read the KPIs view ...
SET ROLE data_analyst;
SELECT * FROM vw_module_kpis LIMIT 5;
-- ... but MUST FAIL on personal data: "permission denied for table students"
SELECT * FROM students LIMIT 5;
RESET ROLE;

-- Test B: student_advisor sees masked emails through the view ...
SET ROLE student_advisor;
SELECT * FROM vw_student_directory LIMIT 5;
-- ... but MUST FAIL on the table with the real emails
SELECT email FROM students LIMIT 5;
RESET ROLE;

-- Test C: academic_staff can correct a grade, and the audit trigger records it.
-- SET LOCAL ROLE only lasts until the end of the transaction.
BEGIN;
SET LOCAL ROLE academic_staff;
UPDATE grades SET grade_value = grade_value + 1
WHERE grade_id = (SELECT MIN(grade_id) FROM grades WHERE grade_value < 100);
-- MUST FAIL: academic staff cannot delete grades
DELETE FROM grades WHERE grade_id = 1;
ROLLBACK;

-- Check: summary of who can do what on each table/view
SELECT grantee, table_name,
       STRING_AGG(privilege_type, ', ' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE grantee IN ('registrar_admin', 'academic_staff', 'student_advisor',
                  'data_analyst', 'auditor')
GROUP BY grantee, table_name
ORDER BY grantee, table_name;



-- =====================================================================
-- Section 2: INDEX AND EXPLAIN
-- Business question: How can we quickly find failing grades (below 40)
--                    to trigger academic support, as the data grows?
--
-- EXPLAIN shows the plan PostgreSQL chooses; EXPLAIN ANALYZE also runs
-- the query and shows the real time.
--   Seq Scan   = reads the whole table, row by row
--   Index Scan / Bitmap Index Scan = uses the index to jump to the matching rows
-- =====================================================================


-- ---------------------------------------------------------------------
-- 2.1  On the real table (small)
-- ---------------------------------------------------------------------

-- Before the index: expect "Seq Scan on grades"
EXPLAIN ANALYZE
SELECT grade_id, registration_id, grade_value
FROM grades
WHERE grade_value < 40;

-- Create the index and refresh the table statistics
CREATE INDEX IF NOT EXISTS idx_grades_value ON grades (grade_value);
ANALYZE grades;

-- After the index: probably STILL "Seq Scan".
-- With only ~100 rows the whole table fits in one data page, so reading it
-- is cheaper than reading the index first. The planner chooses by cost.
EXPLAIN ANALYZE
SELECT grade_id, registration_id, grade_value
FROM grades
WHERE grade_value < 40;


-- ---------------------------------------------------------------------
-- 2.2  The same query at scale (200,000 rows in a temporary table)
-- Shows the real benefit of the index. A TEMP table disappears when the
-- session ends, so the university data is not touched.
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS grades_big;
CREATE TEMP TABLE grades_big AS
SELECT n                                    AS grade_id,
       n                                    AS registration_id,
       ROUND((random() * 100)::NUMERIC, 2)  AS grade_value
FROM generate_series(1, 200000) AS n;
ANALYZE grades_big;

-- Before the index: "Seq Scan" reads all 200,000 rows. Note the Execution Time.
EXPLAIN ANALYZE
SELECT grade_id, registration_id, grade_value
FROM grades_big
WHERE grade_value < 1;

CREATE INDEX idx_grades_big_value ON grades_big (grade_value);
ANALYZE grades_big;

-- After the index: "Bitmap Index Scan" or "Index Scan" on idx_grades_big_value,
-- reading only the ~1% of matching rows. Compare the Execution Time.
EXPLAIN ANALYZE
SELECT grade_id, registration_id, grade_value
FROM grades_big
WHERE grade_value < 1;

DROP TABLE grades_big;
