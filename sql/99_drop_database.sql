\set ON_ERROR_STOP on
\if :{?stage2_db}
\else
  \set stage2_db lms_journal_stage2
\endif
\if :{?confirm_drop}
  SELECT format('DROP DATABASE IF EXISTS %I', :'stage2_db')
  WHERE :'confirm_drop' = :'stage2_db'
    AND :'stage2_db' NOT IN ('postgres', 'template0', 'template1', current_database())
  \gexec
\else
  \echo 'Pass -v confirm_drop=<database> and connect to a different database.'
\endif
