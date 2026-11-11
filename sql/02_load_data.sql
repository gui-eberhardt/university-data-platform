-- Load CSV data into university_db
-- Run in pgAdmin's PSQL Tool (or psql) from the project root folder.
-- Tables are loaded in dependency order (parents before children).

\copy departments FROM 'data/departments.csv' WITH (FORMAT csv, HEADER true)
\copy registration_periods FROM 'data/registration_periods.csv' WITH (FORMAT csv, HEADER true)
\copy students FROM 'data/students.csv' WITH (FORMAT csv, HEADER true)
\copy professors FROM 'data/professors.csv' WITH (FORMAT csv, HEADER true)
\copy courses FROM 'data/courses.csv' WITH (FORMAT csv, HEADER true)
\copy course_prerequisites FROM 'data/course_prerequisites.csv' WITH (FORMAT csv, HEADER true)
\copy modules FROM 'data/modules.csv' WITH (FORMAT csv, HEADER true)
\copy class_groups FROM 'data/class_groups.csv' WITH (FORMAT csv, HEADER true)
\copy registrations FROM 'data/registrations.csv' WITH (FORMAT csv, HEADER true)
\copy grades FROM 'data/grades.csv' WITH (FORMAT csv, HEADER true)