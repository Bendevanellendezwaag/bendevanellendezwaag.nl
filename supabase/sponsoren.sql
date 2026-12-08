-- ============================================================
--  Bende van Ellende — sponsorbeheer (alleen de beheerder)
--
--  Voer uit in Supabase: SQL Editor -> New query -> plakken -> Run.
--  Mag vaker draaien: het maakt niets kapot en leegt niets.
--  Vereist leden.sql (de functie is_beheerder()).
--
--  sponsoren          één rij per sponsor (bedrijf of familie/vriend), met de
--                     gegevens die later op een factuur komen
--  sponsorbijdragen   per sponsor per jaar: bedrag of iets in natura, en hoe
--                     het staat (contact, factuur, ontvangen)
--  sponsorjaren       de carnavalsjaren in het overzicht + eigen inleg
--
--  Lezen en schrijven kan alleen de beheerder: de lijst bevat e-mailadressen.
-- ============================================================

create table if not exists public.sponsoren (
  id            uuid primary key default gen_random_uuid(),
  naam          text not null check (char_length(naam) between 1 and 120),
  soort         text not null default 'zakelijk' check (soort in ('zakelijk', 'familie')),
  contact_via   text,          -- wie van de bende het contact heeft
  benadering    text check (benadering in ('fysiek', 'mail', 'app')),
  email         text,
  telefoon      text,
  contactpersoon text,         -- naam bij de sponsor (voor op de factuur)
  adres         text,
  postcode      text,
  plaats        text,
  kvk           text,
  btw           text,
  notitie       text,
  aangemaakt_op timestamptz not null default now()
);
alter table public.sponsoren enable row level security;

create table if not exists public.sponsorjaren (
  jaar        int primary key check (jaar between 2000 and 2100),
  eigen_inleg numeric(10, 2),
  notitie     text
);
alter table public.sponsorjaren enable row level security;

create table if not exists public.sponsorbijdragen (
  id          uuid primary key default gen_random_uuid(),
  sponsor     uuid not null references public.sponsoren (id) on delete cascade,
  jaar        int not null references public.sponsorjaren (jaar) on delete cascade,
  bedrag      numeric(10, 2) check (bedrag >= 0),  -- 0 = benaderd, maar niets dit jaar
  natura      text,                                -- bijv. 'Bouwplaats', 'Frituur', 'Hout'
  contact     boolean not null default false,      -- al contact gehad
  reactie     boolean not null default false,      -- al reactie gekregen
  betaalwijze text check (betaalwijze in ('factuur', 'tikkie', 'contant')),
  factuurnr   text,
  ontvangen   boolean not null default false,
  uitnodiging boolean not null default false,      -- uitnodiging sponsoravond verstuurd
  notitie     text,
  unique (sponsor, jaar)
);
alter table public.sponsorbijdragen enable row level security;
create index if not exists sponsorbijdragen_jaar on public.sponsorbijdragen (jaar);

drop policy if exists "sponsoren beheer" on public.sponsoren;
create policy "sponsoren beheer" on public.sponsoren
  for all to authenticated
  using (public.is_beheerder()) with check (public.is_beheerder());

drop policy if exists "sponsorjaren beheer" on public.sponsorjaren;
create policy "sponsorjaren beheer" on public.sponsorjaren
  for all to authenticated
  using (public.is_beheerder()) with check (public.is_beheerder());

drop policy if exists "sponsorbijdragen beheer" on public.sponsorbijdragen;
create policy "sponsorbijdragen beheer" on public.sponsorbijdragen
  for all to authenticated
  using (public.is_beheerder()) with check (public.is_beheerder());

revoke all on public.sponsoren, public.sponsorjaren, public.sponsorbijdragen from anon;

insert into public.sponsorjaren (jaar) values (2024), (2025), (2026), (2027)
on conflict (jaar) do nothing;

-- ---------------------------------------------------------------- facturen (30-10-2026)

-- Officiële naam op de factuur (bijv. 'HekoNed Engineering B.V.'); leeg = gewone naam.
alter table public.sponsoren add column if not exists factuurnaam text;
alter table public.sponsorbijdragen add column if not exists factuurdatum date;
-- Bedrag op de factuur als dat afwijkt van wat de sponsor echt bijdraagt (bijv. factuur 1000,
-- sponsoring 500). Leeg = factuur gebruikt bedrag. Overzichten tellen altijd bedrag.
alter table public.sponsorbijdragen add column if not exists factuurbedrag numeric(10, 2) check (factuurbedrag >= 0);

-- Vaste teksten en bankgegevens van de factuur: één rij.
create table if not exists public.factuurinstellingen (
  id               int primary key default 1 check (id = 1),
  iban             text,
  tnv              text,
  email            text,
  intro            text,
  omschrijving     text,
  slot             text,
  afbeelding       text,   -- pad in de bucket themafotos, of een url
  afbeelding_tekst text,
  volg             text
);
alter table public.factuurinstellingen enable row level security;

drop policy if exists "factuurinstellingen beheer" on public.factuurinstellingen;
create policy "factuurinstellingen beheer" on public.factuurinstellingen
  for all to authenticated
  using (public.is_beheerder()) with check (public.is_beheerder());

revoke all on public.factuurinstellingen from anon;

insert into public.factuurinstellingen (id, intro, omschrijving, slot, afbeelding_tekst, volg)
values (
  1,
  'Uw bijdrage is enorm waardevol voor ons, wij zetten dit jaar weer alles op alles om u te verbazen. Tot ziens bij de sponsoravond of de optocht!',
  'Gelieve factuurnummer en bedrijfsnaam vermelden in de omschrijving',
  'Bedankt voor uw bijdrage namens de hele groep',
  'Bouwtekening carnaval {jaar}',
  'Blijf op de hoogte van het bouwproces via onze Instagram en Facebook!')
on conflict (id) do nothing;

-- ---------------------------------------------------------------- eigen inleg per lid (30-10-2026)
--
-- Flexibele inleg: ieder lid legt een eigen bedrag in. inleggers = de leden van de
-- bende (los van de accounts, niet iedereen heeft er een). Zolang er voor een jaar
-- geen inleg per lid is ingevuld, telt sponsorjaren.eigen_inleg als totaal.

create table if not exists public.inleggers (
  id            uuid primary key default gen_random_uuid(),
  naam          text not null check (char_length(naam) between 1 and 60),
  actief        boolean not null default true,
  aangemaakt_op timestamptz not null default now()
);
alter table public.inleggers enable row level security;

create table if not exists public.inleg (
  id       uuid primary key default gen_random_uuid(),
  inlegger uuid not null references public.inleggers (id) on delete cascade,
  jaar     int not null references public.sponsorjaren (jaar) on delete cascade,
  bedrag   numeric(10, 2) check (bedrag >= 0),  -- per maand; het jaar telt 12 x dit bedrag
  betaald  boolean not null default false,
  notitie  text,
  unique (inlegger, jaar)
);
alter table public.inleg enable row level security;

drop policy if exists "inleggers beheer" on public.inleggers;
create policy "inleggers beheer" on public.inleggers
  for all to authenticated
  using (public.is_beheerder()) with check (public.is_beheerder());

drop policy if exists "inleg beheer" on public.inleg;
create policy "inleg beheer" on public.inleg
  for all to authenticated
  using (public.is_beheerder()) with check (public.is_beheerder());

revoke all on public.inleggers, public.inleg from anon;

-- ---------------------------------------------------------------- verbergen per jaar (01-11-2026)
--
-- Sponsoren die dit jaar niet meedoen kun je per jaar verbergen. Ze blijven
-- bestaan (met alle eerdere jaren); in andere jaren staan ze er gewoon.

alter table public.sponsorbijdragen add column if not exists verborgen boolean not null default false;

-- ---------------------------------------------------------------- overzicht voor leden (01-11-2026)
--
-- Leden zien (alleen lezen) welke bedrijven meedoen en voor welk bedrag. Alleen
-- bijdragen met een bedrag die de beheerder bevestigd heeft: er is een factuur
-- of toezegging (betaalwijze gekozen of factuurnummer ingevuld) of het geld is
-- al ontvangen. Bijdragen in natura (bouwschuur, frituur, ...) staan er ook in,
-- zonder bedrag. Geen contactgegevens of notities.
-- Familie & vrienden alleen als totaalbedrag (plus wat er in natura komt, zonder
-- namen): wie van de families iets geeft zien leden niet.
-- Daarnaast per jaar het totaal van de eigen inleg (niet per lid): 12 x het
-- maandbedrag per lid, of het losse totaal zolang er geen inleg per lid is.
-- De tabellen zelf blijven alleen voor de beheerder.

create or replace function public.sponsoroverzicht()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $fn$
begin
  if not public.is_lid() then
    return null;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'jaar', j.jaar,
             'inleg', case when exists (select 1 from public.inleg i where i.jaar = j.jaar and i.bedrag > 0)
                           then (select sum(i.bedrag) * 12 from public.inleg i where i.jaar = j.jaar and i.bedrag > 0)
                           else coalesce(j.eigen_inleg, 0) end,
             'familie', coalesce((
               select sum(b.bedrag)
               from public.sponsorbijdragen b
               join public.sponsoren s on s.id = b.sponsor
               where b.jaar = j.jaar and s.soort = 'familie' and b.bedrag > 0), 0),
             'familie_natura', coalesce((
               select jsonb_agg(distinct trim(b.natura))
               from public.sponsorbijdragen b
               join public.sponsoren s on s.id = b.sponsor
               where b.jaar = j.jaar and s.soort = 'familie' and not b.verborgen
                 and nullif(trim(b.natura), '') is not null), '[]'::jsonb),
             'sponsoren', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'naam', x.naam,
                        'soort', x.soort,
                        'bedrag', x.bedrag,
                        'natura', x.natura,
                        'ontvangen', x.ontvangen) order by x.bedrag desc nulls last, x.naam)
               from (
                 select s.naam, s.soort, b.ontvangen,
                        nullif(trim(b.natura), '') as natura,
                        case when b.bedrag > 0
                              and (b.betaalwijze is not null or nullif(trim(b.factuurnr), '') is not null or b.ontvangen)
                             then b.bedrag end as bedrag
                 from public.sponsorbijdragen b
                 join public.sponsoren s on s.id = b.sponsor
                 where b.jaar = j.jaar and s.soort = 'zakelijk' and not b.verborgen
               ) x
               where x.bedrag is not null or x.natura is not null
             ), '[]'::jsonb))
           order by j.jaar)
    from public.sponsorjaren j), '[]'::jsonb);
end $fn$;

revoke all on function public.sponsoroverzicht() from public, anon;

-- Familie & vrienden: een ingevuld bedrag is meteen ontvangen (geen aparte vink).
create or replace function public.familie_ontvangen()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $fn$
begin
  if (select soort from public.sponsoren where id = new.sponsor) = 'familie' then
    new.ontvangen := coalesce(new.bedrag, 0) > 0;
  end if;
  return new;
end $fn$;

drop trigger if exists sponsorbijdragen_familie_ontvangen on public.sponsorbijdragen;
create trigger sponsorbijdragen_familie_ontvangen before insert or update on public.sponsorbijdragen
  for each row execute function public.familie_ontvangen();
revoke all on function public.familie_ontvangen() from public, anon, authenticated;

-- Bestaande familiebijdragen gelijktrekken.
update public.sponsorbijdragen b
   set ontvangen = coalesce(b.bedrag, 0) > 0
  from public.sponsoren s
 where s.id = b.sponsor and s.soort = 'familie'
   and b.ontvangen is distinct from (coalesce(b.bedrag, 0) > 0);
grant execute on function public.sponsoroverzicht() to authenticated;
