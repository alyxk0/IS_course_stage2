\set ON_ERROR_STOP on
\if :{?stage2_db}
\else
  \set stage2_db lms_journal_stage2
\endif
SELECT format('CREATE DATABASE %I', :'stage2_db')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'stage2_db')
\gexec
