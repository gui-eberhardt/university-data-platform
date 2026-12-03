# University Data Platform

**One university dataset, four technologies.** A course-registration system designed from my own ER diagram, built as a normalised PostgreSQL database, remodelled as documents in MongoDB and as a graph in Neo4j, and analysed in a Tableau Public dashboard. All three databases are loaded from the same CSV files, and they give the same answer to the same business question.

![Tableau dashboard](docs/images/dashboard.png)

**Live dashboard:** [University Performance Dashboard on Tableau Public](https://public.tableau.com/app/profile/guilherme.eberhardt/viz/university_dashboard_17949124194080/Dashboard1)

---

## Architecture

```text
                     data/*.csv  (10 tables, fictional data)
                                   │
        ┌──────────────────────────┼──────────────────────────┐
        ▼                          ▼                          ▼
  PostgreSQL 18              MongoDB (Python ETL)       Neo4j Aura (Python → Cypher)
  system of record           read model: student portal  read model: advising / prerequisites
  10 tables, 3NF             3 collections, embedded     107 nodes, 305 relationships
        │
        ▼
  Tableau Public  (exported from PostgreSQL views)
```

| Layer | What it shows |
|---|---|
| **PostgreSQL** | 3NF schema, PK/FK/UNIQUE/CHECK constraints, joins, subqueries, `CASE` pivots, `WITH RECURSIVE`, views and a materialised view, PL/pgSQL functions, 3 triggers, explicit and implicit cursors, `SAVEPOINT` transactions, role-based security, `EXPLAIN ANALYZE`, data-quality checks |
| **MongoDB** | Document design around read patterns (embedding vs extended references), CRUD with `$elemMatch`, positional `$`, `arrayFilters`, aggregation pipelines |
| **Neo4j** | Labelled property graph, relationships with properties, uniqueness constraints, variable-length paths (`[:REQUIRES*1..]`), `DETACH DELETE` |
| **Tableau** | Three-question dashboard with a cross-source filter action |

## Highlights

- **Same answer in three databases.** "Which students need an academic warning?" returns the same 10 students from a PL/pgSQL explicit cursor, a MongoDB aggregation pipeline and a Cypher query.
- **Integrity enforced by the database, not the application.** A duplicate registration, a grade on a dropped registration and an invalid status are all refused. Every grade change is written to an audit table by a trigger.
- **Least-privilege security.** Five roles (registrar, academic staff, advisor, analyst, auditor). The analyst can read KPIs but not personal data. The advisor sees masked emails through a view.
- **Indexing measured, not assumed.** On the real 96 grades the planner rightly keeps a sequential scan (one data page). On 200,000 rows the same index turns it into a bitmap index scan, from about 47 ms to about 7 ms.
- **Trade-offs made visible.** Renaming one module is one `UPDATE` in PostgreSQL, but 17 documents in MongoDB (the cost of embedding), and one node in Neo4j.

| ER diagram (PostgreSQL) | Graph model (Neo4j) |
|---|---|
| ![ERD](docs/images/erd.png) | ![Neo4j schema](docs/images/neo4j_schema.png) |

| Embedded student document (MongoDB) | Index at scale (EXPLAIN ANALYZE) |
|---|---|
| ![MongoDB document](docs/images/mongodb_document.png) | ![Explain](docs/images/explain_index.png) |

## Findings from the data

- **BUS-MGT1** (Principles of Management) has the lowest pass rate, 77.8% against an average of about 88%, and 4 of the 12 failures.
- Demand peaked at **76 registrations** in the current semester, driven by a new Digital Marketing course, while two first-year courses have fewer than 10 active registrations.
- **10 students** need an academic warning, and 2 of them need a final warning.

## Repository structure

```text
data/       10 CSV source files (fictional)
sql/        01_schema → 08_data_quality, run in order
mongodb/    01_build_documents.py (CSV → Extended JSON), data/*.json, 02_crud.js
neo4j/      01_build_cypher.py (CSV → Cypher), 01_load_graph.cypher, 02_queries.cypher
tableau/    01_export_data.sql, exported CSVs, university_dashboard.twbx
docs/       DECISIONS.md (design decisions and why), images/
```

## How to run

**PostgreSQL 18**
```bash
createdb university_db
cd university-data-platform        # \copy paths are relative to the repo root
psql -d university_db -f sql/01_schema.sql -f sql/02_load_data.sql -f sql/03_verify.sql
# then 04 to 08 in order
```
Statements marked `EXPECTED TO FAIL` are deliberate tests of constraints, triggers and permissions.

**MongoDB:** `python mongodb/01_build_documents.py`, then import `mongodb/data/*.json` into `university_db` (Compass → Import JSON) and run `mongodb/02_crud.js` block by block in mongosh.

**Neo4j:** run `neo4j/01_load_graph.cypher` in Neo4j Aura (or Desktop), then `neo4j/02_queries.cypher` one query at a time.

**Tableau:** open `tableau/university_dashboard.twbx` (data extract included), or use the live link above.

## Design decisions

The reasoning behind each choice (normalisation, triggers, roles, embedding vs referencing, graph modelling, dashboard design) and the known limitations are in **[docs/DECISIONS.md](docs/DECISIONS.md)**.

## About

Built by **Guilherme Eberhardt dos Santos** for the *Data Management* module of the Higher Diploma in Science in Data Analytics at City College Dublin (2026). All data is fictional.

I used Claude (Anthropic) as a tutor and coding assistant. I designed the ER model and the data, and I ran, tested and validated every script on my own databases.

**Next project (Part 2):** [University Campus Alliance](https://github.com/gui-eberhardt/university-campus-alliance), seven university databases integrated into a privacy-safe data warehouse (group project).
