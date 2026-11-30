-- =====================================================================
-- Guilherme University Data Platform: advanced queries (read-only, safe to re-run)
-- Section 1: JOINs (three examples are required; five are given)
-- Every ON compares a foreign key with the primary key it references.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1.1  INNER JOIN (4 tables)
-- Business question: How many students does each professor teach this semester?
-- Path: professors -> class_groups -> registrations
--                     class_groups -> registration_periods
-- Before: run  SELECT * FROM registration_periods;  to see the semester names.
-- ---------------------------------------------------------------------
SELECT p.professor_id, p.first_name, p.last_name,
       COUNT(DISTINCT r.student_id) AS total_students
FROM professors AS p
INNER JOIN class_groups         AS g  ON g.professor_id = p.professor_id
INNER JOIN registrations        AS r  ON r.group_id     = g.group_id
INNER JOIN registration_periods AS rp ON rp.period_id   = g.period_id
WHERE rp.semester = '2026-27 Semester 1'
GROUP BY p.professor_id, p.first_name, p.last_name
ORDER BY total_students DESC;


-- ---------------------------------------------------------------------
-- 1.2  INNER JOIN (2 tables)
-- Business question: How many different modules does each professor teach?
-- Path: professors -> class_groups
-- Think: why COUNT(DISTINCT g.module_id) and not COUNT(*)?
--        (a professor can teach several groups of the same module)
-- ---------------------------------------------------------------------
SELECT p.professor_id, p.first_name, p.last_name,
       COUNT(DISTINCT g.module_id) AS total_modules
FROM professors AS p
INNER JOIN class_groups AS g ON p.professor_id = g.professor_id
GROUP BY p.professor_id, p.first_name, p.last_name
ORDER BY total_modules DESC;


-- ---------------------------------------------------------------------
-- 1.3  LEFT JOIN (find what is missing)
-- Business question: Which active registrations still have no grade recorded?
-- Path: registrations -> students, class_groups -> modules
--       registrations -> grades  (LEFT: keep registrations even without a grade)
-- Think: why exclude 'Dropped' registrations?
-- ---------------------------------------------------------------------
SELECT s.student_id, s.first_name, s.last_name, m.module_code, r.status
FROM registrations AS r
INNER JOIN students     AS s  ON r.student_id = s.student_id
INNER JOIN class_groups AS g  ON r.group_id   = g.group_id
INNER JOIN modules      AS m  ON g.module_id  = m.module_id
LEFT  JOIN grades       AS gr ON r.registration_id = gr.registration_id
WHERE gr.grade_id IS NULL
  AND r.status <> 'Dropped'
ORDER BY s.student_id, m.module_code;


-- ---------------------------------------------------------------------
-- 1.4  INNER JOIN (long chain, 5 tables)
-- Business question: Which departments have the highest student demand?
-- Path: departments -> courses -> modules -> class_groups -> registrations
-- ---------------------------------------------------------------------
SELECT d.department_name,
       COUNT(DISTINCT r.student_id) AS total_students
FROM departments AS d
INNER JOIN courses       AS c ON d.department_id = c.department_id
INNER JOIN modules       AS m ON c.course_id     = m.course_id
INNER JOIN class_groups  AS g ON m.module_id     = g.module_id
INNER JOIN registrations AS r ON g.group_id      = r.group_id
GROUP BY d.department_id, d.department_name
ORDER BY total_students DESC;


-- ---------------------------------------------------------------------
-- 1.5  SELF-JOIN (the same table twice, with two aliases)
-- Business question: For each course prerequisite, how many students
--                    have already reached the minimum grade?
-- Assumption: a student meets a prerequisite when they have at least one
--             grade >= min_grade in a module of the prerequisite course.
-- Path: course_prerequisites -> courses AS c   (the course)
--       course_prerequisites -> courses AS pre (the required course)
--       pre -> modules -> class_groups -> registrations -> grades
-- ---------------------------------------------------------------------
SELECT c.course_code, c.title,
       pre.course_code AS prerequisite_code,
       cp.min_grade,
       COUNT(DISTINCT r.student_id) AS eligible_students
FROM course_prerequisites AS cp
INNER JOIN courses       AS c   ON cp.course_id              = c.course_id
INNER JOIN courses       AS pre ON cp.prerequisite_course_id = pre.course_id
INNER JOIN modules       AS m   ON pre.course_id             = m.course_id
INNER JOIN class_groups  AS g   ON m.module_id               = g.module_id
INNER JOIN registrations AS r   ON g.group_id                = r.group_id
INNER JOIN grades        AS gr  ON r.registration_id         = gr.registration_id
WHERE gr.grade_value >= cp.min_grade
GROUP BY c.course_code, c.title, pre.course_code, cp.min_grade
ORDER BY c.course_code;


-- =====================================================================
-- Section 2: SUBQUERIES
-- =====================================================================


-- ---------------------------------------------------------------------
-- 2.1  Subquery in WHERE (scalar subqueries with MAX and MIN)
-- Business question: Which course has the most students, and which has the fewest?
-- The inner query (course_totals) counts students per course; the outer
-- query keeps only the courses whose total equals the maximum or the minimum.
-- LEFT JOINs keep courses with zero students in the count.
-- ---------------------------------------------------------------------
WITH course_totals AS (
    SELECT c.course_id, c.course_code, c.title,
           COUNT(DISTINCT r.student_id) AS total_students
    FROM courses AS c
    LEFT JOIN modules       AS m ON c.course_id = m.course_id
    LEFT JOIN class_groups  AS g ON m.module_id = g.module_id
    LEFT JOIN registrations AS r ON g.group_id  = r.group_id
    GROUP BY c.course_id, c.course_code, c.title
)
SELECT course_code, title, total_students,
       CASE WHEN total_students = (SELECT MAX(total_students) FROM course_totals)
            THEN 'Most students'
            ELSE 'Fewest students'
       END AS position
FROM course_totals
WHERE total_students = (SELECT MAX(total_students) FROM course_totals)
   OR total_students = (SELECT MIN(total_students) FROM course_totals)
ORDER BY total_students DESC;


-- ---------------------------------------------------------------------
-- 2.2  Subquery in HAVING (compare each group with the overall value)
-- Business question: Which students have an average grade above the university average?
-- The subquery runs once and returns a single number: the average of all grades.
-- ---------------------------------------------------------------------
SELECT s.student_id, s.first_name, s.last_name,
       ROUND(AVG(gr.grade_value), 2) AS student_average,
       (SELECT ROUND(AVG(grade_value), 2) FROM grades) AS university_average
FROM students AS s
INNER JOIN registrations AS r  ON s.student_id = r.student_id
INNER JOIN grades        AS gr ON r.registration_id = gr.registration_id
GROUP BY s.student_id, s.first_name, s.last_name
HAVING AVG(gr.grade_value) > (SELECT AVG(grade_value) FROM grades)
ORDER BY student_average DESC;


-- ---------------------------------------------------------------------
-- 2.3  Correlated subquery with NOT EXISTS
-- Business question: Which students are not registered in any group this semester
--                    (possible drop-outs to contact)?
-- The subquery is "correlated": it uses s.student_id from the outer query,
-- so it runs once for each student.
-- ---------------------------------------------------------------------
SELECT s.student_id, s.first_name, s.last_name, s.email
FROM students AS s
WHERE NOT EXISTS (
    SELECT 1
    FROM registrations AS r
    INNER JOIN class_groups         AS g  ON r.group_id  = g.group_id
    INNER JOIN registration_periods AS rp ON g.period_id = rp.period_id
    WHERE r.student_id = s.student_id
      AND rp.semester  = '2026-27 Semester 1'
      AND r.status    <> 'Dropped'
)
ORDER BY s.student_id;



-- =====================================================================
-- Section 3: CASE / PIVOT (three CASE examples, two of them pivots)
-- Grade bands follow the Irish honours scale:
-- 70+ First, 60-69 2:1, 50-59 2:2, 40-49 Pass, below 40 Fail.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 3.1  CASE to classify results
-- Business question: Which modules are performing well and which are at risk?
-- CASE turns a number (the average grade) into a category a manager can read.
-- ---------------------------------------------------------------------
SELECT m.module_code, m.title,
       COUNT(gr.grade_id)             AS total_grades,
       ROUND(AVG(gr.grade_value), 2)  AS average_grade,
       CASE
           WHEN AVG(gr.grade_value) >= 70 THEN 'Excellent'
           WHEN AVG(gr.grade_value) >= 55 THEN 'Good'
           WHEN AVG(gr.grade_value) >= 40 THEN 'Satisfactory'
           ELSE 'At risk'
       END AS performance_band
FROM modules AS m
INNER JOIN class_groups  AS g  ON m.module_id = g.module_id
INNER JOIN registrations AS r  ON g.group_id  = r.group_id
INNER JOIN grades        AS gr ON r.registration_id = gr.registration_id
GROUP BY m.module_id, m.module_code, m.title
ORDER BY average_grade DESC;


-- ---------------------------------------------------------------------
-- 3.2  PIVOT with SUM(CASE ...): rows become columns
-- Business question: For each course, how many registrations are
--                    Registered, Completed and Dropped, and what is the drop rate?
-- Each SUM(CASE ...) creates one column: it adds 1 when the row matches, else 0.
-- ---------------------------------------------------------------------
SELECT c.course_code, c.title,
       SUM(CASE WHEN r.status = 'Registered' THEN 1 ELSE 0 END) AS registered,
       SUM(CASE WHEN r.status = 'Completed'  THEN 1 ELSE 0 END) AS completed,
       SUM(CASE WHEN r.status = 'Dropped'    THEN 1 ELSE 0 END) AS dropped,
       COUNT(*)                                                 AS total,
       ROUND(100.0 * SUM(CASE WHEN r.status = 'Dropped' THEN 1 ELSE 0 END)
             / COUNT(*), 1)                                     AS drop_rate_pct
FROM courses AS c
INNER JOIN modules       AS m ON c.course_id = m.course_id
INNER JOIN class_groups  AS g ON m.module_id = g.module_id
INNER JOIN registrations AS r ON g.group_id  = r.group_id
GROUP BY c.course_id, c.course_code, c.title
ORDER BY drop_rate_pct DESC;


-- ---------------------------------------------------------------------
-- 3.3  CASE inside an aggregate (crosstab of grade bands)
-- Business question: How are grades distributed across the honours bands in each module?
-- Each SUM(CASE ...) counts the grades that fall in one band, turning the
-- bands (rows) into columns. PostgreSQL also offers COUNT(*) FILTER (WHERE ...)
-- for the same result.
-- ---------------------------------------------------------------------
SELECT m.module_code, m.title,
       SUM(CASE WHEN gr.grade_value >= 70                          THEN 1 ELSE 0 END) AS first_class,
       SUM(CASE WHEN gr.grade_value >= 60 AND gr.grade_value < 70  THEN 1 ELSE 0 END) AS upper_second,
       SUM(CASE WHEN gr.grade_value >= 50 AND gr.grade_value < 60  THEN 1 ELSE 0 END) AS lower_second,
       SUM(CASE WHEN gr.grade_value >= 40 AND gr.grade_value < 50  THEN 1 ELSE 0 END) AS pass,
       SUM(CASE WHEN gr.grade_value < 40                           THEN 1 ELSE 0 END) AS fail,
       COUNT(*)                                                                      AS total_grades
FROM modules AS m
INNER JOIN class_groups  AS g  ON m.module_id = g.module_id
INNER JOIN registrations AS r  ON g.group_id  = r.group_id
INNER JOIN grades        AS gr ON r.registration_id = gr.registration_id
GROUP BY m.module_id, m.module_code, m.title
ORDER BY m.module_code;



-- =====================================================================
-- Section 4: RECURSIVE QUERIES (WITH RECURSIVE)
-- A recursive CTE has two parts joined by UNION ALL:
--   1. the anchor: the starting rows (direct prerequisites)
--   2. the recursive part: joins the CTE to itself to go one level deeper,
--      repeating until no new rows are found.
-- "level < 10" is a safety stop in case the data ever contains a cycle.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 4.1  Full prerequisite chain
-- Business question: What is the complete chain of prerequisites for each course,
--                    including indirect ones?
-- ---------------------------------------------------------------------
WITH RECURSIVE prereq_chain AS (
    -- Anchor: direct prerequisites (level 1)
    SELECT cp.course_id,
           cp.prerequisite_course_id,
           1 AS level,
           CAST(c.course_code || ' <- ' || pre.course_code AS VARCHAR(500)) AS path
    FROM course_prerequisites AS cp
    INNER JOIN courses AS c   ON cp.course_id = c.course_id
    INNER JOIN courses AS pre ON cp.prerequisite_course_id = pre.course_id

    UNION ALL

    -- Recursive part: the prerequisite of the prerequisite
    SELECT pc.course_id,
           cp.prerequisite_course_id,
           pc.level + 1,
           CAST(pc.path || ' <- ' || pre.course_code AS VARCHAR(500))
    FROM prereq_chain AS pc
    INNER JOIN course_prerequisites AS cp  ON cp.course_id = pc.prerequisite_course_id
    INNER JOIN courses              AS pre ON cp.prerequisite_course_id = pre.course_id
    WHERE pc.level < 10
)
SELECT c.course_code, c.title,
       pre.course_code AS requires_code,
       pre.title       AS requires_title,
       pc.level,
       pc.path
FROM prereq_chain AS pc
INNER JOIN courses AS c   ON pc.course_id = c.course_id
INNER JOIN courses AS pre ON pc.prerequisite_course_id = pre.course_id
ORDER BY c.course_code, pc.level;


-- ---------------------------------------------------------------------
-- 4.2  Recursive + aggregation
-- Business question: How many credits must a student complete before
--                    starting each course (direct and indirect prerequisites)?
-- DISTINCT avoids counting the same prerequisite twice when two paths lead to it.
-- ---------------------------------------------------------------------
WITH RECURSIVE prereq_chain AS (
    SELECT course_id, prerequisite_course_id, 1 AS level
    FROM course_prerequisites

    UNION ALL

    SELECT pc.course_id, cp.prerequisite_course_id, pc.level + 1
    FROM prereq_chain AS pc
    INNER JOIN course_prerequisites AS cp ON cp.course_id = pc.prerequisite_course_id
    WHERE pc.level < 10
),
distinct_prereqs AS (
    SELECT DISTINCT course_id, prerequisite_course_id
    FROM prereq_chain
)
SELECT c.course_code, c.title,
       COUNT(dp.prerequisite_course_id) AS total_prerequisites,
       SUM(pre.credits)                 AS credits_required_before
FROM distinct_prereqs AS dp
INNER JOIN courses AS c   ON dp.course_id = c.course_id
INNER JOIN courses AS pre ON dp.prerequisite_course_id = pre.course_id
GROUP BY c.course_id, c.course_code, c.title
ORDER BY credits_required_before DESC;


-- ---------------------------------------------------------------------
-- 4.3  Recursive in the opposite direction (impact analysis)
-- Business question: Which courses are the most critical, that is, if a student
--                    fails them, how many later courses are blocked?
-- Here the chain goes "forward": from a course to the courses that depend on it.
-- ---------------------------------------------------------------------
WITH RECURSIVE dependents AS (
    -- Anchor: courses that directly require a given course
    SELECT prerequisite_course_id AS root_course_id,
           course_id              AS blocked_course_id,
           1 AS level
    FROM course_prerequisites

    UNION ALL

    -- Recursive part: courses that require the blocked course, and so on
    SELECT d.root_course_id, cp.course_id, d.level + 1
    FROM dependents AS d
    INNER JOIN course_prerequisites AS cp ON cp.prerequisite_course_id = d.blocked_course_id
    WHERE d.level < 10
)
SELECT c.course_code, c.title,
       COUNT(DISTINCT d.blocked_course_id) AS courses_blocked_if_failed,
       MAX(d.level)                        AS longest_chain
FROM dependents AS d
INNER JOIN courses AS c ON d.root_course_id = c.course_id
GROUP BY c.course_id, c.course_code, c.title
ORDER BY courses_blocked_if_failed DESC;
