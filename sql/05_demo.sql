\set ON_ERROR_STOP on
\echo 'Student: own results'
SELECT discipline, group_code, lab_no, points, max_points, total_points
FROM journal.journal_rows(5);
\echo 'Lecturer: two groups of one offering; same result used for export'
SELECT group_code, student_name, lab_title, points, total_points
FROM journal.journal_rows(2,1);
\echo 'Practitioner: assigned group'
SELECT group_code, student_name, lab_no, points, version
FROM journal.journal_rows(3,1);
\echo 'Grade history'
SELECT version, old_points, new_points, author_id
FROM journal.grade_changes(2,1,1,5,1);
