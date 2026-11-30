-- =====================================================================
-- Guilherme University Data Platform: data quality
-- Run AFTER 01 to 07. Section 1 only reads; section 2 runs inside a
-- transaction that ends with ROLLBACK, so the database is not changed.
-- Run section 2 one statement at a time in the pgAdmin Query Tool.
-- =====================================================================


-- =====================================================================
-- Section 1: QUALITY CHECKS
-- Business question: Can the university trust its data before it is used
--                    for reports and decisions?
-- Each check counts the rows that break a business rule the constraints
-- cannot enforce on their own. 0 failing rows = check passed.
-- =====================================================================
SELECT 'Duplicate student emails (ignoring case and spaces)' AS check_name,
       COUNT(*) AS failing_rows
FROM (SELECT LOWER(TRIM(email))
      FROM students
      GROUP BY LOWER(TRIM(email))
      HAVING COUNT(*) > 1) AS duplicates

UNION ALL
SELECT 'Emails not in standard form (spaces, capitals, no @)',
       COUNT(*)
FROM students
WHERE email <> LOWER(TRIM(email)) OR email NOT LIKE '%_@_%._%'

UNION ALL
SELECT 'Completed registrations without a grade',
       COUNT(*)
FROM registrations AS r
LEFT JOIN grades AS gr ON r.registration_id = gr.registration_id
WHERE r.status = 'Completed' AND gr.grade_id IS NULL

UNION ALL
SELECT 'Grades recorded on registrations that are not Completed',
       COUNT(*)
FROM grades AS gr
INNER JOIN registrations AS r ON gr.registration_id = r.registration_id
WHERE r.status <> 'Completed'

UNION ALL
SELECT 'Grades dated before their semester started',
       COUNT(*)
FROM grades AS gr
INNER JOIN registrations        AS r  ON gr.registration_id = r.registration_id
INNER JOIN class_groups         AS g  ON r.group_id  = g.group_id
INNER JOIN registration_periods AS rp ON g.period_id = rp.period_id
WHERE gr.grade_date < rp.start_date

UNION ALL
SELECT 'Students enrolled after registering for a module',
       COUNT(*)
FROM registrations AS r
INNER JOIN students AS s ON r.student_id = s.student_id
WHERE r.registration_date < s.enrollment_date

UNION ALL
SELECT 'Students with no registration at all (to follow up)',
       COUNT(*)
FROM students AS s
WHERE NOT EXISTS (SELECT 1 FROM registrations AS r WHERE r.student_id = s.student_id);



-- =====================================================================
-- Section 2: CLEANING STEP, with before and after counts
-- Business question: New applicants arrive from an online form with messy
--                    data. How do we clean them before loading them?
-- Steps: load the raw rows into a staging table -> count -> clean
-- (trim spaces, fix capitals, drop invalid rows, remove duplicates and
-- people who are already students) -> count again -> load.
-- =====================================================================

BEGIN;

-- 2.1  Staging table with the raw rows exactly as they arrived
CREATE TEMP TABLE staging_students (
    first_name      TEXT,
    last_name       TEXT,
    email           TEXT,
    enrollment_date TEXT
) ON COMMIT DROP;

INSERT INTO staging_students VALUES
    ('  aoife ', 'RYAN',   ' Aoife.Ryan@Student.Example.ie ', '2026-09-01'),  -- spaces, capitals
    ('Aoife',    'Ryan',   'aoife.ryan@student.example.ie',   '2026-09-01'),  -- duplicate of the row above
    ('Liam',     'Murphy', 'liam.murphy@student.example.ie',  '2026-09-01'),  -- already a student
    ('',         'Nobody', 'no-email',                        '2026-09-01'),  -- no name, invalid email
    ('sara',     'lopes',  'sara.lopes@student.example.ie',   '2026-09-02'),  -- capitals only
    ('Tom',      'Hayes',  NULL,                              '2026-09-02');  -- missing email

-- 2.2  BEFORE: how many rows arrived and how many are usable as they are
SELECT COUNT(*)                                       AS rows_received,
       COUNT(*) FILTER (WHERE email IS NULL
                           OR email NOT LIKE '%_@_%._%'
                           OR TRIM(first_name) = '')  AS invalid_rows,
       COUNT(*) - COUNT(DISTINCT LOWER(TRIM(email)))  AS duplicate_or_missing_emails
FROM staging_students;

-- 2.3  CLEAN: standardise, drop invalid rows, keep one row per email,
--      and leave out people who are already students
CREATE TEMP TABLE clean_students ON COMMIT DROP AS
SELECT DISTINCT ON (LOWER(TRIM(st.email)))
       INITCAP(TRIM(st.first_name))  AS first_name,
       INITCAP(TRIM(st.last_name))   AS last_name,
       LOWER(TRIM(st.email))         AS email,
       st.enrollment_date::DATE      AS enrollment_date
FROM staging_students AS st
WHERE st.email IS NOT NULL
  AND TRIM(st.email) LIKE '%_@_%._%'
  AND TRIM(st.first_name) <> ''
  AND NOT EXISTS (SELECT 1 FROM students AS s
                  WHERE s.email = LOWER(TRIM(st.email)))
ORDER BY LOWER(TRIM(st.email));

-- 2.4  AFTER: rows left after cleaning (expected 2: Aoife Ryan and Sara Lopes)
SELECT * FROM clean_students;
SELECT (SELECT COUNT(*) FROM staging_students) AS rows_before_cleaning,
       (SELECT COUNT(*) FROM clean_students)   AS rows_after_cleaning;

-- 2.5  LOAD the clean rows and show the students count before and after
SELECT COUNT(*) AS students_before_load FROM students;

INSERT INTO students (student_id, first_name, last_name, email, enrollment_date)
SELECT (SELECT MAX(student_id) FROM students) + ROW_NUMBER() OVER (ORDER BY email),
       first_name, last_name, email, enrollment_date
FROM clean_students;

SELECT COUNT(*) AS students_after_load FROM students;   -- expected 42

-- 2.6  Undo the load so the database stays exactly as built from the CSVs.
--      In real use this would be COMMIT.
ROLLBACK;
