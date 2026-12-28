\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO journal, pg_catalog;

CREATE FUNCTION prepare_grade() RETURNS trigger
LANGUAGE plpgsql SET search_path = journal, pg_catalog, pg_temp AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF (NEW.group_id, NEW.offering_id, NEW.student_id, NEW.lab_no)
            IS DISTINCT FROM (OLD.group_id, OLD.offering_id, OLD.student_id, OLD.lab_no) THEN
            RAISE EXCEPTION 'Grade identity cannot change' USING ERRCODE = '23514';
        END IF;
        IF (NEW.points, NEW.comment, NEW.author_id)
            IS NOT DISTINCT FROM (OLD.points, OLD.comment, OLD.author_id) THEN
            NEW.updated_at := OLD.updated_at;
            NEW.version := OLD.version;
            RETURN NEW;
        END IF;
        NEW.version := OLD.version + 1;
    ELSE
        NEW.version := 1;
    END IF;
    PERFORM 1 FROM practitioner_assignment AS a
    WHERE (a.group_id, a.offering_id, a.practitioner_id) =
          (NEW.group_id, NEW.offering_id, NEW.author_id)
    FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Grading requires a practitioner assignment' USING ERRCODE = '42501';
    END IF;
    NEW.updated_at := clock_timestamp();
    RETURN NEW;
END;
$$;

CREATE FUNCTION record_grade_history() RETURNS trigger
LANGUAGE plpgsql SET search_path = journal, pg_catalog, pg_temp AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.version = OLD.version THEN
        RETURN NULL;
    END IF;
    INSERT INTO grade_history (
        group_id, offering_id, student_id, lab_no, version,
        old_points, new_points, old_comment, new_comment, author_id, changed_at
    ) VALUES (
        NEW.group_id, NEW.offering_id, NEW.student_id, NEW.lab_no, NEW.version,
        OLD.points, NEW.points, OLD.comment, NEW.comment, NEW.author_id, NEW.updated_at
    );
    PERFORM pg_notify('journal_changed', '');
    RETURN NULL;
END;
$$;

CREATE TRIGGER grade_prepare BEFORE INSERT OR UPDATE ON grade
FOR EACH ROW EXECUTE FUNCTION prepare_grade();
CREATE TRIGGER grade_audit AFTER INSERT OR UPDATE ON grade
FOR EACH ROW EXECUTE FUNCTION record_grade_history();

CREATE PROCEDURE set_grade(
    p_actor bigint, p_offering bigint, p_group bigint, p_student bigint,
    p_lab integer, p_points numeric, p_comment text, p_expected_version integer
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
DECLARE
    lab_limit numeric;
BEGIN
    IF p_expected_version IS NULL OR p_expected_version < 0 OR p_points IS NULL
        OR p_points = 'NaN'::numeric OR p_points <> round(p_points, 2) THEN
        RAISE EXCEPTION 'Invalid grade or expected version' USING ERRCODE = '22023';
    END IF;
    PERFORM 1 FROM practitioner_assignment AS a
    WHERE (a.group_id, a.offering_id, a.practitioner_id) = (p_group, p_offering, p_actor)
    FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No grading assignment' USING ERRCODE = '42501';
    END IF;
    SELECT l.max_points INTO STRICT lab_limit FROM lab_work AS l
    WHERE (l.offering_id, l.lab_no) = (p_offering, p_lab) FOR KEY SHARE;
    IF p_points NOT BETWEEN 0 AND lab_limit THEN
        RAISE EXCEPTION 'Points outside the lab range' USING ERRCODE = '23514';
    END IF;
    IF p_expected_version = 0 THEN
        INSERT INTO grade (group_id, offering_id, student_id, lab_no, max_points,
                           points, comment, author_id)
        VALUES (p_group, p_offering, p_student, p_lab, lab_limit, p_points, p_comment, p_actor)
        ON CONFLICT (group_id, offering_id, student_id, lab_no) DO NOTHING;
    ELSE
        UPDATE grade AS g SET points = p_points, comment = p_comment, author_id = p_actor
        WHERE (g.group_id, g.offering_id, g.student_id, g.lab_no) =
              (p_group, p_offering, p_student, p_lab)
          AND g.version = p_expected_version;
    END IF;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Grade version conflict' USING ERRCODE = '40001';
    END IF;
END;
$$;

CREATE FUNCTION account_id(p_subject text) RETURNS bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
    SELECT id FROM account WHERE lms_subject = p_subject
$$;

CREATE FUNCTION available_journals(p_actor bigint)
RETURNS TABLE (
    offering_id bigint, group_id bigint, academic_year smallint, semester smallint,
    stream_code text, group_code text, discipline text, can_edit boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
    SELECT j.offering_id, j.group_id, t.academic_year, t.semester, s.code, g.code,
           d.title, a.practitioner_id IS NOT NULL
    FROM group_journal j
    JOIN study_group g ON g.id = j.group_id
    JOIN offering o ON o.id = j.offering_id
    JOIN stream s ON s.id = j.stream_id
    JOIN term t ON t.id = s.term_id
    JOIN discipline d ON d.id = o.discipline_id
    LEFT JOIN practitioner_assignment a ON a.offering_id = j.offering_id
        AND a.group_id = j.group_id AND a.practitioner_id = p_actor
    WHERE a.practitioner_id IS NOT NULL
       OR EXISTS (SELECT FROM lecturer_assignment l
                  WHERE l.offering_id = j.offering_id AND l.lecturer_id = p_actor)
       OR EXISTS (SELECT FROM enrollment e
                  WHERE e.group_id = j.group_id AND e.student_id = p_actor)
    ORDER BY t.academic_year, t.semester, d.title, s.code, g.code
$$;

CREATE FUNCTION journal_rows(
    p_actor bigint, p_offering bigint DEFAULT NULL, p_group bigint DEFAULT NULL,
    p_student bigint DEFAULT NULL, p_lab integer DEFAULT NULL
) RETURNS TABLE (
    offering_id bigint, academic_year smallint, semester smallint, discipline text,
    group_id bigint, group_code text, student_id bigint, student_name text,
    lab_no integer, lab_title text, max_points numeric, points numeric,
    comment text, version integer, total_points numeric, stream_code text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
BEGIN
    RETURN QUERY
    WITH allowed AS (
        SELECT e.group_id, j.offering_id, e.student_id
        FROM enrollment AS e JOIN group_journal AS j USING (group_id)
        WHERE e.student_id = p_actor
        UNION
        SELECT a.group_id, a.offering_id, e.student_id
        FROM practitioner_assignment AS a JOIN enrollment AS e USING (group_id)
        WHERE a.practitioner_id = p_actor
        UNION
        SELECT j.group_id, j.offering_id, e.student_id
        FROM lecturer_assignment AS a
        JOIN group_journal AS j USING (offering_id)
        JOIN enrollment AS e USING (group_id)
        WHERE a.lecturer_id = p_actor
    ), cells AS (
        SELECT o.id AS oid, t.academic_year AS ay, t.semester AS sem, d.title AS dt, st.code AS sc,
               sg.id AS gid, sg.code AS gc, s.id AS sid, s.full_name AS sn,
               l.lab_no AS ln, l.title AS lt, l.max_points AS mp, g.points AS pts,
               g.comment AS note, coalesce(g.version, 0) AS ver,
               sum(g.points) OVER (PARTITION BY o.id, sg.id, s.id) AS total
        FROM allowed AS a
        JOIN offering AS o ON o.id = a.offering_id
        JOIN discipline AS d ON d.id = o.discipline_id
        JOIN stream AS st ON st.id = o.stream_id
        JOIN term AS t ON t.id = st.term_id
        JOIN study_group AS sg ON sg.id = a.group_id
        JOIN account AS s ON s.id = a.student_id
        JOIN lab_work AS l ON l.offering_id = o.id
        LEFT JOIN grade AS g ON (g.group_id, g.offering_id, g.student_id, g.lab_no) =
                                (sg.id, o.id, s.id, l.lab_no)
        WHERE (p_offering IS NULL OR o.id = p_offering)
          AND (p_group IS NULL OR sg.id = p_group)
          AND (p_student IS NULL OR s.id = p_student)
    )
    SELECT c.oid, c.ay, c.sem, c.dt, c.gid, c.gc, c.sid, c.sn,
           c.ln, c.lt, c.mp, c.pts, c.note, c.ver, coalesce(c.total, 0), c.sc
    FROM cells AS c
    WHERE p_lab IS NULL OR c.ln = p_lab
    ORDER BY c.ay, c.sem, c.dt, c.gc, c.sn, c.sid, c.ln;
END;
$$;

CREATE FUNCTION grade_changes(
    p_actor bigint, p_offering bigint, p_group bigint, p_student bigint, p_lab integer
) RETURNS SETOF grade_history
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
BEGIN
    IF NOT EXISTS (SELECT FROM journal_rows(p_actor, p_offering, p_group, p_student, p_lab)) THEN
        RAISE EXCEPTION 'No journal access' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY SELECT h.* FROM grade_history AS h
    WHERE (h.group_id, h.offering_id, h.student_id, h.lab_no) =
          (p_group, p_offering, p_student, p_lab)
    ORDER BY h.version DESC;
END;
$$;

CREATE PROCEDURE configure_group_journal(
    p_actor bigint, p_offering bigint, p_group bigint, p_practitioner bigint
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
DECLARE
    target_stream bigint;
BEGIN
    PERFORM 1 FROM account WHERE id = p_actor AND is_admin FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Administrator required' USING ERRCODE = '42501';
    END IF;
    SELECT o.stream_id INTO STRICT target_stream FROM offering AS o WHERE o.id = p_offering;
    INSERT INTO group_journal VALUES (p_group, p_offering, target_stream)
    ON CONFLICT (group_id, offering_id) DO NOTHING;
    INSERT INTO practitioner_assignment VALUES (p_group, p_offering, p_practitioner)
    ON CONFLICT (group_id, offering_id, practitioner_id) DO NOTHING;
END;
$$;

CREATE PROCEDURE assign_lecturer(p_actor bigint, p_offering bigint, p_lecturer bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
BEGIN
    PERFORM 1 FROM account WHERE id = p_actor AND is_admin FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Administrator required' USING ERRCODE = '42501';
    END IF;
    INSERT INTO lecturer_assignment VALUES (p_offering, p_lecturer)
    ON CONFLICT (offering_id, lecturer_id) DO NOTHING;
END;
$$;

CREATE PROCEDURE configure_lab(
    p_actor bigint, p_offering bigint, p_lab integer, p_title text, p_max_points numeric
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = journal, pg_catalog, pg_temp AS $$
BEGIN
    PERFORM 1 FROM account WHERE id = p_actor AND is_admin FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Administrator required' USING ERRCODE = '42501';
    END IF;
    IF p_max_points IS NULL OR p_max_points = 'NaN'::numeric
        OR p_max_points <> round(p_max_points, 2) THEN
        RAISE EXCEPTION 'Invalid lab limit' USING ERRCODE = '22023';
    END IF;
    INSERT INTO lab_work VALUES (p_offering, p_lab, p_title, p_max_points)
    ON CONFLICT (offering_id, lab_no) DO UPDATE
    SET title = EXCLUDED.title, max_points = EXCLUDED.max_points;
END;
$$;

REVOKE ALL ON SCHEMA journal FROM PUBLIC;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA journal FROM PUBLIC;
COMMIT;
