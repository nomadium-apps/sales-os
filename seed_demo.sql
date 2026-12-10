-- Demo data for Hannah: 60 days of realistic pipeline so the dashboard has something to show.
-- Run after schema.sql. Safe to re-run (deletes Hannah's demo rows first).

do $$
declare c uuid; i int; src text; d timestamptz; st text; lid uuid; nm text; em text;
  names text[] := array['Amelia','Sophie','Freya','Isla','Grace','Lily','Poppy','Evie','Rosie','Jasmine','Maya','Chloe','Ella','Daisy','Phoebe','Harriet','Lucy','Imogen','Zara','Nina','Beth','Orla','Tilly','Anna','Mia','Ruby','Hannah','Ellie','Laura','Georgia','Alice','Megan','Holly','Amber','Erin','Katie','Jess','Molly','Esme','Florence'];
begin
  select id into c from coaches where slug='hannah';
  delete from payments where coach_id=c and is_test;
  delete from events where coach_id=c;
  delete from leads where coach_id=c and is_test;

  for i in 1..40 loop
    nm := names[i];
    em := lower(nm) || i || '@example.com';
    src := (array['form','dm','keyword','dm','form','referral'])[1 + (i % 6)];
    d := now() - ((60 - (i * 1.4))::int || ' days')::interval - ((i*37 % 24) || ' hours')::interval;
    insert into leads (coach_id,email,first_name,full_name,instagram_handle,source,status,created_at,last_activity_at,is_test)
    values (c, em, nm, nm || ' Example', '@' || lower(nm) || i, src, 'new', d, d, true) returning id into lid;
    insert into events (coach_id,lead_id,kind,created_at) values (c,lid,'lead_in',d);

    -- coach first reply: most within hours, a few slow, a few never
    if i % 9 <> 0 then
      update leads set first_reply_at = d + ((i*7 % 30) || ' hours')::interval where id=lid;
    end if;

    -- progression
    if i % 10 in (1,2,3,4,5,6,7) then  -- 70% reply or book
      update leads set replied_at = d + interval '1 day', status='replied', last_activity_at = d + interval '1 day' where id=lid;
      insert into events (coach_id,lead_id,kind,created_at) values (c,lid,'lead_replied',d + interval '1 day');
    end if;
    if i % 10 in (1,2,3,4,5) then  -- 50% book
      update leads set booked_at = d + interval '2 days', call_at = d + interval '5 days', status='booked', last_activity_at = d + interval '2 days' where id=lid;
      insert into events (coach_id,lead_id,kind,created_at) values (c,lid,'booked',d + interval '2 days');
    end if;
    if i % 10 in (1,2,3,4) then  -- 40% show
      update leads set showed = true, status='showed', offer_made_at = d + interval '5 days', last_activity_at = d + interval '5 days' where id=lid;
      update leads set status='offer_made' where id=lid;
      insert into events (coach_id,lead_id,kind,created_at) values (c,lid,'offer_made',d + interval '5 days');
    elsif i % 10 = 5 then
      update leads set showed = false, status='no_show', last_activity_at = d + interval '5 days' where id=lid;
      insert into events (coach_id,lead_id,kind,created_at) values (c,lid,'no_show',d + interval '5 days');
    end if;
    if i % 10 in (1,2) then  -- 20% win
      update leads set won_at = d + interval '9 days', status='won', last_activity_at = d + interval '9 days',
        recovered = (i % 4 = 2) where id=lid;
      insert into events (coach_id,lead_id,kind,created_at) values (c,lid,'won',d + interval '9 days');
      insert into payments (coach_id,lead_id,email,amount,product,source_tag,stripe_payment_id,is_test,paid_at)
      values (c,lid,em,2400,'The 12-Week Reset', case when i % 4 = 2 then 'recovered' else 'new_client' end, 'demo_' || i, true, d + interval '9 days');
    elsif i % 10 = 3 then
      update leads set not_yet_at = d + interval '15 days', status='not_yet', last_activity_at = d + interval '15 days', objection='Timing, wants to start in the new year' where id=lid;
    elsif i % 10 = 4 then
      update leads set lost_at = d + interval '12 days', status='lost', last_activity_at = d + interval '12 days', objection='Price' where id=lid;
    end if;
  end loop;

  -- three fresh leads from the last 48h, one unanswered
  insert into leads (coach_id,email,first_name,full_name,instagram_handle,source,status,created_at,last_activity_at,is_test)
  values (c,'fresh1@example.com','Carys','Carys Example','@carys_moves','dm','new',now() - interval '30 hours',now() - interval '30 hours',true),
         (c,'fresh2@example.com','Leah','Leah Example','@leahrests','form','new',now() - interval '6 hours',now() - interval '6 hours',true),
         (c,'fresh3@example.com','Priya','Priya Example','@priya.p','keyword','replied',now() - interval '20 hours',now() - interval '3 hours',true);
  update leads set first_reply_at = created_at + interval '2 hours' where email='fresh3@example.com';

  insert into baseline (coach_id,period_days,enquiries,calls,clients,revenue,notes)
  values (c,90,54,18,4,9600,'From her inbox and Stripe, the 90 days before the system')
  on conflict (coach_id) do update set enquiries=excluded.enquiries, calls=excluded.calls, clients=excluded.clients, revenue=excluded.revenue, notes=excluded.notes;
end $$;
