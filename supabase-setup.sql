-- Al Muhajer POS · Supabase setup
-- Paste all of this into Supabase → SQL Editor → New query → Run. Safe to run more than once.

-- 1. Who counts as staff: a login ending in @almuhajer.staff AND marked as staff by you (step 6 below).
--    Someone who signs up by themselves is never staff, even with a look-alike email.
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public, auth as $$
  select exists (
    select 1 from auth.users u
    where u.id = auth.uid()
      and u.email like '%@almuhajer.staff'
      and coalesce(u.raw_app_meta_data ->> 'staff', '') = 'true'
  )
$$;
revoke all on function public.is_staff() from public, anon;
grant execute on function public.is_staff() to authenticated;

-- 2. All POS data (orders, menu, drivers, purchases, log...) as one row per item
create table if not exists public.pos_docs (
  kind text not null,
  id text not null,
  data jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (kind, id)
);
create index if not exists pos_docs_updated on public.pos_docs (updated_at);

create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at = now(); return new; end $$;
drop trigger if exists pos_docs_touch on public.pos_docs;
create trigger pos_docs_touch before insert or update on public.pos_docs
for each row execute function public.touch_updated_at();

alter table public.pos_docs enable row level security;
drop policy if exists "staff read" on public.pos_docs;
drop policy if exists "staff write" on public.pos_docs;
drop policy if exists "staff update" on public.pos_docs;
drop policy if exists "staff delete" on public.pos_docs;
drop policy if exists "public menu" on public.pos_docs;
create policy "staff read"   on public.pos_docs for select to authenticated using ((select public.is_staff()));
create policy "staff write"  on public.pos_docs for insert to authenticated with check ((select public.is_staff()));
create policy "staff update" on public.pos_docs for update to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));
create policy "staff delete" on public.pos_docs for delete to authenticated using ((select public.is_staff()));
-- the website may read ONLY the menu (prices and sold-out), nothing else
create policy "public menu"  on public.pos_docs for select to anon using (kind = 'menu');

revoke all on public.pos_docs from anon;
grant select on public.pos_docs to anon;
grant select, insert, update, delete on public.pos_docs to authenticated;

-- 3. Orders from the website (customers can only add, never read)
create table if not exists public.web_orders (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  data jsonb not null check (octet_length(data::text) < 20000),
  processed boolean not null default false
);
alter table public.web_orders enable row level security;
drop policy if exists "anyone can order" on public.web_orders;
drop policy if exists "staff read web" on public.web_orders;
drop policy if exists "staff update web" on public.web_orders;
create policy "anyone can order" on public.web_orders for insert to anon, authenticated with check (processed = false);
create policy "staff read web"   on public.web_orders for select to authenticated using ((select public.is_staff()));
create policy "staff update web" on public.web_orders for update to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));

-- the server sets the time and id itself, and stops floods (max 20 website orders per minute)
create or replace function public.web_order_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.web_orders where created_at > now() - interval '1 minute') >= 20 then
    raise exception 'Too many orders right now, please try again in a minute';
  end if;
  new.id := gen_random_uuid();
  new.created_at := now();
  new.processed := false;
  return new;
end $$;
drop trigger if exists web_orders_guard on public.web_orders;
create trigger web_orders_guard before insert on public.web_orders
for each row execute function public.web_order_guard();

revoke all on public.web_orders from anon;
grant insert on public.web_orders to anon;
grant select, insert, update on public.web_orders to authenticated;

-- 4. Order numbers shared by all devices
create sequence if not exists public.order_no_seq start 1001;

create or replace function public.next_order_no() returns bigint
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'not allowed'; end if;
  return nextval('public.order_no_seq');
end $$;

create or replace function public.ensure_min_order_no(n bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'not allowed'; end if;
  if n > (select last_value from public.order_no_seq) + 100000 then raise exception 'number too large'; end if;
  if (select last_value from public.order_no_seq) < n then
    perform setval('public.order_no_seq', n);
  end if;
end $$;

revoke all on function public.next_order_no() from public, anon;
revoke all on function public.ensure_min_order_no(bigint) from public, anon;
grant execute on function public.next_order_no() to authenticated;
grant execute on function public.ensure_min_order_no(bigint) to authenticated;

-- 5. Live updates between devices
do $$ begin
  begin alter publication supabase_realtime add table public.pos_docs; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.web_orders; exception when duplicate_object then null; end;
end $$;

-- 6. Mark the POS login as staff (run again whenever you add another @almuhajer.staff login)
update auth.users
set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"staff": true}'::jsonb
where email like '%@almuhajer.staff';
