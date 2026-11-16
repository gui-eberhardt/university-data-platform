-- =====================================================================
-- University Data Platform: export the data for the Tableau dashboard
-- Tableau Public cannot connect to PostgreSQL, so we export CSV files.
--
-- Run with psql from the PROJECT ROOT (the paths are relative to it):
--   psql -U postgres -d university_db -f tableau/01_export_data.sql
--
-- \copy (SELECT ...) TO 'file' runs the query on the server and writes the
-- result on THIS computer, like \copy FROM in 02_load_data.sql in reverse.
-- Each \copy command must stay on ONE line, so the queries are kept in views.
-- Re-run this script whenever the data changes: the CSVs are generated files.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. One row per registration, with every descriptive field Tableau needs.
-- A wide, flat table ("one big table") is the easiest shape for Tableau:
-- every chart can slice it by department, course, module, semester,
-- professor, status or grade band without joins.
-- Temporary view: it disappears when the session ends.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TEMP VIEW export_registrations AS
SELECT r.registration_id,
       r.registration_date,
       r.status,
       rp.semester,
       rp.start_date                               AS semester_start,
       s.student_id,
       s.first_name || ' ' || s.last_name          AS student_name,
       EXTRACT(YEAR FROM s.enrollment_date)::INT   AS enrollment_year,
       d.department_name                           AS department,
       c.course_code,
       c.title                                     AS course_title,
       m.module_code,
       m.title                                     AS module_title,
       g.group_id,
       p.first_name || ' ' || p.last_name          AS professor,
       gr.grade_value                              AS grade,
       CASE
           WHEN gr.grade_value IS NULL THEN 'No grade yet'
           WHEN gr.grade_value >= 70   THEN 'First'
           WHEN gr.grade_value >= 60   THEN '2:1'
           WHEN gr.grade_value >= 50   THEN '2:2'
           WHEN gr.grade_value >= 40   THEN 'Pass'
           ELSE 'Fail'
       END                                         AS grade_band,
       CASE
           WHEN gr.grade_value IS NULL THEN NULL
           WHEN gr.grade_value >= 40   THEN 'Passed'
           ELSE 'Failed'
       END                                         AS result
FROM registrations AS r
INNER JOIN students             AS s  ON r.student_id    = s.student_id
INNER JOIN class_groups         AS g  ON r.group_id      = g.group_id
INNER JOIN modules              AS m  ON g.module_id     = m.module_id
INNER JOIN courses              AS c  ON m.course_id     = c.course_id
INNER JOIN departments          AS d  ON c.department_id = d.department_id
INNER JOIN professors           AS p  ON g.professor_id  = p.professor_id
INNER JOIN registration_periods AS rp ON g.period_id     = rp.period_id
LEFT  JOIN grades               AS gr ON r.registration_id = gr.registration_id
ORDER BY r.registration_id;

\copy (SELECT * FROM export_registrations) TO 'tableau/data/registrations.csv' WITH (FORMAT csv, HEADER true)


-- ---------------------------------------------------------------------
-- 2. One row per module: the KPIs view created in 06 (vw_module_kpis).
-- ---------------------------------------------------------------------
\copy (SELECT * FROM vw_module_kpis ORDER BY module_code) TO 'tableau/data/module_kpis.csv' WITH (FORMAT csv, HEADER true)


-- ---------------------------------------------------------------------
-- 3. Check: rows exported (expected 175 and 15)
-- ---------------------------------------------------------------------
SELECT 'registrations.csv' AS file, COUNT(*) AS rows FROM export_registrations
UNION ALL
SELECT 'module_kpis.csv', COUNT(*) FROM vw_module_kpis;