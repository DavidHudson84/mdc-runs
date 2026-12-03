-- ═══════════════════════════════════════════════════════════════════════════
-- 0023 — the starting list of cleaning areas, equipment and jobs
--
-- General duties to start from, to be narrowed down on the Cleaning screen.
-- Equipment names are generic: rename each to its make and model and add the
-- serial number and service provider there. Daily jobs default to Monday to
-- Friday (front shop Monday to Saturday). Weekly jobs show from their weekday to
-- Sunday; monthly from the 1st to the end of the month.
--
-- Safe to re-run: areas and equipment match on slug, jobs on area + title.
-- ═══════════════════════════════════════════════════════════════════════════

with b as (select id from public.businesses where slug = 'mdc')
insert into public.clean_areas (business_id, slug, name, seq)
select b.id, v.slug, v.name, v.seq from b, (values
  ('kitchen-toilets',  'Kitchen and toilets',          10),
  ('general',          'General cleaning and bins',    20),
  ('drycleaning',      'Dry cleaning machines',        30),
  ('boiler',           'Boiler room and compressor',   40),
  ('wet',              'Laundry wet area',             50),
  ('dryer',            'Dryer area',                   60),
  ('press',            'Press area',                   70),
  ('front-shop',       'Front shop',                   80),
  ('restoration',      'Restoration area',             90),
  ('dispatch',         'Dispatch',                    100),
  ('laundry-dispatch', 'Laundry dispatch',            110)
) as v(slug, name, seq)
on conflict (business_id, slug) do nothing;

with b as (select id from public.businesses where slug = 'mdc')
insert into public.equipment (business_id, area_id, slug, name, notes, seq)
select b.id, a.id, v.slug, v.name, 'Starter entry: add make, model, serial number and service provider.', v.seq
  from b cross join (values
  ('dc-machine', 'drycleaning', 'Dry cleaning machine',                 10),
  ('boiler',     'boiler',      'Steam boiler',                         20),
  ('compressor', 'boiler',      'Air compressor and receiver',          30),
  ('washers',    'wet',         'Washer extractors',                    40),
  ('dosing',     'wet',         'Chemical dosing system',               50),
  ('dryers',     'dryer',       'Tumble dryers',                        60),
  ('finisher',   'press',       'Press free finisher (form finisher)',  70),
  ('presses',    'press',       'Presses, irons and vacuum tables',     80),
  ('bagger',     'dispatch',    'Bagging machine',                      90),
  ('fire',       'general',     'Fire extinguishers, hose reels and blankets', 100)
) as v(slug, area, name, seq)
  join public.clean_areas a on a.business_id = b.id and a.slug = v.area
on conflict (business_id, slug) do nothing;

-- area, equipment, title, detail, frequency, due_weekday, done_by
-- (front shop daily jobs get Mon-Sat below)
with b as (select id from public.businesses where slug = 'mdc'),
v(area, equip, title, detail, freq, wd, done_by, seq) as (values
  -- Kitchen and toilets
  ('kitchen-toilets', null, 'Wipe down benches, sink and tables', null, 'daily', 1, 'staff', 10),
  ('kitchen-toilets', null, 'Wash, dry and put away dishes; empty the dish rack', null, 'daily', 1, 'staff', 20),
  ('kitchen-toilets', null, 'Clean toilets, urinals, basins and mirrors', null, 'daily', 1, 'staff', 30),
  ('kitchen-toilets', null, 'Refill toilet paper, soap and hand towels', 'Tell the office when stock is running low.', 'daily', 1, 'staff', 40),
  ('kitchen-toilets', null, 'Empty kitchen and bathroom bins', null, 'daily', 1, 'staff', 50),
  ('kitchen-toilets', null, 'Sweep and mop kitchen and toilet floors', null, 'daily', 1, 'staff', 60),
  ('kitchen-toilets', null, 'Clean out the fridge', 'Anything old, unlabelled or past its date goes in the bin.', 'weekly', 5, 'staff', 70),
  ('kitchen-toilets', null, 'Clean the microwave, kettle and toaster', null, 'weekly', 5, 'staff', 80),
  ('kitchen-toilets', null, 'Wipe cupboard fronts, handles, door handles and light switches', null, 'monthly', 1, 'staff', 90),
  ('kitchen-toilets', null, 'Clean inside the kitchen cupboards', null, 'monthly', 1, 'staff', 100),

  -- General cleaning and bins
  ('general', null, 'Empty all bins around the plant into the main bins', null, 'daily', 1, 'staff', 10),
  ('general', null, 'Sweep the main walkways, entrance and staff areas', null, 'daily', 1, 'staff', 20),
  ('general', null, 'Pick up hangers, tags and plastic off the floor', 'Good hangers go in the hanger box for reuse.', 'daily', 1, 'staff', 30),
  ('general', null, 'Check fire exits, extinguishers and walkways are clear', 'Nothing stacked in front of an exit door, extinguisher or switchboard.', 'daily', 1, 'staff', 40),
  ('general', null, 'Put the wheelie bins and recycling out for collection', 'Out the night before collection and back in once emptied. Change the weekday on this job to suit the collection day.', 'weekly', 1, 'staff', 50),
  ('general', null, 'Sweep the loading dock, staff entrance and outside area', null, 'weekly', 5, 'staff', 60),
  ('general', null, 'Dust ledges, pipes and high shelves', null, 'monthly', 1, 'staff', 70),
  ('general', null, 'Clean windows and glass doors', null, 'monthly', 1, 'staff', 80),
  ('general', null, 'Check the first aid kit is stocked and in date', 'Tell the office what needs replacing.', 'monthly', 1, 'staff', 90),
  ('general', 'fire', 'Inspect and tag fire extinguishers, hose reels and blankets', 'Fire services contractor, to AS 1851.', 'half_yearly', 1, 'provider', 100),

  -- Dry cleaning machines
  ('drycleaning', 'dc-machine', 'Clean the button trap', 'Machine stopped. Empty the button trap into the bin, check the seal and refit it properly.', 'daily', 1, 'staff', 10),
  ('drycleaning', 'dc-machine', 'Clean the filter pads and lint filter', 'Brush the lint off the pads and clean the lint screen. Report torn or blocked pads.', 'daily', 1, 'staff', 20),
  ('drycleaning', 'dc-machine', 'Drain and check the water separator', 'Water goes in the approved waste container, never down the drain. Report more water than usual.', 'daily', 1, 'staff', 30),
  ('drycleaning', 'dc-machine', 'Check for solvent leaks or smell', 'Door seal, pumps, hoses and still. Report any leak or solvent smell straight away.', 'daily', 1, 'staff', 40),
  ('drycleaning', 'dc-machine', 'Wipe down the machine and door seal', null, 'daily', 1, 'staff', 50),
  ('drycleaning', 'dc-machine', 'Clean out the still residue', 'Follow the machine procedure. Residue goes in the hazardous waste drum.', 'weekly', 5, 'staff', 60),
  ('drycleaning', 'dc-machine', 'Clean the condenser and cooling lint screens', null, 'weekly', 5, 'staff', 70),
  ('drycleaning', 'dc-machine', 'Check door gasket and seals for wear', null, 'monthly', 1, 'staff', 80),
  ('drycleaning', 'dc-machine', 'Technician service', null, 'half_yearly', 1, 'provider', 90),
  ('drycleaning', 'dc-machine', 'Solvent waste collection', 'Licensed waste contractor. Keep the waste transport certificate.', 'quarterly', 1, 'provider', 100),

  -- Boiler room and compressor
  ('boiler', 'boiler', 'Boiler blowdown at start of day', 'Only if trained. Follow the boiler procedure and record it in the boiler log.', 'daily', 1, 'staff', 10),
  ('boiler', 'boiler', 'Check the water level glass and steam pressure', 'Report anything outside normal straight away.', 'daily', 1, 'staff', 20),
  ('boiler', 'compressor', 'Drain water from the air receiver', 'Open the drain until only air comes out, or check the auto drain is working.', 'daily', 1, 'staff', 30),
  ('boiler', null, 'Check for steam, air and water leaks', null, 'daily', 1, 'staff', 40),
  ('boiler', null, 'Keep the boiler room clear and swept', 'Nothing stored against the boiler or compressor.', 'daily', 1, 'staff', 50),
  ('boiler', 'boiler', 'Test the low-water cut-out', 'Only if trained. Record the result in the boiler log.', 'weekly', 1, 'staff', 60),
  ('boiler', 'boiler', 'Check the water treatment chemical level', null, 'weekly', 1, 'staff', 70),
  ('boiler', 'compressor', 'Clean the compressor air intake filter', null, 'monthly', 1, 'staff', 80),
  ('boiler', 'compressor', 'Check the compressor oil level', null, 'monthly', 1, 'staff', 90),
  ('boiler', 'boiler', 'Annual boiler inspection', 'Competent person. Includes the safety valve test. Keep the report.', 'yearly', 1, 'provider', 100),
  ('boiler', 'boiler', 'Water treatment service and boiler water test', null, 'quarterly', 1, 'provider', 110),
  ('boiler', 'compressor', 'Compressor service', null, 'yearly', 1, 'provider', 120),
  ('boiler', 'compressor', 'Air receiver inspection', 'Check the inspection interval with the inspector (AS/NZS 3788).', 'yearly', 1, 'provider', 130),

  -- Laundry wet area
  ('wet', null, 'Sweep and mop the floor, including under and behind the washing machines', null, 'daily', 1, 'staff', 10),
  ('wet', null, 'Clear lint and debris from the drain pits and grates', null, 'daily', 1, 'staff', 20),
  ('wet', 'washers', 'Wipe down the washers: fronts, doors, door seals and soap boxes', null, 'daily', 1, 'staff', 30),
  ('wet', 'dosing', 'Chemical area clean and tidy', 'Spills cleaned up, lids on, every drum labelled and sitting in its bund.', 'daily', 1, 'staff', 40),
  ('wet', null, 'Empty all bins', null, 'daily', 1, 'staff', 50),
  ('wet', null, 'Move empty chemical drums to the returns area', null, 'daily', 1, 'staff', 60),
  ('wet', 'dosing', 'Check the chemical dosing lines and pumps for leaks', null, 'weekly', 1, 'staff', 70),
  ('wet', null, 'Wash out laundry trolleys and baskets', null, 'weekly', 5, 'staff', 80),
  ('wet', 'washers', 'Check washer door seals for wear or tears', null, 'weekly', 1, 'staff', 90),
  ('wet', null, 'Check the eye wash station works and is clean', null, 'monthly', 1, 'staff', 100),
  ('wet', null, 'Check the safety data sheets folder is current', 'One current SDS for every chemical on site.', 'monthly', 1, 'staff', 110),
  ('wet', 'dosing', 'Chemical supplier dosing check', null, 'monthly', 1, 'provider', 120),
  ('wet', 'washers', 'Washer extractor service', null, 'half_yearly', 1, 'provider', 130),

  -- Dryer area
  ('dryer', 'dryers', 'Clean the lint screen on every dryer', 'Start of the day, and again mid-shift on heavy days. Lint is a fire risk.', 'daily', 1, 'staff', 10),
  ('dryer', null, 'Sweep lint from the floor, behind and between the dryers', null, 'daily', 1, 'staff', 20),
  ('dryer', null, 'Empty the lint bins', null, 'daily', 1, 'staff', 30),
  ('dryer', null, 'Keep the area clear', 'No garments, bags or plastic stored against the dryers.', 'daily', 1, 'staff', 40),
  ('dryer', 'dryers', 'Vacuum lint from the lint compartments and around the burners', 'Dryers off and cool.', 'weekly', 5, 'staff', 50),
  ('dryer', 'dryers', 'Wipe down dryer fronts and doors', null, 'weekly', 5, 'staff', 60),
  ('dryer', 'dryers', 'Check dryer door seals and lint screens for damage', null, 'monthly', 1, 'staff', 70),
  ('dryer', 'dryers', 'Exhaust duct clean', null, 'yearly', 1, 'provider', 80),
  ('dryer', 'dryers', 'Dryer gas and electrical service', null, 'yearly', 1, 'provider', 90),

  -- Press area
  ('press', 'finisher', 'Clean the lint traps on the press free finisher', null, 'daily', 1, 'staff', 10),
  ('press', 'presses', 'Wipe down press heads, bucks and ironing tables', null, 'daily', 1, 'staff', 20),
  ('press', 'presses', 'Check press covers and pads', 'Report scorched, torn or worn covers.', 'daily', 1, 'staff', 30),
  ('press', null, 'Sweep the floor, empty bins, tidy hangers and plastic', null, 'daily', 1, 'staff', 40),
  ('press', null, 'Clean the spotting board and tidy the spotting chemicals', null, 'weekly', 5, 'staff', 50),
  ('press', 'presses', 'Check steam hoses, irons and traps for leaks', null, 'weekly', 1, 'staff', 60),
  ('press', 'finisher', 'Clean out the finisher filters', null, 'monthly', 1, 'staff', 70),
  ('press', 'presses', 'Clean the vacuum table filters and under the tables', null, 'monthly', 1, 'staff', 80),
  ('press', 'finisher', 'Finisher service', null, 'yearly', 1, 'provider', 90),
  ('press', 'presses', 'Press and iron service', null, 'yearly', 1, 'provider', 100),

  -- Front shop
  ('front-shop', null, 'Sweep and mop the shop floor', null, 'daily', 1, 'staff', 10),
  ('front-shop', null, 'Wipe the counter, screen, EFTPOS terminal and pens', null, 'daily', 1, 'staff', 20),
  ('front-shop', null, 'Clean the glass on the front door and windows', null, 'daily', 1, 'staff', 30),
  ('front-shop', null, 'Empty the bins', null, 'daily', 1, 'staff', 40),
  ('front-shop', null, 'Tidy the garment rail, conveyor and counter area', null, 'daily', 1, 'staff', 50),
  ('front-shop', null, 'Dust shelves, the conveyor frame and displays', null, 'weekly', 1, 'staff', 60),
  ('front-shop', null, 'Sweep the footpath outside the shop entrance', null, 'weekly', 1, 'staff', 70),
  ('front-shop', null, 'Check signage, lights and posters; take down expired promotions', null, 'monthly', 1, 'staff', 80),
  ('front-shop', null, 'Clean behind the counter and under the conveyor', null, 'monthly', 1, 'staff', 90),

  -- Restoration area
  ('restoration', null, 'Sweep and mop the floor', null, 'daily', 1, 'staff', 10),
  ('restoration', null, 'Keep every job bagged, tagged and separate', 'No mixing items between claims.', 'daily', 1, 'staff', 20),
  ('restoration', null, 'Wipe down benches and sorting tables', null, 'daily', 1, 'staff', 30),
  ('restoration', null, 'Empty bins; contaminated waste in the right bin', null, 'daily', 1, 'staff', 40),
  ('restoration', null, 'Clean the ozone machine filters and store it safely', null, 'weekly', 5, 'staff', 50),
  ('restoration', null, 'Tidy and label the shelving and racks', null, 'weekly', 5, 'staff', 60),
  ('restoration', null, 'Check PPE stock: masks, gloves, eye protection', 'Tell the office what needs ordering.', 'monthly', 1, 'staff', 70),
  ('restoration', null, 'Deep clean the restoration wash area', null, 'monthly', 1, 'staff', 80),

  -- Dispatch
  ('dispatch', null, 'Sweep the floor', null, 'daily', 1, 'staff', 10),
  ('dispatch', null, 'Tidy the racks; nothing left on the floor', null, 'daily', 1, 'staff', 20),
  ('dispatch', null, 'Clear hanger offcuts, plastic and tickets; empty bins', null, 'daily', 1, 'staff', 30),
  ('dispatch', null, 'Keep the loading door and walkway clear', null, 'daily', 1, 'staff', 40),
  ('dispatch', 'bagger', 'Clean the bagging machine and check the plastic roll stock', null, 'weekly', 1, 'staff', 50),
  ('dispatch', null, 'Wipe down racks and rails', null, 'weekly', 5, 'staff', 60),
  ('dispatch', null, 'Clean behind and under the racks', null, 'monthly', 1, 'staff', 70),

  -- Laundry dispatch
  ('laundry-dispatch', null, 'Sweep and mop the floor', null, 'daily', 1, 'staff', 10),
  ('laundry-dispatch', null, 'Wipe down the folding tables', null, 'daily', 1, 'staff', 20),
  ('laundry-dispatch', null, 'Empty and return the linen trolleys', null, 'daily', 1, 'staff', 30),
  ('laundry-dispatch', null, 'Empty the bins', null, 'daily', 1, 'staff', 40),
  ('laundry-dispatch', null, 'Stack linen bags and customer bags tidily', null, 'daily', 1, 'staff', 50),
  ('laundry-dispatch', null, 'Wash the linen trolleys and cages', null, 'weekly', 5, 'staff', 60),
  ('laundry-dispatch', null, 'Clean the shelving', null, 'weekly', 5, 'staff', 70),
  ('laundry-dispatch', null, 'Clean behind and under the tables; check the scales are clean and zeroed', null, 'monthly', 1, 'staff', 80)
)
insert into public.clean_tasks (business_id, area_id, equipment_id, title, detail, frequency,
                                weekdays, due_weekday, done_by, seq)
select b.id, a.id, e.id, v.title, v.detail, v.freq,
       case when v.area = 'front-shop' then '{1,2,3,4,5,6}'::smallint[] else '{1,2,3,4,5}'::smallint[] end,
       v.wd, v.done_by, v.seq
  from b cross join v
  join public.clean_areas a on a.business_id = b.id and a.slug = v.area
  left join public.equipment e on e.business_id = b.id and e.slug = v.equip
 where not exists (select 1 from public.clean_tasks t where t.area_id = a.id and t.title = v.title);
