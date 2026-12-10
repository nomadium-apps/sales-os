# Nomadium Sales OS

Sales Operating System for coaches, built and run by Nomadium.

- `dashboard/index.html` - the coach's dashboard (static page, reads Supabase live with the publishable key; RLS decides what it can see)
- `schema.sql` - Postgres schema for the Supabase project (coaches, leads, events, payments, baseline, lead score trigger, views, RLS)
- `seed_demo.sql` - demo pipeline for the demo coach, safe to re-run

Hosted on GitHub Pages from the `dashboard/` folder. Supabase project: nomadium-sales-os (London).
