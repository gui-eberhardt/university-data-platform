"""
University Data Platform: build MongoDB documents from the relational CSVs.

ETL in three steps:
  Extract   - read the 10 CSV files in /data (the normalised source of truth)
  Transform - combine them into documents, embedding the data that is read together
              (denormalisation), and keep identifiers as extended references
  Load      - write one JSON file per collection to /mongodb/data,
              ready to import with MongoDB Compass (Add Data -> Import JSON)

Run from the project root:
    python mongodb/01_build_documents.py

Never edit the JSON files by hand: change the CSVs and run this script again.
Only the Python standard library is used.
"""

import csv
import json
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
CSV_DIR = PROJECT_ROOT / "data"
OUTPUT_DIR = PROJECT_ROOT / "mongodb" / "data"


# ---------------------------------------------------------------------------
# Extract
# ---------------------------------------------------------------------------
def read_csv(table_name):
    """Read data/<table_name>.csv and return a list of dictionaries (one per row)."""
    with open(CSV_DIR / f"{table_name}.csv", newline="", encoding="utf-8") as file:
        return list(csv.DictReader(file))


def index_by(rows, key):
    """Turn a list of rows into a dictionary keyed by one column (like a primary key lookup)."""
    return {row[key]: row for row in rows}


def as_date(text):
    """MongoDB Extended JSON date, so Compass imports it as a real Date, not as text."""
    return {"$date": f"{text}T00:00:00Z"}


# ---------------------------------------------------------------------------
# Transform
# ---------------------------------------------------------------------------
def build_courses(courses, departments, modules, prerequisites):
    """courses: each course embeds its department, modules and prerequisites."""
    course_by_id = index_by(courses, "course_id")
    department_by_id = index_by(departments, "department_id")
    documents = []
    for course in courses:
        department = department_by_id[course["department_id"]]
        documents.append({
            "_id": int(course["course_id"]),
            "course_code": course["course_code"],
            "title": course["title"],
            "credits": int(course["credits"]),
            "department": {
                "department_id": int(department["department_id"]),
                "name": department["department_name"],
                "building": department["building"],
                "phone": department["phone"],
            },
            "modules": [
                {
                    "module_id": int(module["module_id"]),
                    "module_code": module["module_code"],
                    "title": module["title"],
                }
                for module in modules
                if module["course_id"] == course["course_id"]
            ],
            "prerequisites": [
                {
                    "course_id": int(prereq["prerequisite_course_id"]),
                    "course_code": course_by_id[prereq["prerequisite_course_id"]]["course_code"],
                    "title": course_by_id[prereq["prerequisite_course_id"]]["title"],
                    "min_grade": float(prereq["min_grade"]),
                }
                for prereq in prerequisites
                if prereq["course_id"] == course["course_id"]
            ],
        })
    return documents


def build_professors(professors, departments, class_groups, modules, periods):
    """professors: each professor embeds their department and the groups they teach."""
    department_by_id = index_by(departments, "department_id")
    module_by_id = index_by(modules, "module_id")
    period_by_id = index_by(periods, "period_id")
    documents = []
    for professor in professors:
        department = department_by_id[professor["department_id"]]
        documents.append({
            "_id": int(professor["professor_id"]),
            "first_name": professor["first_name"],
            "last_name": professor["last_name"],
            "email": professor["email"],
            "department": {
                "department_id": int(department["department_id"]),
                "name": department["department_name"],
                "building": department["building"],
            },
            "groups": [
                {
                    "group_id": int(group["group_id"]),
                    "module_code": module_by_id[group["module_id"]]["module_code"],
                    "module_title": module_by_id[group["module_id"]]["title"],
                    "semester": period_by_id[group["period_id"]]["semester"],
                    "schedule": group["schedule"],
                    "location": group["location"],
                }
                for group in class_groups
                if group["professor_id"] == professor["professor_id"]
            ],
        })
    return documents


def build_students(students, registrations, grades, class_groups, modules,
                   courses, professors, periods):
    """students: each student embeds their registrations, each with its grade (if any)."""
    group_by_id = index_by(class_groups, "group_id")
    module_by_id = index_by(modules, "module_id")
    course_by_id = index_by(courses, "course_id")
    professor_by_id = index_by(professors, "professor_id")
    period_by_id = index_by(periods, "period_id")
    grade_by_registration = index_by(grades, "registration_id")

    documents = []
    for student in students:
        student_registrations = []
        for registration in registrations:
            if registration["student_id"] != student["student_id"]:
                continue
            group = group_by_id[registration["group_id"]]
            module = module_by_id[group["module_id"]]
            professor = professor_by_id[group["professor_id"]]
            entry = {
                "registration_id": int(registration["registration_id"]),
                "registration_date": as_date(registration["registration_date"]),
                "status": registration["status"],
                "semester": period_by_id[group["period_id"]]["semester"],
                # Extended reference: identifier + the fields usually displayed
                "module_code": module["module_code"],
                "module_title": module["title"],
                "course_code": course_by_id[module["course_id"]]["course_code"],
                "group_id": int(group["group_id"]),
                "professor": {
                    "professor_id": int(professor["professor_id"]),
                    "name": f'{professor["first_name"]} {professor["last_name"]}',
                },
            }
            # Flexible schema: the grade fields only exist when there is a grade
            grade = grade_by_registration.get(registration["registration_id"])
            if grade:
                entry["grade"] = float(grade["grade_value"])
                entry["grade_date"] = as_date(grade["grade_date"])
            student_registrations.append(entry)

        documents.append({
            "_id": int(student["student_id"]),
            "first_name": student["first_name"],
            "last_name": student["last_name"],
            "email": student["email"],
            "enrollment_date": as_date(student["enrollment_date"]),
            "registrations": student_registrations,
        })
    return documents


# ---------------------------------------------------------------------------
# Load
# ---------------------------------------------------------------------------
def write_json(collection_name, documents):
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    path = OUTPUT_DIR / f"{collection_name}.json"
    with open(path, "w", encoding="utf-8", newline="\n") as file:
        json.dump(documents, file, indent=2, ensure_ascii=False)
        file.write("\n")
    print(f"{collection_name:<11} {len(documents):>3} documents -> {path.relative_to(PROJECT_ROOT)}")


def main():
    departments = read_csv("departments")
    courses = read_csv("courses")
    prerequisites = read_csv("course_prerequisites")
    modules = read_csv("modules")
    professors = read_csv("professors")
    students = read_csv("students")
    periods = read_csv("registration_periods")
    class_groups = read_csv("class_groups")
    registrations = read_csv("registrations")
    grades = read_csv("grades")

    write_json("courses", build_courses(courses, departments, modules, prerequisites))
    write_json("professors", build_professors(professors, departments, class_groups,
                                              modules, periods))
    write_json("students", build_students(students, registrations, grades, class_groups,
                                          modules, courses, professors, periods))


if __name__ == "__main__":
    main()