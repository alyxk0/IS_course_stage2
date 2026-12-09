\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO journal, pg_catalog;
INSERT INTO account (lms_subject, full_name)
SELECT 'bench-' || n, 'Benchmark ' || n FROM generate_series(1,20000) AS n;
INSERT INTO study_group (stream_id, code)
SELECT 1, 'BENCH-' || n FROM generate_series(1,200) AS n;
INSERT INTO enrollment
SELECT g.id, a.id FROM account AS a JOIN study_group AS g
ON g.code = 'BENCH-' || (1 + (a.id % 200))
WHERE a.lms_subject LIKE 'bench-%';
INSERT INTO group_journal
SELECT g.id, 1 + (g.id % 2), 1 FROM study_group AS g WHERE code LIKE 'BENCH-%';
INSERT INTO practitioner_assignment
SELECT j.group_id, j.offering_id, a.id
FROM group_journal AS j CROSS JOIN account AS a
WHERE j.group_id > 3 AND a.lms_subject LIKE 'bench-%'
  AND split_part(a.lms_subject, '-', 2)::integer BETWEEN 1 AND 100;
INSERT INTO lecturer_assignment
SELECT o.id, a.id FROM offering AS o CROSS JOIN account AS a
WHERE a.lms_subject LIKE 'bench-%'
  AND split_part(a.lms_subject, '-', 2)::integer BETWEEN 1 AND 10000;
ANALYZE enrollment;
ANALYZE group_journal;
ANALYZE practitioner_assignment;
ANALYZE lecturer_assignment;

\echo 'With indexes / student journal'
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF) SELECT group_id FROM enrollment WHERE student_id = 5;
\echo 'With indexes / practitioner assignments'
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT offering_id, group_id FROM practitioner_assignment WHERE practitioner_id = 3;
\echo 'With indexes / lecturer assignments'
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF) SELECT offering_id FROM lecturer_assignment WHERE lecturer_id = 2;
DROP INDEX enrollment_student_idx, practitioner_account_idx, lecturer_account_idx;
\echo 'Without added indexes / same predicates'
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF) SELECT group_id FROM enrollment WHERE student_id = 5;
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT offering_id, group_id FROM practitioner_assignment WHERE practitioner_id = 3;
EXPLAIN (ANALYZE, BUFFERS, TIMING OFF) SELECT offering_id FROM lecturer_assignment WHERE lecturer_id = 2;
ROLLBACK;
