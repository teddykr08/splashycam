-- Host discount codes (HOST_CODES flag). NOT APPLIED YET. Run in the Supabase SQL editor
-- BEFORE this code ships: the order webhook writes the new orders columns.

-- Each host can have one Shopify discount code (uppercase, e.g. MVHASSASSIN2027),
-- created from /admin. shopify_discount_id is the Shopify GID, for later edits.
alter table public.hosts
  add column discount_code       text check (discount_code ~ '^[A-Z0-9_-]{2,30}$'),
  add column shopify_discount_id text;
create unique index hosts_discount_code_unique on public.hosts (discount_code);

-- How an order was credited to its host: their link, their code, or both
-- (one sale either way). discount_code is the first code used on the order.
alter table public.orders
  add column attributed_by text check (attributed_by in ('link', 'code', 'both')),
  add column discount_code text;
