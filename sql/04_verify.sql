\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO journal, pg_catalog;
DO $$
BEGIN
    IF (SELECT count(*) FROM journal_rows(5,1)) <> 2
        OR EXISTS (SELECT FROM journal_rows(5) WHERE student_id <> 5) THEN
        RAISE EXCEPTION 'Student loses own rows or sees another student';
    END IF;
    IF (SELECT count(*) FROM journal_rows(2,1)) <> 6
        OR (SELECT count(*) FROM journal_rows(3,1)) <> 4
        OR EXISTS (SELECT FROM journal_rows(8)) THEN
        RAISE EXCEPTION 'Unexpected journal scope';
    END IF;
    IF (SELECT count(*) FROM journal_rows(5,1) WHERE points IS NULL AND version = 0) <> 1
        OR (SELECT count(*) FROM journal_rows(6,1) WHERE points = 0 AND version = 1) <> 1
        OR (SELECT count(*) FROM journal_rows(5,1,1,5,2) WHERE total_points = 8.50) <> 1 THEN
        RAISE EXCEPTION 'Incorrect ungraded cell, grade zero or total';
    END IF;
    BEGIN
        CALL set_grade(2,1,1,5,1,9,NULL,2);
        RAISE EXCEPTION 'Lecturer could write';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        CALL set_grade(3,1,2,7,1,9,NULL,1);
        RAISE EXCEPTION 'Practitioner could write outside group';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        CALL set_grade(3,1,1,7,2,9,NULL,0);
        RAISE EXCEPTION 'Grade accepted for nonmember';
    EXCEPTION WHEN foreign_key_violation THEN NULL; END;
    BEGIN
        CALL set_grade(3,1,1,5,1,11,NULL,2);
        RAISE EXCEPTION 'Out of range grade accepted';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        CALL set_grade(3,1,1,5,1,9,NULL,1);
        RAISE EXCEPTION 'Stale update accepted';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN
        CALL set_grade(3,1,1,5,1,9,NULL,0);
        RAISE EXCEPTION 'Duplicate insert accepted';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN
        CALL configure_group_journal(1,1,3,4);
        RAISE EXCEPTION 'Wrong stream accepted';
    EXCEPTION WHEN foreign_key_violation THEN NULL; END;
    BEGIN
        CALL configure_lab(3,1,1,'Changed',9);
        RAISE EXCEPTION 'Non-admin changed lab';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM * FROM grade_changes(8,1,1,5,1);
        RAISE EXCEPTION 'History leaked';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        UPDATE grade SET author_id = 2 WHERE (group_id,offering_id,student_id,lab_no) = (1,1,5,1);
        RAISE EXCEPTION 'Trigger allowed invalid author';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        CALL configure_lab(1,1,1,'ER model',8);
        RAISE EXCEPTION 'Lower limit invalidated live grades';
    EXCEPTION WHEN check_violation THEN NULL; END;
    CALL configure_lab(1,1,1,'ER model',12);
    IF (SELECT count(*) FROM grade_changes(2,1,1,5,1)) <> 2
        OR (SELECT count(*) FROM journal_rows(5,1,1,5,1) WHERE max_points = 12 AND version = 2) <> 1 THEN
        RAISE EXCEPTION 'Limit cascade changed grade history or failed';
    END IF;
    CALL set_grade(3,1,1,5,1,9.25,'Final result',2);
    IF (SELECT count(*) FROM grade_changes(2,1,1,5,1)
        WHERE version = 3 AND old_points = 8.50 AND new_points = 9.25 AND author_id = 3) <> 1 THEN
        RAISE EXCEPTION 'Grade audit not recorded';
    END IF;
    IF account_id('demo-student-a') IS DISTINCT FROM 5 OR account_id('unknown') IS NOT NULL
        OR EXISTS (SELECT FROM available_journals(8))
        OR (SELECT count(*) FROM available_journals(5)) <> 3
        OR EXISTS (SELECT FROM available_journals(5) WHERE can_edit)
        OR (SELECT count(*) FROM available_journals(2) WHERE stream_code = 'DEMO-1' AND NOT can_edit) <> 2
        OR (SELECT count(*) FROM available_journals(3) WHERE can_edit) <> 1
        OR EXISTS (SELECT FROM journal_rows(5,1,1,6))
        OR (SELECT count(*) FROM journal_rows(2,1,2,7,1) WHERE stream_code = 'DEMO-1') <> 1 THEN
        RAISE EXCEPTION 'Unexpected identity, journal permissions or filter results';
    END IF;
    BEGIN
        CALL assign_lecturer(2,1,8);
        RAISE EXCEPTION 'Non-admin assigned a lecturer';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    CALL configure_group_journal(1,1,1,2);
    CALL set_grade(2,1,1,5,1,9.50,'Separate grading permission',3);
    IF NOT EXISTS (SELECT FROM available_journals(2) WHERE group_id = 1 AND can_edit)
        OR EXISTS (SELECT FROM available_journals(2) WHERE group_id = 2 AND can_edit) THEN
        RAISE EXCEPTION 'Incorrect scope of additional permission';
    END IF;
    RAISE NOTICE 'OK: visibility, constraints, permissions, versions, grade history';
END;
$$;
ROLLBACK;
