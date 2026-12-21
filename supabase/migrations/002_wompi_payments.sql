-- Migración de pagos reales con Wompi y ledger de tokens
-- Proyecto Supabase: rnwpbpcbwcqaiqrpjpoe

create table if not exists public.token_packages (
  tokens integer primary key,
  amount_cop integer not null check (amount_cop > 0),
  label text not null,
  active boolean not null default true
);

insert into public.token_packages (tokens, amount_cop, label) values
  (10, 15000, '10 tokens'),
  (25, 30000, '25 tokens'),
  (50, 55000, '50 tokens'),
  (100, 100000, '100 tokens · Popular'),
  (250, 225000, '250 tokens · Pro')
on conflict (tokens) do update set
  amount_cop = excluded.amount_cop,
  label = excluded.label,
  active = excluded.active;

create table if not exists public.payment_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete set null,
  demo_user_ref text not null default '',
  package_tokens integer not null references public.token_packages(tokens),
  amount_in_cents bigint not null check (amount_in_cents > 0),
  reference text not null unique,
  status text not null default 'PENDING'
    check (status in ('PENDING', 'APPROVED', 'DECLINED', 'VOIDED', 'ERROR')),
  wompi_transaction_id text,
  payment_method text,
  created_at timestamptz not null default now(),
  approved_at timestamptz
);

create table if not exists public.token_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  demo_user_ref text not null default '',
  order_id uuid unique references public.payment_orders(id) on delete set null,
  delta integer not null,
  reason text not null,
  created_at timestamptz not null default now()
);

alter table public.token_packages enable row level security;
alter table public.payment_orders enable row level security;
alter table public.token_ledger enable row level security;

create policy "token_packages_read_all" on public.token_packages
  for select using (true);

create policy "payment_orders_select_own" on public.payment_orders
  for select using (auth.uid() = user_id);

create policy "token_ledger_select_own" on public.token_ledger
  for select using (auth.uid() = user_id);
