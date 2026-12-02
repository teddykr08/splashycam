-- Simple rep tracking: vanity links (splashycam.shop/<slug>) with a visit count.
-- Safe to run on live data: adds columns/an index/a function and relaxes one
-- NOT NULL. Nothing is dropped or rewritten.

-- Reps are added in /admin with just name, school, slug and code: no email.
alter table public.hosts alter column email drop not null;

-- slug: the vanity link, lowercase ("ontario" → splashycam.shop/ontario).
-- link_visits: how many times that link was opened (link-preview bots excluded in the app).
alter table public.hosts
  add column slug        text check (slug ~ '^[a-z0-9-]{2,40}$'),
  add column link_visits integer not null default 0 check (link_visits >= 0);
create unique index hosts_slug_unique on public.hosts (slug);

-- One round trip per visit: count it and return the rep's host code (null if no
-- such slug). Atomic, so two visits at once both count. Server only.
create function public.count_link_visit(p_slug text)
returns text
language sql
volatile
set search_path = ''
as $$
  update public.hosts set link_visits = link_visits + 1 where slug = p_slug returning code;
$$;
revoke execute on function public.count_link_visit(text) from public, anon, authenticated;
grant execute on function public.count_link_visit(text) to service_role;
