-- HAEDR AI Marketplace schema
-- Run this entire file once in Supabase SQL Editor.
-- Uses the existing public.is_manager() function for manager-only moderation.

create table if not exists public.marketplace_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'مستخدم جديد',
  account_type text not null default 'client' check (account_type in ('freelancer','client')),
  bio text,
  created_at timestamptz not null default now()
);

create table if not exists public.marketplace_services (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 4 and 120),
  category text not null,
  description text not null check (char_length(description) between 10 and 3000),
  price numeric(12,2) not null default 0 check (price >= 0),
  delivery_days integer not null default 3 check (delivery_days between 1 and 365),
  status text not null default 'active' check (status in ('active','paused','removed')),
  created_at timestamptz not null default now()
);

create table if not exists public.marketplace_requests (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.marketplace_services(id) on delete cascade,
  client_id uuid not null references auth.users(id) on delete cascade,
  freelancer_id uuid not null references auth.users(id) on delete cascade,
  details text not null check (char_length(details) between 5 and 3000),
  status text not null default 'pending' check (status in ('pending','accepted','declined','completed')),
  created_at timestamptz not null default now()
);

alter table public.marketplace_profiles enable row level security;
alter table public.marketplace_services enable row level security;
alter table public.marketplace_requests enable row level security;

revoke all on public.marketplace_profiles from anon;
grant select, insert, update on public.marketplace_profiles to authenticated;
grant insert, update on public.marketplace_profiles to authenticated;
revoke all on public.marketplace_services from anon;
grant select, insert, update, delete on public.marketplace_services to authenticated;
grant insert, update, delete on public.marketplace_services to authenticated;
grant select, insert, update on public.marketplace_requests to authenticated;

drop policy if exists "Public can view marketplace profiles" on public.marketplace_profiles;
drop policy if exists "Users can view own marketplace profile" on public.marketplace_profiles;
create policy "Users can view own marketplace profile" on public.marketplace_profiles
for select to authenticated using (user_id = (select auth.uid()) or public.is_manager());
drop policy if exists "Users can create own marketplace profile" on public.marketplace_profiles;
create policy "Users can create own marketplace profile" on public.marketplace_profiles
for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists "Users can update own marketplace profile" on public.marketplace_profiles;
create policy "Users can update own marketplace profile" on public.marketplace_profiles
for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

drop policy if exists "Public view active services and owners view own" on public.marketplace_services;
drop policy if exists "Signed-in users view active services" on public.marketplace_services;
create policy "Signed-in users view active services" on public.marketplace_services
for select to authenticated using (status = 'active' or owner_id = (select auth.uid()) or public.is_manager());
drop policy if exists "Freelancers create own services" on public.marketplace_services;
create policy "Freelancers create own services" on public.marketplace_services
for insert to authenticated with check (
  owner_id = (select auth.uid())
  and exists (select 1 from public.marketplace_profiles p where p.user_id = (select auth.uid()) and p.account_type = 'freelancer')
);
drop policy if exists "Owners or manager update services" on public.marketplace_services;
create policy "Owners or manager update services" on public.marketplace_services
for update to authenticated using (owner_id = (select auth.uid()) or public.is_manager())
with check (owner_id = (select auth.uid()) or public.is_manager());
drop policy if exists "Owners or manager delete services" on public.marketplace_services;
create policy "Owners or manager delete services" on public.marketplace_services
for delete to authenticated using (owner_id = (select auth.uid()) or public.is_manager());

drop policy if exists "Participants and manager view requests" on public.marketplace_requests;
create policy "Participants and manager view requests" on public.marketplace_requests
for select to authenticated using (client_id = (select auth.uid()) or freelancer_id = (select auth.uid()) or public.is_manager());
drop policy if exists "Clients create requests for active services" on public.marketplace_requests;
create policy "Clients create requests for active services" on public.marketplace_requests
for insert to authenticated with check (
  client_id = (select auth.uid())
  and client_id <> freelancer_id
  and exists (
    select 1 from public.marketplace_services s
    where s.id = service_id and s.owner_id = freelancer_id and s.status = 'active'
  )
);
drop policy if exists "Freelancer or manager update request status" on public.marketplace_requests;
create policy "Freelancer or manager update request status" on public.marketplace_requests
for update to authenticated using (freelancer_id = (select auth.uid()) or public.is_manager())
with check (freelancer_id = (select auth.uid()) or public.is_manager());

-- Create a marketplace profile for each new Auth user.
create or replace function public.create_marketplace_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.marketplace_profiles (user_id, display_name, account_type)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'display_name',''), 'مستخدم جديد'),
    case when new.raw_user_meta_data->>'account_type' = 'freelancer' then 'freelancer' else 'client' end
  )
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_marketplace on auth.users;
create trigger on_auth_user_created_marketplace
after insert on auth.users
for each row execute procedure public.create_marketplace_profile();


-- Products published by business-owner accounts. Visible only to signed-in users.
create table if not exists public.marketplace_products (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 2 and 120),
  description text not null check (char_length(description) between 5 and 3000),
  price numeric(12,2) not null default 0 check (price >= 0),
  image_url text,
  status text not null default 'active' check (status in ('active','paused','removed')),
  created_at timestamptz not null default now()
);
alter table public.marketplace_products enable row level security;
revoke all on public.marketplace_products from anon;
grant select, insert, update, delete on public.marketplace_products to authenticated;

drop policy if exists "Signed-in users view active products" on public.marketplace_products;
create policy "Signed-in users view active products" on public.marketplace_products
for select to authenticated using (status = 'active' or owner_id = (select auth.uid()) or public.is_manager());
drop policy if exists "Business owners create own products" on public.marketplace_products;
create policy "Business owners create own products" on public.marketplace_products
for insert to authenticated with check (
  owner_id = (select auth.uid())
  and exists (select 1 from public.marketplace_profiles p where p.user_id = (select auth.uid()) and p.account_type = 'client')
);
drop policy if exists "Owners or manager update products" on public.marketplace_products;
create policy "Owners or manager update products" on public.marketplace_products
for update to authenticated using (owner_id = (select auth.uid()) or public.is_manager())
with check (owner_id = (select auth.uid()) or public.is_manager());
drop policy if exists "Owners or manager delete products" on public.marketplace_products;
create policy "Owners or manager delete products" on public.marketplace_products
for delete to authenticated using (owner_id = (select auth.uid()) or public.is_manager());


-- International listing fields and buyer-to-seller purchase requests.
alter table public.marketplace_products
  add column if not exists currency text not null default 'USD',
  add column if not exists seller_country text not null default 'Not specified';

alter table public.marketplace_products
  drop constraint if exists marketplace_products_currency_check;
alter table public.marketplace_products
  add constraint marketplace_products_currency_check
  check (currency ~ '^[A-Z]{3}$');

create table if not exists public.marketplace_product_orders (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.marketplace_products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  quantity integer not null check (quantity between 1 and 99),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  currency text not null check (currency in ('USD','EUR','GBP','TRY','AED','SAR')),
  status text not null default 'requested'
    check (status in ('requested','accepted','rejected','fulfilled','cancelled')),
  created_at timestamptz not null default now(),
  constraint marketplace_product_orders_different_users check (buyer_id <> seller_id)
);

alter table public.marketplace_product_orders
  drop constraint if exists marketplace_product_orders_currency_check;
alter table public.marketplace_product_orders
  add constraint marketplace_product_orders_currency_check
  check (currency ~ '^[A-Z]{3}$');

alter table public.marketplace_product_orders enable row level security;
revoke all on public.marketplace_product_orders from anon;
grant select, insert, update on public.marketplace_product_orders to authenticated;

drop policy if exists "Buyer or seller view product orders" on public.marketplace_product_orders;
create policy "Buyer or seller view product orders" on public.marketplace_product_orders
for select to authenticated
using (buyer_id = (select auth.uid()) or seller_id = (select auth.uid()) or public.is_manager());

drop policy if exists "Buyers create product purchase requests" on public.marketplace_product_orders;
create policy "Buyers create product purchase requests" on public.marketplace_product_orders
for insert to authenticated
with check (
  buyer_id = (select auth.uid())
  and status = 'requested'
  and exists (
    select 1 from public.marketplace_products p
    where p.id = product_id
      and p.owner_id = seller_id
      and p.status = 'active'
      and p.price = unit_price
      and p.currency = currency
  )
);

drop policy if exists "Sellers update their product orders" on public.marketplace_product_orders;
create policy "Sellers update their product orders" on public.marketplace_product_orders
for update to authenticated
using (seller_id = (select auth.uid()) or public.is_manager())
with check (seller_id = (select auth.uid()) or public.is_manager());

create index if not exists marketplace_product_orders_buyer_created_idx
  on public.marketplace_product_orders (buyer_id, created_at desc);
create index if not exists marketplace_product_orders_seller_created_idx
  on public.marketplace_product_orders (seller_id, created_at desc);
);

create table if not exists public.marketplace_product_orders (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.marketplace_products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  quantity integer not null check (quantity between 1 and 99),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  currency text not null check (currency ~ '^[A-Z]{3},
  status text not null default 'requested'
    check (status in ('requested','accepted','rejected','fulfilled','cancelled')),
  created_at timestamptz not null default now(),
  constraint marketplace_product_orders_different_users check (buyer_id <> seller_id)
);

alter table public.marketplace_product_orders enable row level security;
revoke all on public.marketplace_product_orders from anon;
grant select, insert, update on public.marketplace_product_orders to authenticated;

drop policy if exists "Buyer or seller view product orders" on public.marketplace_product_orders;
create policy "Buyer or seller view product orders" on public.marketplace_product_orders
for select to authenticated
using (buyer_id = (select auth.uid()) or seller_id = (select auth.uid()) or public.is_manager());

drop policy if exists "Buyers create product purchase requests" on public.marketplace_product_orders;
create policy "Buyers create product purchase requests" on public.marketplace_product_orders
for insert to authenticated
with check (
  buyer_id = (select auth.uid())
  and status = 'requested'
  and exists (
    select 1 from public.marketplace_products p
    where p.id = product_id
      and p.owner_id = seller_id
      and p.status = 'active'
      and p.price = unit_price
      and p.currency = currency
  )
);

drop policy if exists "Sellers update their product orders" on public.marketplace_product_orders;
create policy "Sellers update their product orders" on public.marketplace_product_orders
for update to authenticated
using (seller_id = (select auth.uid()) or public.is_manager())
with check (seller_id = (select auth.uid()) or public.is_manager());

create index if not exists marketplace_product_orders_buyer_created_idx
  on public.marketplace_product_orders (buyer_id, created_at desc);
create index if not exists marketplace_product_orders_seller_created_idx
  on public.marketplace_product_orders (seller_id, created_at desc);
),
  status text not null default 'requested'
    check (status in ('requested','accepted','rejected','fulfilled','cancelled')),
  created_at timestamptz not null default now(),
  constraint marketplace_product_orders_different_users check (buyer_id <> seller_id)
);

alter table public.marketplace_product_orders enable row level security;
revoke all on public.marketplace_product_orders from anon;
grant select, insert, update on public.marketplace_product_orders to authenticated;

drop policy if exists "Buyer or seller view product orders" on public.marketplace_product_orders;
create policy "Buyer or seller view product orders" on public.marketplace_product_orders
for select to authenticated
using (buyer_id = (select auth.uid()) or seller_id = (select auth.uid()) or public.is_manager());

drop policy if exists "Buyers create product purchase requests" on public.marketplace_product_orders;
create policy "Buyers create product purchase requests" on public.marketplace_product_orders
for insert to authenticated
with check (
  buyer_id = (select auth.uid())
  and status = 'requested'
  and exists (
    select 1 from public.marketplace_products p
    where p.id = product_id
      and p.owner_id = seller_id
      and p.status = 'active'
      and p.price = unit_price
      and p.currency = currency
  )
);

drop policy if exists "Sellers update their product orders" on public.marketplace_product_orders;
create policy "Sellers update their product orders" on public.marketplace_product_orders
for update to authenticated
using (seller_id = (select auth.uid()) or public.is_manager())
with check (seller_id = (select auth.uid()) or public.is_manager());

create index if not exists marketplace_product_orders_buyer_created_idx
  on public.marketplace_product_orders (buyer_id, created_at desc);
create index if not exists marketplace_product_orders_seller_created_idx
  on public.marketplace_product_orders (seller_id, created_at desc);
