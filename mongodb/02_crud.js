// =====================================================================
// Guilherme University Data Platform: MongoDB, part 2 - CRUD and aggregation
// Run AFTER importing mongodb/data/*.json into university_db (see README steps).
// Run ONE BLOCK AT A TIME in the Compass MONGOSH shell and look at the result.
// To start again from the original data: drop the collections and import the JSON again.
//
// SQL -> MongoDB
//   INSERT -> insertOne / insertMany
//   SELECT -> find (filter, projection)
//   UPDATE -> updateOne / updateMany with $set, $push, $pull
//   DELETE -> deleteOne / deleteMany
//   GROUP BY -> aggregate with $group
// =====================================================================

use("university_db");   // switch to (or create) the database, like connecting to university_db


// =====================================================================
// Section 1: CREATE (insert)
// =====================================================================

// 1.1  Business question: How do we register a new student who has just enrolled?
// No CREATE TABLE is needed: the collection and the fields are defined by the
// document itself. "registrations" starts as an empty array.
db.students.insertOne({
  _id: 41,
  first_name: "Lucia",
  last_name: "Ferreira",
  email: "lucia.ferreira@student.example.ie",
  enrollment_date: new Date(),
  registrations: []
});

// 1.2  Business question: How do we record an applicant who has not chosen modules yet?
// Same structure, also without registrations (used again in 4.2).
db.students.insertOne({
  _id: 42,
  first_name: "Darragh",
  last_name: "Kenny",
  email: "darragh.kenny@student.example.ie",
  enrollment_date: new Date(),
  registrations: []
});


// 1.3  Business question: The university launches two evening short courses.
//      How do we add several documents in one operation?
// insertMany adds an array of documents at once. Both courses embed their
// department, like the courses loaded from the CSVs.
db.courses.insertMany([
  {
    _id: 101,
    course_code: "SC-SQL",
    title: "Evening Certificate in SQL",
    credits: 10,
    department: { department_id: 1, name: "School of Computing",
                  building: "Tech Building", phone: "01-555-0101" },
    modules: [ { module_id: 101, module_code: "SC-SQL1", title: "SQL for Beginners" } ],
    prerequisites: []
  },
  {
    _id: 102,
    course_code: "SC-XL",
    title: "Evening Certificate in Excel Analytics",
    credits: 10,
    department: { department_id: 2, name: "School of Business",
                  building: "Liffey Building", phone: "01-555-0102" },
    modules: [ { module_id: 102, module_code: "SC-XL1", title: "Excel for Analysis" } ],
    prerequisites: []
  }
]);
db.courses.countDocuments();   // check: 7 (5 + 2 short courses)

// =====================================================================
// Section 2: READ (find)
// find(filter, projection): the filter is the WHERE, the projection is the
// list of columns (1 = show, 0 = hide).
// =====================================================================

// 2.1  Business question: What is the full transcript of student 18?
// One read, no JOIN: the registrations and grades are inside the document.
// (In PostgreSQL this needed 7 tables: see vw_student_transcript.)
db.students.findOne(
  { _id: 18 },
  { first_name: 1, last_name: 1, registrations: 1 }
);

// 2.2  Business question: Who is on the class list of Statistics (DA-STAT1) this semester?
// $elemMatch: ONE element of the array must match ALL the conditions together.
db.students.find(
  { registrations: { $elemMatch: {
      module_code: "DA-STAT1",
      semester: "2026-27 Semester 1",
      status: "Registered"
  } } },
  { first_name: 1, last_name: 1, email: 1 }
).sort({ last_name: 1 });

// 2.3  Business question: Which students have at least one failed module (grade below 40)?
// Dot notation reaches inside the array: "registrations.grade".
// $lt = less than (also: $gt, $gte, $lte, $ne, $in).
db.students.find(
  { "registrations.grade": { $lt: 40 } },
  { first_name: 1, last_name: 1 }
).sort({ _id: 1 });

// 2.4  Business question: Which courses does the School of Business offer,
//      and what do they require?
// Dot notation also works for embedded objects: "department.name".
db.courses.find(
  { "department.name": "School of Business" },
  { course_code: 1, title: 1, prerequisites: 1, _id: 0 }
);

// 2.5  Business question: Which professors teach on Thursdays this semester?
// /^Thu/ is a regular expression: "schedule starts with Thu".
db.professors.find(
  { groups: { $elemMatch: { semester: "2026-27 Semester 1", schedule: /^Thu/ } } },
  { first_name: 1, last_name: 1, "department.name": 1 }
);


// =====================================================================
// Section 3: UPDATE
// =====================================================================

// 3.1  Business question: How do we enrol the new student (41) in a module?
// $push adds an element to the end of an array.
db.students.updateOne(
  { _id: 41 },
  { $push: { registrations: {
      registration_id: 176,
      registration_date: new Date(),
      status: "Registered",
      semester: "2026-27 Semester 1",
      module_code: "DA-VIS1",
      module_title: "Data Visualisation",
      course_code: "DA400",
      group_id: 24,
      professor: { professor_id: 1, name: "Patrick OBrien" }
  } } }
);
db.students.findOne({ _id: 41 }, { registrations: 1 });   // check

// 3.2  Business question: How do we record a grade and close the registration?
// The positional operator "$" means "the array element matched in the filter".
// Note: PostgreSQL did the status change with a trigger (05, trigger 2.3);
// here the application has to do it in the same update.
db.students.updateOne(
  { _id: 33, "registrations.registration_id": 100 },
  { $set: {
      "registrations.$.grade": 68.5,
      "registrations.$.grade_date": new Date(),
      "registrations.$.status": "Completed"
  } }
);
// Check: "registrations.$" in the projection shows only the matched element
db.students.findOne(
  { _id: 33, "registrations.registration_id": 100 },
  { first_name: 1, "registrations.$": 1 }
);

// 3.3  Business question: The module CS-STAT1 is renamed. What must change?
// This is the COST OF EMBEDDING: the title is copied in many documents, so it
// must be updated everywhere. In PostgreSQL it was one row in "modules".
// arrayFilters + $[name] update EVERY array element that matches, in every document.
db.students.updateMany(
  { "registrations.module_code": "CS-STAT1" },
  { $set: { "registrations.$[r].module_title": "Statistics for Computing" } },
  { arrayFilters: [ { "r.module_code": "CS-STAT1" } ] }
);
db.courses.updateOne(
  { "modules.module_code": "CS-STAT1" },
  { $set: { "modules.$[m].title": "Statistics for Computing" } },
  { arrayFilters: [ { "m.module_code": "CS-STAT1" } ] }
);
db.professors.updateMany(
  { "groups.module_code": "CS-STAT1" },
  { $set: { "groups.$[g].module_title": "Statistics for Computing" } },
  { arrayFilters: [ { "g.module_code": "CS-STAT1" } ] }
);


// 3.4  Business question: A class group moves to a new room. How do we update it?
// $set with the positional operator changes one field of the matching
// array element: here, the location of group 22 taught by professor 2.
db.professors.updateOne(
  { _id: 2, "groups.group_id": 22 },
  { $set: { "groups.$.location": "Room A105" } }
);
db.professors.findOne(
  { _id: 2, "groups.group_id": 22 },
  { first_name: 1, last_name: 1, "groups.$": 1 }
);   // check


// =====================================================================
// Section 4: DELETE
// =====================================================================

// 4.1  Business question: How do we remove dropped registrations from past semesters?
// (This removes array ELEMENTS with $pull; 4.2 to 4.4 remove whole DOCUMENTS.)
// $pull removes array elements that match a condition, inside every document.
// (In a real system you would archive them first.)
db.students.updateMany(
  {},
  { $pull: { registrations: {
      status: "Dropped",
      semester: { $in: ["2025-26 Semester 1", "2025-26 Semester 2"] }
  } } }
);

// 4.2  Business question: How do we remove applicants who never chose any module?
// $size: 0 = empty array. Deletes student 42 only (41 now has a registration).
db.students.deleteMany({ registrations: { $size: 0 } });

// 4.3  Business question: Student 41 withdrew. How do we remove their record?
// Deleting the document also deletes everything embedded in it:
// no foreign keys, no ON DELETE CASCADE needed.
db.students.deleteOne({ _id: 41 });

db.students.countDocuments();   // check: back to 40

// 4.4  Business question: The evening short courses were cancelled.
//      How do we remove them?
// deleteMany removes every document that matches the filter.
db.courses.deleteMany({ course_code: { $in: ["SC-SQL", "SC-XL"] } });
db.courses.countDocuments();    // check: back to 5


// =====================================================================
// Section 5: AGGREGATION (the MongoDB "GROUP BY")
// A pipeline is a list of stages; each stage passes its result to the next.
//   $unwind  -> one document per array element (like "opening" the array)
//   $match   -> filter (WHERE)
//   $group   -> group and calculate (GROUP BY + COUNT/AVG)
//   $project -> choose and rename fields (SELECT)
//   $sort    -> ORDER BY
// =====================================================================

// 5.1  Business question: Which modules perform best and worst?
// Same question as SQL query 3.1 in 04_queries.sql: compare the two answers.
db.students.aggregate([
  { $unwind: "$registrations" },
  { $match: { "registrations.grade": { $exists: true } } },
  { $group: {
      _id: "$registrations.module_code",
      module_title:  { $first: "$registrations.module_title" },
      total_grades:  { $sum: 1 },
      average_grade: { $avg: "$registrations.grade" },
      failed:        { $sum: { $cond: [ { $lt: ["$registrations.grade", 40] }, 1, 0 ] } }
  } },
  { $project: {
      module_title: 1, total_grades: 1, failed: 1,
      average_grade: { $round: ["$average_grade", 2] }
  } },
  { $sort: { average_grade: -1 } }
]);

// 5.2  Business question: Which students need an academic warning letter?
// Same rule as fn_academic_warnings() in 06: 1 fail = First, 2+ = Final.
db.students.aggregate([
  { $unwind: "$registrations" },
  { $match: { "registrations.grade": { $lt: 40 } } },
  { $group: {
      _id: "$_id",
      student_name:   { $first: { $concat: ["$first_name", " ", "$last_name"] } },
      failed_modules: { $sum: 1 }
  } },
  { $project: {
      student_name: 1, failed_modules: 1,
      warning_level: { $cond: [ { $gte: ["$failed_modules", 2] },
                                "Final warning", "First warning" ] }
  } },
  { $sort: { failed_modules: -1, _id: 1 } }
]);
