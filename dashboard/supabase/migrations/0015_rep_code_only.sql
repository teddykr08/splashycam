-- Adding a rep takes just a code (and optionally an Instagram username).
-- name was the last required person field (school and email already allow null).
alter table public.hosts alter column name drop not null;

-- The slug follows the code (ONTARIO → ontario) until someone edits the slug
-- by hand; then it stays put when the code changes.
alter table public.hosts add column slug_custom boolean not null default false;
