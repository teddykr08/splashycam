-- Depop: the listing link (settings) and who tapped through to it (depop_taps).
-- Depop sales are typed in on /admin and saved in orders with shopify_order_id = 'depop-<uuid>'.
create table if not exists public.settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);
alter table public.settings enable row level security;
revoke all on public.settings from anon, authenticated;

create table if not exists public.depop_taps (
  id uuid primary key default gen_random_uuid(),
  host_id uuid references public.hosts(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.depop_taps enable row level security;
revoke all on public.depop_taps from anon, authenticated;
create index if not exists depop_taps_host_id_idx on public.depop_taps (host_id);
