# Design decisions

Why the platform is built the way it is. Each decision lists what was chosen and the reason behind it.

## Relational model (PostgreSQL)

| Decision | Why |
|---|---|
| 10 tables in third normal form | Each fact is stored once. Renaming a module is one `UPDATE` on one row; in a wide, denormalised registration table it would touch 14 rows and risk an update anomaly. |
| `period_id` on `class_groups`, not on `registrations` | A class group runs in one period, so the period depends on the group, not on the registration. Keeping it on registrations was a transitive dependency. |
| `grades` as a separate 1:1 table | A grade exists only after a registration is completed. A separate table avoids empty grade columns and lets triggers react to new grades. |
| Constraints in the database (PK, FK, `UNIQUE`, 6 `CHECK`s, `DEFAULT`s) | Grades are official records, so integrity cannot depend on the application. `UNIQUE (student_id, group_id)` blocks double registration. |
| Indexes on all 8 foreign keys | PostgreSQL does not index foreign keys automatically; joins, and deletes on the parent table, would otherwise scan the child table. |
| Functions in a `guilherme_university` schema | Separates business logic from the tables in `public`, and permissions are granted with one `GRANT USAGE` on the schema. |
| Three triggers: `BEFORE` block, `AFTER` audit, `AFTER` complete | Rules that constraints cannot express: no grade on a dropped registration, an audit trail of every grade change (old value, new value, user, time), and automatic status update when a grade arrives. |
| Materialised view for the department summary | A management report that is read often and changes only when grades are loaded. `REFRESH` after each load is cheaper than recomputing seven joins on every read. |
| Explicit cursor for warning letters, implicit cursor for the demand report | The explicit cursor (`DECLARE`, `OPEN`, `FETCH`, `CLOSE`) applies row-by-row business rules; the implicit `FOR … IN SELECT` loop shows the shorter form PostgreSQL manages for you. |
| Transaction with `SAVEPOINT` for student transfers | Dropping the old registration and creating the new one must succeed together (atomicity). The savepoint lets a mistake be undone without losing the transfer. |
| Five group roles with least privilege | Each role gets only what its job needs, down to one column (`UPDATE (status)`). Analysts read KPIs but never personal data; advisors see masked emails through a view. Passwords are never stored in scripts. |
| Index benefit measured at 200,000 rows | On 96 real grades the planner correctly keeps a sequential scan, because the table fits in one page. The benefit only appears at scale, so it is shown on a temporary table that does not touch the real data. |
| Data-quality script inside a rolled-back transaction | Shows seven business-rule checks and the cleaning of new applicants (trim, standardise, de-duplicate: 6 staged rows to 2) without changing the database built from the CSVs. |

## Document model (MongoDB)

| Decision | Why |
|---|---|
| Three collections: `students`, `courses`, `professors` | Designed around how data is read, not around tables: a student portal reads one student, a course page reads one course. |
| Registrations and grades embedded in each student | A transcript becomes one read with no join (it needs seven tables in SQL). A registration simply has no `grade` field until a grade exists. |
| Extended references (`{professor_id, name}`) between collections | The id allows a lookup; the copied name avoids one when displaying. The cost is duplication: renaming CS-STAT1 needed `arrayFilters` and changed 17 documents. |
| Python ETL from the same CSVs | MongoDB holds exactly the same facts as PostgreSQL, so results can be compared. |

## Graph model (Neo4j)

| Decision | Why |
|---|---|
| Entities as nodes with 7 labels, foreign keys as directed relationships | Relationships are stored, not computed at query time, so connected questions (classmates, prerequisite chains) are single patterns. |
| Junction tables become relationships with properties | `REGISTERED_IN {status, grade}` and `REQUIRES {min_grade}` keep the data of the pair on the connection itself. |
| Uniqueness constraints on every id | Act as primary keys and index the lookups used by `MATCH` and `MERGE`. |
| Generated load script | Aura cannot read local files, so a Python script turns the CSVs into Cypher with `UNWIND` batches. |

## Dashboard (Tableau)

Data is exported from PostgreSQL (one flat row per registration, plus the `vw_module_kpis` view), so the dashboard uses the same numbers as the database. Each chart answers one question: which modules need support, how demand moves across semesters, and how grades are distributed. A department filter action links the charts across both data sources. Following Few (2013), colours are consistent per department and bar axes start at zero.

## Recommendation

Polyglot persistence: PostgreSQL as the single source of truth for registrations and grades, MongoDB as a read model for a student portal, Neo4j as a read model for prerequisite planning and academic advising, and Tableau for management reporting.

## Limitations and next steps

- Keys come from the CSV files instead of `IDENTITY` columns.
- Grades are stored per module, so course completion is approximated.
- Prerequisites are only one level deep in the data.
- The dataset is too small for indexes to matter on the real tables.
- MongoDB and Neo4j are refreshed by batch ETL, not in real time.

Next steps: `IDENTITY` keys, course-level results, change data capture to keep the read models in sync, and a `docker-compose` file to start PostgreSQL with one command.

## References

- Codd, E.F. (1970) 'A relational model of data for large shared data banks', *Communications of the ACM*, 13(6), pp. 377–387.
- Elmasri, R. and Navathe, S.B. (2016) *Fundamentals of database systems*. 7th edn. Pearson.
- Few, S. (2013) *Information dashboard design*. 2nd edn. Analytics Press.
- Robinson, I., Webber, J. and Eifrem, E. (2015) *Graph databases*. 2nd edn. O'Reilly.
- Sadalage, P.J. and Fowler, M. (2012) *NoSQL distilled*. Addison-Wesley.
