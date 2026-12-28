# Электронные журналы лабораторных работ в LMS

Курсовая работа по информационным системам, этап 2. Коробов Алексей и Львова Елизавета, P3313.

[Отчёт PDF](Этап2.pdf) · [Отчёт Word](Этап2.docx) · [ER-модель](diagrams/er.svg) · [Даталогическая схема](diagrams/relational.svg) · [Анализ индексов](index-results.txt)

Фрагменты ER-модели: [контекст](diagrams/er-context.svg), [назначения](diagrams/er-access.svg), [оценки](diagrams/er-grades.svg), [связь M:N](diagrams/er-many.svg).

## Запуск PostgreSQL 16

```sh
docker compose up -d --wait
docker compose exec -T db psql -X -U postgres -d postgres -f /stage2/00_create_database.sql
docker compose exec -T db psql -X -U postgres -d lms_journal_stage2 -f /stage2/01_schema.sql -f /stage2/02_routines.sql -f /stage2/03_seed.sql
docker compose exec -T db psql -X -U postgres -d lms_journal_stage2 -f /stage2/04_verify.sql -f /stage2/05_demo.sql
```

Анализ планов запросов:

```sh
docker compose exec -T db psql -X -U postgres -d lms_journal_stage2 -f /stage2/06_index_analysis.sql
```

Удаление отдельной демонстрационной базы:

```sh
docker compose exec -T db psql -X -U postgres -d postgres -v confirm_drop=lms_journal_stage2 -f /stage2/99_drop_database.sql
```

На сервере с уже выделенной БД выполните скрипты 01–05 в этой БД через psql. Скрипты 00 и 99 предназначены для отдельной демонстрационной базы.
