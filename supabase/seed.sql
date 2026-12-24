-- An invented shop to try Holdwell with. Safe to run twice.
-- To make it yours, add a user with an email and password under Authentication, then run:
--   update public.shops set owner_id = (select id from auth.users where email = 'you@example.com') where slug = 'naseem';

insert into public.shops (id, slug, name_en, name_ar, about_en, about_ar, timezone,
  hand_back_hours, step_min, hold_min, days_ahead, currency, test_payments)
values ('5a000000-0000-4000-8000-000000000001', 'naseem', 'Naseem', 'نسيم', 'Hair studio, Zamalek', 'صالون شعر، الزمالك',
  'Africa/Cairo', 24, 30, 10, 14, 'EGP', true)
on conflict do nothing;

insert into public.services (id, shop_id, name_en, name_ar, minutes, price, deposit, sort)
select v.id::uuid, '5a000000-0000-4000-8000-000000000001', v.en, v.ar, v.minutes, v.pounds * 100, v.deposit * 100, v.sort
from (values
  ('5e000000-0000-4000-8000-000000000001', 'Fringe trim',      'قص غرة',      30,  200,   0, 1),
  ('5e000000-0000-4000-8000-000000000002', 'Cut and blow-dry', 'قص وسشوار',   60,  650, 150, 2),
  ('5e000000-0000-4000-8000-000000000003', 'Full colour',      'صبغة كاملة', 120, 1900, 500, 3),
  ('5e000000-0000-4000-8000-000000000004', 'Keratin',          'كيراتين',    150, 2400, 600, 4)
) v (id, en, ar, minutes, pounds, deposit, sort)
on conflict do nothing;

insert into public.people (id, shop_id, name_en, name_ar, tone, sort)
values
  ('9e000000-0000-4000-8000-000000000001', '5a000000-0000-4000-8000-000000000001', 'Nadia Farouk', 'نادية فاروق', 0, 1),
  ('9e000000-0000-4000-8000-000000000002', '5a000000-0000-4000-8000-000000000001', 'Omar Helmy',   'عمر حلمي',    1, 2),
  ('9e000000-0000-4000-8000-000000000003', '5a000000-0000-4000-8000-000000000001', 'Salma Adel',   'سلمى عادل',   2, 3)
on conflict do nothing;

-- Everyone does everything, except that Omar doesn't do keratin.
insert into public.person_services (shop_id, person_id, service_id)
select p.shop_id, p.id, s.id
from public.people p join public.services s on s.shop_id = p.shop_id
where p.shop_id = '5a000000-0000-4000-8000-000000000001'
  and not (p.name_en = 'Omar Helmy' and s.name_en = 'Keratin')
on conflict do nothing;

-- Closed on Monday. Omar is off on Sunday too, and Salma starts at noon.
insert into public.hours (shop_id, person_id, weekday, from_min, to_min)
select p.shop_id, p.id, d, case p.name_en when 'Salma Adel' then 12 else 10 end * 60, 18 * 60
from public.people p cross join generate_series(0, 6) d
where p.shop_id = '5a000000-0000-4000-8000-000000000001'
  and d <> 1 and not (p.name_en = 'Omar Helmy' and d = 0)
on conflict do nothing;
