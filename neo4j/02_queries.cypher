// =====================================================================
// Guilherme University Data Platform: Neo4j, part 2 - CREATE, MATCH, SET, paths, DELETE
// Run AFTER 01_load_graph.cypher. Run ONE QUERY AT A TIME and look at the result
// (table and graph view). To start again from the original data, run
// 01_load_graph.cypher again.
//
// Cypher in one line: you DRAW the pattern you are looking for.
//   (s:Student)                 a node with the label Student, called s
//   -[:REGISTERED_IN]->         a relationship of that type, with its direction
//   {student_id: 18}            a property filter (like WHERE student_id = 18)
// =====================================================================


// =====================================================================
// Section 1: CREATE
// =====================================================================

// 1.1  Business question: The School of Computing launches an MSc in Data Science
//      that requires the BSc in Data Analytics. How do we add it?
// One statement creates the node AND both relationships: no foreign keys,
// the arrows ARE the links.
MATCH (d:Department {name: "School of Computing"})
MATCH (da:Course {course_code: "DA400"})
CREATE (msc:Course {course_id: 6, course_code: "MSC500",
                    title: "MSc in Data Science", credits: 90})
CREATE (msc)-[:OFFERED_BY]->(d)
CREATE (msc)-[:REQUIRES {min_grade: 60.0}]->(da)
RETURN msc, d, da;

// 1.2  Business question: How do we register a new student and enrol her in a class group?
// The registration is a relationship with properties (it was a table row in SQL).
MATCH (g:ClassGroup {group_id: 24})
CREATE (s:Student {student_id: 41, first_name: "Lucia", last_name: "Ferreira",
                   email: "lucia.ferreira@student.example.ie",
                   enrollment_date: date()})
CREATE (s)-[:REGISTERED_IN {registration_id: 176, registration_date: date(),
                            status: "Registered"}]->(g)
RETURN s, g;


// 1.3  Business question: The MSc needs its first module, taught by Patrick O'Brien.
//      How do we add the module and connect it in one statement?
// MATCH finds the existing nodes, CREATE adds the new node and two relationships.
MATCH (msc:Course {course_code: "MSC500"})
MATCH (p:Professor {professor_id: 1})
CREATE (m:Module {module_id: 16, module_code: "MSC-ML1", title: "Machine Learning"})
CREATE (m)-[:PART_OF]->(msc)
CREATE (g:ClassGroup {group_id: 34, schedule: "Wed 18:00-20:00", location: "Lab 1"})
CREATE (p)-[:TEACHES]->(g)
CREATE (g)-[:OF_MODULE]->(m)
RETURN msc, m, g, p;

// =====================================================================
// Section 2: MATCH (read)
// Every query below filters with WHERE, the Cypher equivalent of SQL's WHERE.
// =====================================================================

// 2.1  Business question: What is the full transcript of student 18?
// Follow the arrows: Student -> ClassGroup -> Module, and ClassGroup -> Semester.
MATCH (s:Student)-[r:REGISTERED_IN]->(g:ClassGroup)-[:OF_MODULE]->(m:Module),
      (g)-[:IN_SEMESTER]->(sem:Semester)
WHERE s.student_id = 18
RETURN m.module_code AS module, m.title AS title, sem.semester AS semester,
       r.status AS status, r.grade AS grade
ORDER BY sem.start_date;

// 2.1b Same question, returned as a GRAPH: switch to the graph view for a screenshot.
MATCH path = (s:Student)-[:REGISTERED_IN]->(:ClassGroup)-[:OF_MODULE]->(:Module)
WHERE s.student_id = 18
RETURN path;

// 2.2  Business question: Which professors have taught student 18?
// Arrows can point in either direction in a pattern: <-[:TEACHES]- reads backwards.
MATCH (s:Student)-[:REGISTERED_IN]->(g:ClassGroup)<-[:TEACHES]-(p:Professor)
WHERE s.student_id = 18
RETURN p.first_name + " " + p.last_name AS professor, count(g) AS groups_taught
ORDER BY groups_taught DESC;

// 2.3  Business question: Who are student 7's classmates (study group suggestions)?
// A typical GRAPH question: two students are connected through a shared ClassGroup.
// In SQL this is a self-join on registrations; here it is one pattern.
MATCH (me:Student)-[:REGISTERED_IN]->(g:ClassGroup)<-[:REGISTERED_IN]-(other:Student)
WHERE me.student_id = 7 AND other <> me
RETURN other.first_name + " " + other.last_name AS classmate, count(g) AS shared_groups
ORDER BY shared_groups DESC, classmate;

// 2.4  Business question: Which students need an academic warning letter?
// Same rule as fn_academic_warnings() in SQL and aggregation 5.2 in MongoDB.
// WITH passes intermediate results on, like a step in a pipeline.
MATCH (s:Student)-[r:REGISTERED_IN]->()
WHERE r.grade < 40
WITH s, count(r) AS failed_modules
RETURN s.student_id AS id, s.first_name + " " + s.last_name AS student, failed_modules,
       CASE WHEN failed_modules >= 2 THEN "Final warning" ELSE "First warning" END AS warning_level
ORDER BY failed_modules DESC, id;

// 2.5  Business question: What is each professor's workload this semester?
// OPTIONAL MATCH keeps the professor even if a group has no active students (like LEFT JOIN).
MATCH (p:Professor)-[:TEACHES]->(g:ClassGroup)-[:IN_SEMESTER]->(sem:Semester)
WHERE sem.semester = "2026-27 Semester 1"
OPTIONAL MATCH (g)<-[r:REGISTERED_IN]-(s:Student)
WHERE r.status <> "Dropped"
RETURN p.first_name + " " + p.last_name AS professor,
       count(DISTINCT g) AS groups, count(DISTINCT s) AS students
ORDER BY students DESC;


// =====================================================================
// Section 3: SET (update)
// =====================================================================

// 3.1  Business question: How do we record a grade and close the registration?
// Properties live on the relationship, so we MATCH the arrow and SET on it.
MATCH (:Student {student_id: 33})-[r:REGISTERED_IN {registration_id: 100}]->()
SET r.grade = 68.5, r.grade_date = date(), r.status = "Completed"
RETURN r;

// 3.2  Business question: The module CS-STAT1 is renamed. What must change?
// ONE node. Every student, group and course connected to it sees the new title,
// because they point to the module instead of copying it.
// (MongoDB needed 3 updates on 17 documents; PostgreSQL needed 1 row.)
MATCH (m:Module {module_code: "CS-STAT1"})
SET m.title = "Statistics for Computing"
RETURN m;

// 3.3  Business question: How do we flag at-risk students so that advisors can find them?
// A node can have several labels. SET s:AtRisk adds a second label, used like a tag.
MATCH (s:Student)-[r:REGISTERED_IN]->()
WHERE r.grade < 40
WITH DISTINCT s
SET s:AtRisk
RETURN count(s) AS students_flagged;

// Check: the flag can now be used directly in any pattern
MATCH (s:Student:AtRisk)
RETURN s.student_id, s.first_name, s.last_name
ORDER BY s.student_id;


// =====================================================================
// Section 4: PATHS (prerequisite chains)
// [:REQUIRES*1..] = follow one OR MORE REQUIRES arrows, as far as they go.
// This replaces the whole WITH RECURSIVE query from 04_queries.sql (4.1).
// =====================================================================

// 4.1  Business question: What is the complete prerequisite path for the new MSc?
// Expected: MSC500 -> DA400 (1 level) and MSC500 -> DA400 -> CS400 (2 levels).
MATCH path = (c:Course {course_code: "MSC500"})-[:REQUIRES*1..]->(pre:Course)
RETURN [n IN nodes(path) | n.course_code] AS prerequisite_path,
       length(path) AS levels,
       [r IN relationships(path) | r.min_grade] AS min_grades
ORDER BY levels;

// 4.1b Same path as a graph, for the screenshot
MATCH path = (:Course {course_code: "MSC500"})-[:REQUIRES*1..]->(:Course)
RETURN path;

// 4.2  Business question: Which courses depend on CS400, directly or indirectly
//      (what is blocked if a student fails it)?
// Same pattern, opposite direction: arrows that END at CS400.
MATCH path = (dependent:Course)-[:REQUIRES*1..]->(:Course {course_code: "CS400"})
RETURN dependent.course_code AS course, dependent.title AS title, length(path) AS distance
ORDER BY distance;


// =====================================================================
// Section 5: DELETE
// =====================================================================

// 5.1  EXPECTED TO FAIL: a node that still has relationships cannot be deleted.
// Error: "Cannot delete node<...>, because it still has relationships."
// This protects the graph like ON DELETE RESTRICT protects foreign keys in SQL.
MATCH (s:Student {student_id: 41})
DELETE s;

// 5.2  Business question: Student 41 withdrew. How do we remove her record?
// DETACH DELETE removes her relationships first, then the node.
MATCH (s:Student {student_id: 41})
DETACH DELETE s;

// 5.3  Remove the AtRisk flag (REMOVE deletes a label or a property, not the node)
MATCH (s:AtRisk)
REMOVE s:AtRisk
RETURN count(s) AS flags_removed;

// Check: back to 40 students
MATCH (s:Student)
RETURN count(s) AS total_students;
