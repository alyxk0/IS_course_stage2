\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO journal, pg_catalog;
INSERT INTO account (lms_subject, full_name, is_admin) VALUES
    ('demo-admin', 'Демо Администратор', true),
    ('demo-lecturer', 'Демо Лектор', false),
    ('demo-practice-a', 'Демо Практик А', false),
    ('demo-practice-b', 'Демо Практик Б', false),
    ('demo-student-a', 'Демо Студент А', false),
    ('demo-student-b', 'Демо Студент Б', false),
    ('demo-student-c', 'Демо Студент В', false),
    ('demo-outsider', 'Демо Пользователь без назначения', false);
INSERT INTO term (academic_year, semester) VALUES (2026, 1), (2026, 2);
INSERT INTO discipline (code, title) VALUES ('IS', 'Информационные системы'), ('DB', 'Базы данных');
INSERT INTO stream (term_id, code) VALUES (1, 'DEMO-1'), (2, 'DEMO-1');
INSERT INTO study_group (stream_id, code) VALUES (1, 'DEMO-A'), (1, 'DEMO-B'), (2, 'DEMO-A');
INSERT INTO enrollment VALUES (1,5), (1,6), (2,7), (3,5);
INSERT INTO offering (discipline_id, stream_id) VALUES (1,1), (2,1), (1,2);
CALL assign_lecturer(1,1,2);
CALL assign_lecturer(1,2,3);
CALL configure_group_journal(1,1,1,3);
CALL configure_group_journal(1,1,2,4);
CALL configure_group_journal(1,2,1,4);
CALL configure_group_journal(1,3,3,4);
CALL configure_lab(1,1,1,'ER-модель',10);
CALL configure_lab(1,1,2,'Запросы PostgreSQL',20);
CALL configure_lab(1,2,1,'Нормализация',15);
CALL configure_lab(1,3,1,'Проектирование',10);
CALL set_grade(3,1,1,5,1,7.50,'Первая защита',0);
CALL set_grade(3,1,1,5,1,8.50,'После доработки',1);
CALL set_grade(3,1,1,6,1,0,NULL,0);
CALL set_grade(4,1,2,7,1,10,NULL,0);
CALL set_grade(4,2,1,5,1,12,NULL,0);
COMMIT;
