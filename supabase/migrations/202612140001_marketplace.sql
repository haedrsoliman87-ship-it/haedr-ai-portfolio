-- HAEDR AI marketplace schema
-- Run once in Supabase SQL Editor. Safe to re-run.

create table if not exists public.marketplace_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  account_type text not null default 'client' check (account_type in ('client','freelancer')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.marketplace_services (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 2 and 120),
  category text not null,
  description text not null check (char_length(description) between 5 and 5000),
  price numeric(12,2) not null check (price >= 0),
  currency text not null default 'USD' check (currency ~ '^[A-Z]{3}$'),
  delivery_days integer not null default 3 check (delivery_days between 1 and 365),
  status text not null default 'active' check (status in ('active','paused','removed')),
  created_at timestamptz not null default now()
);

create table if not exists public.marketplace_products (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 2 and 120),
  description text not null check (char_length(description) between 5 and 3000),
  price numeric(12,2) not null check (price >= 0),
  image_url text,
  currency text not null default 'USD' check (currency ~ '^[A-Z]{3}$'),
  seller_country text not null,
  status text not null default 'active' check (status in ('active','paused','removed')),
  created_at timestamptz not null default now()
);

create table if not exists public.marketplace_requests (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.marketplace_services(id) on delete cascade,
  client_id uuid not null references auth.users(id) on delete cascade,
  freelancer_id uuid not null references auth.users(id) on delete cascade,
  details text not null check (char_length(details) between 1 and 5000),
  status text not null default 'pending' check (status in ('pending','accepted','declined','completed','cancelled')),
  created_at timestamptz not null default now(),
  check (client_id <> freelancer_id)
);

create table if not exists public.marketplace_product_orders (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.marketplace_products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  quantity integer not null check (quantity between 1 and 99),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  currency text not null default 'USD' check (currency ~ '^[A-Z]{3}$'),
  status text not null default 'requested' check (status in ('requested','accepted','rejected','fulfilled','cancelled')),
  created_at timestamptz not null default now(),
  check (buyer_id <> seller_id)
);

create index if not exists marketplace_services_active_created_idx on public.marketplace_services(status, created_at desc);
create index if not exists marketplace_products_active_created_idx on public.marketplace_products(status, created_at desc);
create index if not exists marketplace_requests_client_idx on public.marketplace_requests(client_id, created_at desc);
create index if not exists marketplace_requests_freelancer_idx on public.marketplace_requests(freelancer_id, created_at desc);
create index if not exists marketplace_orders_buyer_idx on public.marketplace_product_orders(buyer_id, created_at desc);
create index if not exists marketplace_orders_seller_idx on public.marketplace_product_orders(seller_id, created_at desc);

alter table public.marketplace_profiles enable row level security;
alter table public.marketplace_services enable row level security;
alter table public.marketplace_products enable row level security;
alter table public.marketplace_requests enable row level security;
alter table public.marketplace_product_orders enable row level security;

drop policy if exists "profiles_read_authenticated" on public.marketplace_profiles;
create policy "profiles_read_authenticated" on public.marketplace_profiles for select to authenticated using (true);
drop policy if exists "profiles_insert_self" on public.marketplace_profiles;
create policy "profiles_insert_self" on public.marketplace_profiles for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "profiles_update_self" on public.marketplace_profiles;
create policy "profiles_update_self" on public.marketplace_profiles for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "services_read_authenticated" on public.marketplace_services;
create policy "services_read_authenticated" on public.marketplace_services for select to authenticated using (status = 'active' or owner_id = auth.uid());
drop policy if exists "services_insert_owner" on public.marketplace_services;
create policy "services_insert_owner" on public.marketplace_services for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "services_update_owner" on public.marketplace_services;
create policy "services_update_owner" on public.marketplace_services for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "services_delete_owner" on public.marketplace_services;
create policy "services_delete_owner" on public.marketplace_services for delete to authenticated using (owner_id = auth.uid());

drop policy if exists "products_read_authenticated" on public.marketplace_products;
create policy "products_read_authenticated" on public.marketplace_products for select to authenticated using (status = 'active' or owner_id = auth.uid());
drop policy if exists "products_insert_owner" on public.marketplace_products;
create policy "products_insert_owner" on public.marketplace_products for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "products_update_owner" on public.marketplace_products;
create policy "products_update_owner" on public.marketplace_products for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "products_delete_owner" on public.marketplace_products;
create policy "products_delete_owner" on public.marketplace_products for delete to authenticated using (owner_id = auth.uid());

drop policy if exists "requests_read_participants" on public.marketplace_requests;
create policy "requests_read_participants" on public.marketplace_requests for select to authenticated using (client_id = auth.uid() or freelancer_id = auth.uid());
drop policy if exists "requests_create_client" on public.marketplace_requests;
create policy "requests_create_client" on public.marketplace_requests for insert to authenticated with check (
  client_id = auth.uid()
  and exists (
    select 1 from public.marketplace_services s
    where s.id = service_id and s.owner_id = freelancer_id and s.status = 'active'
  )
);
drop policy if exists "requests_update_freelancer_status" on public.marketplace_requests;
create policy "requests_update_freelancer_status" on public.marketplace_requests for update to authenticated using (freelancer_id = auth.uid()) with check (freelancer_id = auth.uid());

drop policy if exists "orders_read_participants" on public.marketplace_product_orders;
create policy "orders_read_participants" on public.marketplace_product_orders for select to authenticated using (buyer_id = auth.uid() or seller_id = auth.uid());
drop policy if exists "orders_create_buyer" on public.marketplace_product_orders;
create policy "orders_create_buyer" on public.marketplace_product_orders for insert to authenticated with check (
  buyer_id = auth.uid()
  and exists (
    select 1 from public.marketplace_products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'active'
      and p.price = unit_price and p.currency = currency
  )
);
drop policy if exists "orders_update_seller_status" on public.marketplace_product_orders;
create policy "orders_update_seller_status" on public.marketplace_product_orders for update to authenticated using (seller_id = auth.uid()) with check (seller_id = auth.uid());

-- The app only changes status fields on requests/orders; prevent changing ownership or prices.
revoke update on public.marketplace_requests from authenticated;
grant update(status) on public.marketplace_requests to authenticated;
revoke update on public.marketplace_product_orders from authenticated;
grant update(status) on public.marketplace_product_orders to authenticated;

grant select, insert, update on public.marketplace_profiles to authenticated;
grant select, insert, update, delete on public.marketplace_services to authenticated;
grant select, insert, update, delete on public.marketplace_products to authenticated;
grant select, insert on public.marketplace_requests to authenticated;
grant select, insert on public.marketplace_product_orders to authenticated;


-- Role integrity: users choose a role at registration, but cannot later
-- change it through profile updates or write into another role's features.
create or replace function public.prevent_profile_role_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.account_type is distinct from old.account_type then
    raise exception 'Account type cannot be changed after registration';
  end if;
  return new;
end;
$$;

drop trigger if exists marketplace_profile_role_immutable on public.marketplace_profiles;
create trigger marketplace_profile_role_immutable
before update on public.marketplace_profiles
for each row execute function public.prevent_profile_role_change();

create or replace function public.enforce_marketplace_roles()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text;
  owner_role text;
begin
  if tg_table_name = 'marketplace_services' then
    select p.account_type into actor_role
    from public.marketplace_profiles p where p.user_id = auth.uid();
    if actor_role is distinct from 'freelancer' or new.owner_id is distinct from auth.uid() then
      raise exception 'Only the signed-in freelancer can publish a service';
    end if;
  elsif tg_table_name = 'marketplace_products' then
    select p.account_type into actor_role
    from public.marketplace_profiles p where p.user_id = auth.uid();
    if actor_role is distinct from 'client' or new.owner_id is distinct from auth.uid() then
      raise exception 'Only the signed-in project owner can publish a product';
    end if;
  elsif tg_table_name = 'marketplace_requests' then
    select p.account_type into actor_role
    from public.marketplace_profiles p where p.user_id = auth.uid();
    select p.account_type into owner_role
    from public.marketplace_profiles p where p.user_id = new.freelancer_id;
    if actor_role is distinct from 'client'
       or owner_role is distinct from 'freelancer'
       or new.client_id is distinct from auth.uid() then
      raise exception 'Only a project owner can request a freelancer service';
    end if;
  elsif tg_table_name = 'marketplace_product_orders' then
    select p.account_type into actor_role
    from public.marketplace_profiles p where p.user_id = auth.uid();
    select p.account_type into owner_role
    from public.marketplace_profiles p where p.user_id = new.seller_id;
    if actor_role is distinct from 'client'
       or owner_role is distinct from 'client'
       or new.buyer_id is distinct from auth.uid() then
      raise exception 'Only a signed-in buyer can order another project owner product';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists marketplace_service_role_guard on public.marketplace_services;
create trigger marketplace_service_role_guard
before insert or update on public.marketplace_services
for each row execute function public.enforce_marketplace_roles();

drop trigger if exists marketplace_product_role_guard on public.marketplace_products;
create trigger marketplace_product_role_guard
before insert or update on public.marketplace_products
for each row execute function public.enforce_marketplace_roles();

drop trigger if exists marketplace_request_role_guard on public.marketplace_requests;
create trigger marketplace_request_role_guard
before insert or update on public.marketplace_requests
for each row execute function public.enforce_marketplace_roles();

drop trigger if exists marketplace_order_role_guard on public.marketplace_product_orders;
create trigger marketplace_order_role_guard
before insert or update on public.marketplace_product_orders
for each row execute function public.enforce_marketplace_roles();
