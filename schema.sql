-- Nomadium Sales OS v1 schema (Supabase / Postgres)
-- One project per Nomadium, one row in coaches per client. RLS isolates each coach to her own rows.

create extension if not exists pgcrypto;

create table if not exists coaches (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,                 -- hannah
  first_name text not null,
  business_name text not null,
  sender_email text,
  signoff text,
  timezone text default 'Europe/London',
  spelling text default 'en-GB',             -- en-GB | en-US | en-AU
  programme_name text,
  programme_price numeric,
  booking_link text,
  report_email text,
  accent_hex text default '#47cb95',
  photo_url text,
  test_mode boolean default true,
  off_switch boolean default false,
  auth_user uuid,                            -- supabase auth user id for her login
  created_at timestamptz default now()
);

create table if not exists leads (
  id uuid primary key default gen_random_uuid(),
  coach_id uuid not null references coaches(id) on delete cascade,
  email text,
  first_name text,
  full_name text,
  instagram_handle text,
  instagram_id text,
  source text,                               -- form | dm | keyword | booking | referral
  status text not null default 'new',        -- new | replied | booked | showed | no_show | offer_made | won | not_yet | lost
  lead_score int default 0,
  created_at timestamptz default now(),
  first_reply_at timestamptz,                -- first human reply from the coach (speed to lead)
  replied_at timestamptz,                    -- lead replied to a sequence
  booked_at timestamptz,
  call_at timestamptz,
  showed boolean,
  offer_made_at timestamptz,
  won_at timestamptz,
  not_yet_at timestamptz,
  lost_at timestamptz,
  last_activity_at timestamptz default now(),
  recovered boolean default false,           -- came back from a follow-up sequence
  alerted_speed boolean default false,
  objection text,
  next_step text,
  notes text,
  is_test boolean default false,
  unique (coach_id, email)
);

create table if not exists events (
  id bigserial primary key,
  coach_id uuid not null references coaches(id) on delete cascade,
  lead_id uuid references leads(id) on delete cascade,
  kind text not null,                        -- lead_in | sequence_sent | lead_replied | coach_replied | booked | rescheduled | cancelled | no_show | showed | offer_made | won | not_yet | lost | alert_sent | form_submitted
  detail jsonb default '{}'::jsonb,
  created_at timestamptz default now()
);

create table if not exists payments (
  id uuid primary key default gen_random_uuid(),
  coach_id uuid not null references coaches(id) on delete cascade,
  lead_id uuid references leads(id),
  email text,
  amount numeric not null,
  currency text default 'GBP',
  product text,
  source_tag text,                           -- new_client | recovered | referral
  promo_code text,
  stripe_payment_id text unique,
  is_test boolean default false,
  paid_at timestamptz default now()
);

create table if not exists baseline (
  coach_id uuid primary key references coaches(id) on delete cascade,
  period_days int default 90,
  enquiries int,
  calls int,
  clients int,
  revenue numeric,
  measured_on date default current_date,
  notes text
);

-- lead score: source + progress. Recomputed by trigger.
create or replace function compute_lead_score(l leads) returns int language sql immutable as $$
  select greatest(0,
    (case l.source when 'referral' then 30 when 'dm' then 15 when 'keyword' then 10 else 5 end)
  + (case when l.replied_at is not null then 15 else 0 end)
  + (case when l.booked_at is not null then 25 else 0 end)
  + (case when l.showed then 20 else 0 end)
  + (case when l.offer_made_at is not null then 10 else 0 end)
  - (case when l.last_activity_at < now() - interval '5 days' and l.status not in ('won','lost','not_yet') then 15 else 0 end))
$$;

create or replace function leads_touch() returns trigger language plpgsql as $$
begin
  new.lead_score := compute_lead_score(new);
  return new;
end $$;

drop trigger if exists leads_touch_trg on leads;
create trigger leads_touch_trg before insert or update on leads
for each row execute function leads_touch();

-- dashboard views
create or replace view v_funnel_month as
select coach_id,
  date_trunc('month', created_at)::date as month,
  count(*) filter (where not is_test) as leads_in,
  count(*) filter (where replied_at is not null and not is_test) as replied,
  count(*) filter (where booked_at is not null and not is_test) as booked,
  count(*) filter (where showed and not is_test) as showed,
  count(*) filter (where offer_made_at is not null and not is_test) as offered,
  count(*) filter (where won_at is not null and not is_test) as won,
  count(*) filter (where recovered and won_at is not null and not is_test) as won_recovered,
  round(100.0 * count(*) filter (where won_at is not null and not is_test) / nullif(count(*) filter (where not is_test),0), 1) as close_rate_pct,
  percentile_cont(0.5) within group (order by extract(epoch from (won_at - created_at))/86400) filter (where won_at is not null) as median_days_to_close
from leads group by coach_id, date_trunc('month', created_at);

create or replace view v_stuck_leads as
select * from leads
where status not in ('won','lost','not_yet')
  and last_activity_at < now() - interval '5 days';

create or replace view v_speed_to_lead as
select coach_id,
  date_trunc('week', created_at)::date as week,
  round(avg(extract(epoch from (first_reply_at - created_at))/3600)::numeric, 1) as avg_hours_to_first_reply,
  count(*) filter (where first_reply_at is null and created_at < now() - interval '24 hours' and status = 'new') as unanswered_over_24h
from leads where not is_test group by coach_id, date_trunc('week', created_at);

-- RLS: each coach sees only her rows; Make uses the service key and bypasses RLS.
alter table coaches enable row level security;
alter table leads enable row level security;
alter table events enable row level security;
alter table payments enable row level security;
alter table baseline enable row level security;

create policy coach_self on coaches for select using (auth_user = auth.uid());
create policy leads_own on leads for all using (coach_id in (select id from coaches where auth_user = auth.uid()));
create policy events_own on events for select using (coach_id in (select id from coaches where auth_user = auth.uid()));
create policy payments_own on payments for select using (coach_id in (select id from coaches where auth_user = auth.uid()));
create policy baseline_own on baseline for select using (coach_id in (select id from coaches where auth_user = auth.uid()));

-- demo coach
insert into coaches (slug, first_name, business_name, sender_email, signoff, programme_name, programme_price, booking_link, report_email, accent_hex)
values ('hannah', 'Hannah', 'Calm Body Club', 'hannah.demo@nomadium.co.uk', 'H x', 'The 12-Week Reset', 2400, 'https://cal.com/nomadium/demo-hannah', 'hello@nomadium.co.uk', '#47cb95')
on conflict (slug) do nothing;
