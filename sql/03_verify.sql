-- =====================================================================
-- University Data Platform: verification queries
-- Run in the Query Tool AFTER 01_schema.sql and 02_load_data.sql.
-- Sections 1 to 3 must run without errors.
-- Section 4 contains statements that are EXPECTED TO FAIL:
-- run them one at a time (select the statement and press F5).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Structure: list all tables in the public schema
-- ---------------------------------------------------------------------
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
ORDER BY table_name;

-- ---------------------------------------------------------------------
-- 2. Data: row counts for every table
-- Expected: departments 3, registration_periods 3, students 40,
-- professors 8, courses 5, course_prerequisites 3, modules 15,
-- class_groups 33, registrations 175, grades 96
-- ---------------------------------------------------------------------
SELECT 'departments' AS table_name, COUNT(*) AS total_rows FROM departments
UNION ALL SELECT 'registration_periods', COUNT(*) FROM registration_periods
UNION ALL SELECT 'students',             COUNT(*) FROM students
UNION ALL SELECT 'professors',           COUNT(*) FROM professors
UNION ALL SELECT 'courses',              COUNT(*) FROM courses
UNION ALL SELECT 'course_prerequisites', COUNT(*) FROM course_prerequisites
UNION ALL SELECT 'modules',              COUNT(*) FROM modules
UNION ALL SELECT 'class_groups',         COUNT(*) FROM class_groups
UNION ALL SELECT 'registrations',        COUNT(*) FROM registrations
UNION ALL SELECT 'grades',               COUNT(*) FROM grades;

-- ---------------------------------------------------------------------
-- 3. Relationships
-- ---------------------------------------------------------------------

-- 3.1  One-to-many: each professor with their department
SELECT p.first_name, p.last_name, d.department_name
FROM professors AS p
INNER JOIN departments AS d ON p.department_id = d.department_id
ORDER BY p.professor_id;

-- 3.2  Through the junction table: groups and modules of student 1
SELECT s.first_name, s.last_name, g.group_id, m.module_code,
       m.title, g.schedule, r.status
FROM registrations AS r
INNER JOIN students     AS s ON r.student_id = s.student_id
INNER JOIN class_groups AS g ON r.group_id   = g.group_id
INNER JOIN modules      AS m ON g.module_id  = m.module_id
WHERE s.student_id = 1
ORDER BY g.group_id;

-- 3.3  Self-referencing: each course with the course it requires
SELECT c.course_code, c.title,
       pre.course_code AS requires_code, pre.title AS requires_title,
       cp.min_grade
FROM course_prerequisites AS cp
INNER JOIN courses AS c   ON cp.course_id = c.course_id
INNER JOIN courses AS pre ON cp.prerequisite_course_id = pre.course_id
ORDER BY c.course_code;

-- ---------------------------------------------------------------------
-- 4. Constraint tests: EACH STATEMENT BELOW MUST FAIL
-- If any of them succeeds, the constraint is missing.
-- ---------------------------------------------------------------------

-- 4.1  FOREIGN KEY: registration for a student that does not exist (99)
-- Expected error: violates foreign key constraint "fk_registrations_student"
INSERT INTO registrations
    (registration_id, registration_date, status, student_id, group_id)
VALUES (176, '2026-09-01', 'Registered', 99, 1);

-- 4.2  CHECK: status outside the allowed list
-- Expected error: violates check constraint "ck_registrations_status"
INSERT INTO registrations
    (registration_id, registration_date, status, student_id, group_id)
VALUES (177, '2026-09-01', 'Pending', 1, 1);

-- 4.3  CHECK: a course cannot be a prerequisite of itself
-- Expected error: violates check constraint "ck_prereq_not_self"
INSERT INTO course_prerequisites (course_id, prerequisite_course_id, min_grade)
VALUES (1, 1, 40);