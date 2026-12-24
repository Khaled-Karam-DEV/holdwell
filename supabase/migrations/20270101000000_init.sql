-- Holdwell: one time, one person, one customer.
-- Everyone reads and writes through the functions below. An error's message is always a code from src/data/types.ts.

-- Nothing made from here on can be run by anybody until it is granted.
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon, authenticated, service_role;

create extension if not exists btree_gist with schema extensions;

-- Helpers. The API doesn't expose this schema, and nobody is granted anything in it.
create schema private;
revoke all on schema private from public;

create type public.booking_status as enum
  ('held', 'booked', 'came', 'missed', 'handed_back', 'cancelled', 'expired', 'blocked');
create type public.deposit_state as enum ('none', 'due', 'paid', 'returned', 'kept');


-- Tables. Money is whole piastres.

create table public.shops (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,38}[a-z0-9]$'),
  owner_id uuid references auth.users on delete set null,
  name_en text not null,
  name_ar text not null,
  about_en text not null default '',
  about_ar text not null default '',
  -- An unknown zone raises an error here, not later in the middle of a booking.
  timezone text not null check ((timestamptz '2027-01-01 00:00+00' at time zone timezone) is not null),
  hand_back_hours int not null default 24 check (hand_back_hours between 0 and 720),
  step_min int not null default 30 check (step_min between 5 and 240),
  hold_min int not null default 10 check (hold_min between 1 and 60),
  days_ahead int not null default 14 check (days_ahead between 0 and 730),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  -- True lets confirm_key mark a deposit as paid with no money moving. Never on for a real shop.
  test_payments boolean not null default false,
  version int not null default 1
);

-- unique (shop_id, id) is what lets a child row prove it belongs to the same shop.
create table public.services (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops on delete cascade,
  name_en text not null,
  name_ar text not null,
  minutes int not null check (minutes between 5 and 1440),
  price int not null,
  deposit int not null default 0,
  sort int not null default 0,
  version int not null default 1,
  unique (shop_id, id),
  check (0 <= deposit and deposit <= price)
);

create table public.people (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops on delete cascade,
  name_en text not null,
  name_ar text not null,
  tone int not null default 0 check (tone between 0 and 3),
  sort int not null default 0,
  unique (shop_id, id)
);

create table public.person_services (
  shop_id uuid not null,
  person_id uuid not null,
  service_id uuid not null,
  primary key (person_id, service_id),
  foreign key (shop_id, person_id) references public.people (shop_id, id) on delete cascade,
  foreign key (shop_id, service_id) references public.services (shop_id, id) on delete cascade
);

-- Wall clock minutes from midnight. Two rows on one day make a break between them.
create table public.hours (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null,
  person_id uuid not null,
  weekday int not null check (weekday between 0 and 6), -- 0 is Sunday
  from_min int not null,
  to_min int not null,
  foreign key (shop_id, person_id) references public.people (shop_id, id) on delete cascade,
  check (0 <= from_min and from_min < to_min and to_min <= 1440),
  constraint hours_no_overlap exclude using gist
    (person_id with =, weekday with =, int4range(from_min, to_min, '[)') with &&)
);

create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops,
  service_id uuid,
  person_id uuid not null,
  customer_id uuid references auth.users on delete set null, -- null when the desk made it, or the account is gone
  by_desk boolean not null default false,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status public.booking_status not null,
  deposit_state public.deposit_state not null default 'none',
  -- Copied when the time is taken, so a later change to the shop can't rewrite the deal.
  price int not null default 0,
  deposit_amount int not null default 0,
  hand_back_hours int not null default 0,
  hold_until timestamptz,
  name text not null default '' check (char_length(name) <= 80),
  phone text not null default '' check (char_length(phone) <= 40),
  lang text not null default 'en' check (lang in ('en', 'ar')),
  request_id text check (char_length(request_id) between 1 and 80),
  payment_ref text unique,
  made_at timestamptz not null default now(),

  foreign key (shop_id, person_id) references public.people (shop_id, id),
  foreign key (shop_id, service_id) references public.services (shop_id, id),
  unique (customer_id, request_id),

  -- An empty range overlaps nothing, so a zero length booking would slip past bookings_no_overlap.
  check (ends_at > starts_at),
  check (0 <= deposit_amount and deposit_amount <= price),
  check ((status = 'blocked') = (service_id is null)),
  check ((status = 'held') = (hold_until is not null)),
  check (deposit_state = 'none' or deposit_amount > 0),
  check (deposit_state <> 'due' or status in ('held', 'expired')),
  constraint bookings_paid_for check
    (status not in ('booked', 'came', 'missed') or deposit_amount = 0 or deposit_state in ('paid', 'kept')),

  -- The rule the shop would lose money over. It holds whatever the code above it does.
  constraint bookings_no_overlap exclude using gist
    (person_id with =, tstzrange(starts_at, ends_at, '[)') with &&)
    where (status in ('held', 'booked', 'came', 'missed', 'blocked'))
);

create index shops_owner on public.shops (owner_id);
create index person_services_service on public.person_services (shop_id, service_id);
create index bookings_day on public.bookings (shop_id, starts_at);                                   -- the desk
create index bookings_person on public.bookings (shop_id, person_id);                                -- foreign key
create index bookings_service on public.bookings (shop_id, service_id);                              -- foreign key
create index bookings_holds on public.bookings (hold_until) where status = 'held';                   -- expiry
create unique index bookings_desk_request on public.bookings (shop_id, request_id) where by_desk;


-- Who can read what. Strangers read nothing here: they have shop_page and busy_times.

alter table public.shops enable row level security;
alter table public.services enable row level security;
alter table public.people enable row level security;
alter table public.person_services enable row level security;
alter table public.hours enable row level security;
alter table public.bookings enable row level security;

revoke all on public.shops, public.services, public.people, public.person_services, public.hours, public.bookings
  from anon, authenticated;
grant select on public.shops, public.services, public.people, public.person_services, public.hours, public.bookings
  to authenticated;

create policy owner_reads on public.shops for select to authenticated
  using (owner_id = (select auth.uid()));
create policy owner_reads on public.services for select to authenticated
  using (shop_id in (select id from public.shops where owner_id = (select auth.uid())));
create policy owner_reads on public.people for select to authenticated
  using (shop_id in (select id from public.shops where owner_id = (select auth.uid())));
create policy owner_reads on public.person_services for select to authenticated
  using (shop_id in (select id from public.shops where owner_id = (select auth.uid())));
create policy owner_reads on public.hours for select to authenticated
  using (shop_id in (select id from public.shops where owner_id = (select auth.uid())));
create policy owner_or_customer_reads on public.bookings for select to authenticated
  using (customer_id = (select auth.uid())
    or shop_id in (select id from public.shops where owner_id = (select auth.uid())));


-- Helpers.
-- Lock order everywhere: customer, person, booking row. Skipping one is fine, going back is not.

create function private.lock_customer(p_id uuid) returns void
language sql set search_path = '' as $$
  select pg_advisory_xact_lock(hashtextextended('customer:' || p_id, 0))
$$;

create function private.lock_person(p_id uuid) returns void
language sql set search_path = '' as $$
  select pg_advisory_xact_lock(hashtextextended('person:' || p_id, 0))
$$;

create function private.must_own(p_shop uuid) returns void
language plpgsql stable set search_path = '' as $$
begin
  if not exists (select 1 from public.shops where id = p_shop and owner_id = auth.uid()) then
    raise exception 'not_allowed';
  end if;
end $$;

/* A wall clock time as an instant.
   An hour that happens twice (clocks go back): Postgres picks the second, we want the first.
   An hour that never happens (clocks go forward): Postgres moves it later. A start can't be one,
   because it arrives as an instant and is turned into wall time, never the other way round. */
create function private.instant(p_local timestamp, p_tz text) returns timestamptz
language sql immutable set search_path = '' as $$
  select case when (t - interval '1 hour') at time zone p_tz = p_local then t - interval '1 hour' else t end
  from (select p_local at time zone p_tz as t) x
$$;

/* Would the shop offer this start at all? Gives back the end. Whether it is still free is the constraint's job. */
create function private.end_of(p_shop public.shops, p_service public.services, p_person uuid, p_start timestamptz)
returns timestamptz
language plpgsql stable set search_path = '' as $$
declare
  v_local timestamp := p_start at time zone p_shop.timezone;
  v_day date := v_local::date;
  v_minute numeric := extract(epoch from v_local - v_day::timestamp) / 60;
  v_end timestamptz := p_start + make_interval(mins => p_service.minutes);
begin
  if p_start <= now() then
    raise exception 'too_soon';
  end if;
  if v_day > (now() at time zone p_shop.timezone)::date + p_shop.days_ahead
    or private.instant(v_local, p_shop.timezone) <> p_start -- the second time round of a repeated hour
    or not exists (
      select 1 from public.person_services
      where shop_id = p_shop.id and person_id = p_person and service_id = p_service.id)
    or not exists (
      select 1 from public.hours h
      where h.shop_id = p_shop.id and h.person_id = p_person and h.weekday = extract(dow from v_day)
        and v_minute >= h.from_min
        and (v_minute - h.from_min) % p_shop.step_min = 0
        -- Compared as instants: on the day the clocks change, a shift isn't as long as it looks.
        and v_end <= private.instant(v_day + make_interval(mins => h.to_min), p_shop.timezone))
  then
    raise exception 'closed';
  end if;
  return v_end;
end $$;

/* A hold that ran out still blocks in the constraint until its status changes. Call with the person locked.
   The deposit stays 'due', which is how apply_payment tells "ran out" from "let go". */
create function private.expire_person(p_person uuid) returns void
language sql set search_path = '' as $$
  update public.bookings set status = 'expired', hold_until = null
  where person_id = p_person and status = 'held' and hold_until <= now()
$$;

/* A booking for the desk to change: locked, and theirs. */
create function private.desk_booking(p_id uuid) returns public.bookings
language plpgsql set search_path = '' as $$
declare
  b public.bookings;
begin
  select * into b from public.bookings where id = p_id for update;
  perform private.must_own(b.shop_id);
  return b;
end $$;

create function private.clean(p_text text, p_max int) returns text
language sql immutable set search_path = '' as $$
  select left(regexp_replace(coalesce(p_text, ''), '^\s+|\s+$', '', 'g'), p_max)
$$;


-- For anyone.

/* The shop as src/data/types.ts describes it. Built field by field, so owner_id can't get out by accident. */
create function public.shop_page(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'shop', jsonb_build_object(
      'id', s.id, 'slug', s.slug,
      'name', jsonb_build_object('en', s.name_en, 'ar', s.name_ar),
      'about', jsonb_build_object('en', s.about_en, 'ar', s.about_ar),
      'timezone', s.timezone, 'handBackHours', s.hand_back_hours, 'step', s.step_min,
      'holdMinutes', s.hold_min, 'daysAhead', s.days_ahead, 'version', s.version),
    'services', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', v.id, 'name', jsonb_build_object('en', v.name_en, 'ar', v.name_ar),
        'minutes', v.minutes, 'price', v.price, 'deposit', v.deposit, 'version', v.version) order by v.sort, v.id), '[]')
      from public.services v where v.shop_id = s.id),
    'people', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', jsonb_build_object('en', p.name_en, 'ar', p.name_ar), 'tone', p.tone,
        'services', (
          select coalesce(jsonb_agg(ps.service_id), '[]')
          from public.person_services ps where ps.person_id = p.id),
        'hours', (
          select jsonb_agg((
            select coalesce(jsonb_agg(jsonb_build_array(h.from_min, h.to_min) order by h.from_min), '[]')
            from public.hours h where h.person_id = p.id and h.weekday = d) order by d)
          from generate_series(0, 6) d)) order by p.sort, p.id), '[]')
      from public.people p where p.shop_id = s.id))
  from public.shops s where s.slug = p_slug
$$;

/* Only that a time is taken. Never whose it is, or why. */
create function public.busy_times(p_slug text, p_from timestamptz, p_to timestamptz)
returns table (person_id uuid, starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select b.person_id, b.starts_at, b.ends_at
  from public.bookings b join public.shops s on s.id = b.shop_id
  where s.slug = p_slug and b.starts_at < p_to and b.ends_at > p_from
    and (b.status in ('booked', 'came', 'missed', 'blocked') or (b.status = 'held' and b.hold_until > now()))
  order by b.starts_at
$$;


-- For the customer. Signing in anonymously is enough: it only has to be the same person coming back.

create function public.hold_time(
  p_slug text, p_service uuid, p_person uuid, p_start timestamptz, p_lang text, p_request_id text)
returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_shop public.shops;
  v_service public.services;
  v_end timestamptz;
  b public.bookings;
begin
  if v_uid is null then
    raise exception 'not_allowed';
  end if;

  perform private.lock_customer(v_uid);
  select * into b from public.bookings where customer_id = v_uid and request_id = p_request_id;
  if found then
    return b;
  end if;
  if (select count(*) from public.bookings
      where customer_id = v_uid and status = 'held' and hold_until > now()) >= 3 then
    raise exception 'too_many';
  end if;

  select * into v_shop from public.shops where slug = p_slug;
  select * into v_service from public.services where id = p_service and shop_id = v_shop.id;
  if not found then
    raise exception 'closed';
  end if;
  -- And five to come in one shop, so nobody can take the whole wall.
  if (select count(*) from public.bookings
      where customer_id = v_uid and shop_id = v_shop.id and starts_at > now()
        and (status = 'booked' or (status = 'held' and hold_until > now()))) >= 5 then
    raise exception 'too_many';
  end if;

  perform private.lock_person(p_person);
  perform private.expire_person(p_person);
  v_end := private.end_of(v_shop, v_service, p_person, p_start);

  insert into public.bookings (shop_id, service_id, person_id, customer_id, starts_at, ends_at, status, deposit_state,
    price, deposit_amount, hand_back_hours, hold_until, lang, request_id)
  values (v_shop.id, v_service.id, p_person, v_uid, p_start, v_end, 'held',
    case when v_service.deposit > 0 then 'due' else 'none' end::public.deposit_state,
    v_service.price, v_service.deposit, v_shop.hand_back_hours,
    -- Never past the start, so nobody can confirm a time that has already begun.
    least(now() + make_interval(mins => v_shop.hold_min), p_start), p_lang, p_request_id)
  returning * into b;
  return b;
exception when exclusion_violation then
  raise exception 'taken';
end $$;

create function public.confirm_key(p_id uuid, p_name text, p_phone text) returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := private.clean(p_name, 80);
  b public.bookings;
begin
  select * into b from public.bookings where id = p_id and customer_id = auth.uid() for update;
  if not found then
    raise exception 'not_allowed';
  elsif b.status = 'booked' then
    return b;
  elsif b.status <> 'held' or b.hold_until <= now() then
    raise exception 'hold_over';
  elsif v_name = '' then
    raise exception 'no_name';
  elsif b.deposit_amount > 0 and not (select test_payments from public.shops where id = b.shop_id) then
    raise exception 'not_allowed'; -- real money: only apply_payment may say it was paid
  end if;

  update public.bookings
  set status = 'booked', hold_until = null, name = v_name, phone = private.clean(p_phone, 40),
    deposit_state = case when deposit_amount > 0 then 'paid' else 'none' end::public.deposit_state
  where id = p_id
  returning * into b;
  return b;
end $$;

/* Changes a hold only. Anything else is left alone, because this can arrive late, after paying. */
create function public.let_go(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.bookings where id = p_id and customer_id = auth.uid()) then
    raise exception 'not_allowed';
  end if;
  update public.bookings set status = 'expired', hold_until = null, deposit_state = 'none'
  where id = p_id and status = 'held';
end $$;

create function public.hand_back(p_id uuid) returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings;
begin
  select * into b from public.bookings where id = p_id and customer_id = auth.uid() for update;
  if not found then
    raise exception 'not_allowed';
  elsif b.status = 'handed_back' then
    return b;
  elsif b.status <> 'booked' or b.starts_at <= now() then
    raise exception 'too_late';
  end if;

  update public.bookings
  set status = 'handed_back',
    deposit_state = case
      when deposit_state = 'none' then 'none'
      when starts_at - make_interval(hours => hand_back_hours) >= now() then 'returned'
      else 'kept' end::public.deposit_state
  where id = p_id
  returning * into b;
  return b;
end $$;

create function public.my_keys(p_slug text) returns setof public.bookings
language sql stable security definer set search_path = '' as $$
  select b.* from public.bookings b join public.shops s on s.id = b.shop_id
  where s.slug = p_slug and b.customer_id = (select auth.uid())
    and b.status <> 'expired' and (b.status <> 'held' or b.hold_until > now())
  order by b.starts_at
$$;


-- For the desk: whoever owns the shop.

create function public.is_owner(p_slug text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.shops where slug = p_slug and owner_id = (select auth.uid()))
$$;

create function public.book_by_phone(
  p_service uuid, p_person uuid, p_start timestamptz, p_lang text, p_request_id text, p_name text, p_phone text)
returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := private.clean(p_name, 80);
  v_shop public.shops;
  v_service public.services;
  v_end timestamptz;
  b public.bookings;
begin
  select * into v_service from public.services where id = p_service;
  perform private.must_own(v_service.shop_id);
  if v_name = '' then
    raise exception 'no_name';
  end if;

  perform private.lock_person(p_person);
  select * into b from public.bookings
  where shop_id = v_service.shop_id and request_id = p_request_id and by_desk;
  if found then
    return b;
  end if;

  select * into v_shop from public.shops where id = v_service.shop_id;
  perform private.expire_person(p_person);
  v_end := private.end_of(v_shop, v_service, p_person, p_start);

  insert into public.bookings (shop_id, service_id, person_id, starts_at, ends_at, status,
    price, hand_back_hours, name, phone, lang, request_id, by_desk)
  values (v_shop.id, v_service.id, p_person, p_start, v_end, 'booked',
    v_service.price, v_shop.hand_back_hours, v_name, private.clean(p_phone, 40), p_lang, p_request_id, true)
  returning * into b;
  return b;
exception when exclusion_violation then
  raise exception 'taken';
end $$;

create function public.block_time(p_person uuid, p_from timestamptz, p_to timestamptz) returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  v_shop uuid := (select shop_id from public.people where id = p_person);
  b public.bookings;
begin
  perform private.must_own(v_shop);
  if p_from >= p_to then
    raise exception 'closed';
  end if;
  perform private.lock_person(p_person);
  perform private.expire_person(p_person);
  insert into public.bookings (shop_id, person_id, starts_at, ends_at, status)
  values (v_shop, p_person, p_from, p_to, 'blocked')
  returning * into b;
  return b;
exception when exclusion_violation then
  raise exception 'taken';
end $$;

create function public.unblock(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings;
begin
  select * into b from public.bookings where id = p_id for update;
  if not found then
    return; -- a second click
  end if;
  perform private.must_own(b.shop_id);
  if b.status <> 'blocked' then
    raise exception 'not_allowed';
  end if;
  delete from public.bookings where id = p_id;
end $$;

/* Can be changed from one to the other, for a slip of the finger. */
create function public.mark_booking(p_id uuid, p_as text) returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings := private.desk_booking(p_id);
begin
  if p_as is null or p_as not in ('came', 'missed') or b.status not in ('booked', 'came', 'missed') then
    raise exception 'not_allowed';
  elsif b.starts_at > now() then
    raise exception 'too_soon';
  end if;
  update public.bookings
  set status = p_as::public.booking_status,
    deposit_state = case
      when deposit_state = 'none' then 'none'
      when p_as = 'missed' then 'kept'
      else 'paid' end::public.deposit_state
  where id = p_id
  returning * into b;
  return b;
end $$;

/* The shop's doing, so a paid deposit always goes back. */
create function public.cancel_booking(p_id uuid) returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings := private.desk_booking(p_id);
begin
  if b.status = 'cancelled' then
    return b;
  elsif b.starts_at <= now() then
    raise exception 'too_late';
  elsif b.status not in ('held', 'booked') then
    raise exception 'not_allowed';
  end if;
  update public.bookings
  set status = 'cancelled', hold_until = null,
    deposit_state = case when deposit_state = 'paid' then 'returned' else 'none' end::public.deposit_state
  where id = p_id
  returning * into b;
  return b;
end $$;

create function public.save_service(p_id uuid, p_minutes int, p_price int, p_deposit int, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.must_own((select shop_id from public.services where id = p_id));
  if (p_minutes between 5 and 1440 and 0 <= p_deposit and p_deposit <= p_price) is not true then
    raise exception 'bad_amount';
  end if;
  update public.services
  set minutes = p_minutes, price = p_price, deposit = p_deposit, version = version + 1
  where id = p_id and version = p_version;
  if not found then
    raise exception 'changed'; -- someone else saved first
  end if;
end $$;

create function public.save_rule(p_shop uuid, p_hours int, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.must_own(p_shop);
  if (p_hours between 0 and 720) is not true then
    raise exception 'bad_amount';
  end if;
  update public.shops set hand_back_hours = p_hours, version = version + 1
  where id = p_shop and version = p_version;
  if not found then
    raise exception 'changed';
  end if;
end $$;


-- For the server only (service_role).

/* Call this after checking the payment provider's signature. The same p_payment_ref twice changes nothing.
   Look at the result: deposit_state 'returned' means the time was gone and the money must be sent back.
   'not_allowed' means this booking was already paid with another reference, so send that one back too. */
create function public.apply_payment(p_booking uuid, p_amount int, p_currency text, p_payment_ref text)
returns public.bookings
language plpgsql security definer set search_path = '' as $$
declare
  b public.bookings;
begin
  if coalesce(p_payment_ref, '') = '' then
    raise exception 'not_allowed';
  end if;
  select * into b from public.bookings where id = p_booking;
  if not found then
    raise exception 'not_allowed';
  end if;

  -- A late payment competes with new bookings, so it needs the person's lock like they do.
  perform private.lock_person(b.person_id);
  perform private.expire_person(b.person_id);
  select * into b from public.bookings where id = p_booking for update;

  if b.payment_ref = p_payment_ref then
    return b;
  elsif b.payment_ref is not null or b.deposit_state not in ('none', 'due')
    or exists (select 1 from public.bookings where payment_ref = p_payment_ref) then
    raise exception 'not_allowed';
  elsif (b.deposit_amount > 0 and p_amount = b.deposit_amount
      and p_currency = (select currency from public.shops where id = b.shop_id)) is not true then
    raise exception 'bad_amount';
  end if;

  -- 'due' is a live hold, or one that only ran out. Let go or cancelled is 'none', and stays that way.
  if b.deposit_state = 'due' and b.starts_at > now() then
    begin
      update public.bookings
      set status = 'booked', hold_until = null, deposit_state = 'paid', payment_ref = p_payment_ref
      where id = p_booking
      returning * into b;
      return b;
    exception when exclusion_violation then
      null; -- somebody else has the time now
    end;
  end if;

  update public.bookings set deposit_state = 'returned', payment_ref = p_payment_ref
  where id = p_booking
  returning * into b;
  return b;
end $$;

/* Tidies up. Booking doesn't depend on it: a dead hold is also cleared by the next person who wants the time.
   To run it every minute, turn on pg_cron and run once:
     select cron.schedule('expire-holds', '* * * * *', 'select public.expire_holds()'); */
create function public.expire_holds() returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_count int;
begin
  update public.bookings set status = 'expired', hold_until = null
  where id in (
    select id from public.bookings
    where status = 'held' and hold_until <= now()
    order by hold_until limit 500
    for update skip locked);
  get diagnostics v_count = row_count;
  return v_count;
end $$;


grant execute on function
  public.shop_page(text),
  public.busy_times(text, timestamptz, timestamptz)
to anon, authenticated;

grant execute on function
  public.hold_time(text, uuid, uuid, timestamptz, text, text),
  public.confirm_key(uuid, text, text),
  public.let_go(uuid),
  public.hand_back(uuid),
  public.my_keys(text),
  public.is_owner(text),
  public.book_by_phone(uuid, uuid, timestamptz, text, text, text, text),
  public.block_time(uuid, timestamptz, timestamptz),
  public.unblock(uuid),
  public.mark_booking(uuid, text),
  public.cancel_booking(uuid),
  public.save_service(uuid, int, int, int, int),
  public.save_rule(uuid, int, int)
to authenticated;

grant execute on function
  public.apply_payment(uuid, int, text, text),
  public.expire_holds()
to service_role;

-- Realtime follows the policies above, so a customer hears only about their own bookings.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.bookings;
  end if;
end $$;
