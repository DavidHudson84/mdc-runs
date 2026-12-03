-- Link plant crew to their Employment Hero employee id (4 Dec 2026), so the
-- crew list can be checked against payroll and leavers switched off.
alter table public.crew add column if not exists eh_employee_id bigint;
create unique index if not exists crew_eh_uq on public.crew (business_id, eh_employee_id) where eh_employee_id is not null;
alter table public.crew add column if not exists team text;
comment on column public.crew.team is 'Plant team shown on the office Staff list, e.g. Pressing, Shirts, Laundry';
