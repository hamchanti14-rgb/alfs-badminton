create extension if not exists pgcrypto;
create table if not exists public.players(id uuid primary key references auth.users(id) on delete cascade,email text,full_name text,city text,category text,club text,bio text,photo_url text,updated_at timestamptz default now());
create table if not exists public.tournament_entries(id uuid primary key default gen_random_uuid(),player_id uuid not null references public.players(id) on delete cascade,tournament_name text not null,year integer not null default extract(year from now()),category text,result text not null default 'Participated',award text,created_at timestamptz default now());
create table if not exists public.matches(id uuid primary key default gen_random_uuid(),player_id uuid not null references public.players(id) on delete cascade,opponent text not null,category text,result text not null check(result in ('win','loss')),score text,tournament_name text,played_at timestamptz default now());
alter table public.players enable row level security; alter table public.tournament_entries enable row level security; alter table public.matches enable row level security;
create policy "Players view profiles" on public.players for select to authenticated using (true);
create policy "Players insert own profile" on public.players for insert to authenticated with check (auth.uid()=id);
create policy "Players update own profile" on public.players for update to authenticated using (auth.uid()=id) with check (auth.uid()=id);
create policy "Players view own tournament entries" on public.tournament_entries for select to authenticated using (auth.uid()=player_id);
create policy "Players add own tournament entries" on public.tournament_entries for insert to authenticated with check (auth.uid()=player_id);
create policy "Players view own matches" on public.matches for select to authenticated using (auth.uid()=player_id);
create policy "Players add own matches" on public.matches for insert to authenticated with check (auth.uid()=player_id);
insert into storage.buckets(id,name,public) values ('player-photos','player-photos',true) on conflict(id) do nothing;
create policy "Anyone can view player photos" on storage.objects for select using (bucket_id='player-photos');
create policy "Players upload own photo" on storage.objects for insert to authenticated with check (bucket_id='player-photos' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "Players update own photo" on storage.objects for update to authenticated using (bucket_id='player-photos' and (storage.foldername(name))[1]=auth.uid()::text) with check (bucket_id='player-photos' and (storage.foldername(name))[1]=auth.uid()::text);

-- Public player cards: exposes player profile details and summary statistics, never email addresses.
create or replace view public.public_player_cards as
select p.id,p.full_name,p.city,p.category,p.club,p.bio,p.photo_url,
       coalesce(m.wins,0)::integer as wins,
       coalesce(m.losses,0)::integer as losses,
       coalesce(t.tournaments,0)::integer as tournaments,
       coalesce(t.achievements,'') as achievements,
       coalesce(t.tournament_history,'') as tournament_history
from public.players p
left join (
  select player_id,
         count(*) filter (where result='win') as wins,
         count(*) filter (where result='loss') as losses
  from public.matches group by player_id
) m on m.player_id=p.id
left join (
  select player_id,count(*) as tournaments,
         string_agg(distinct award,' · ') filter (where coalesce(award,'')<>'') as achievements,
         string_agg(tournament_name || ' — ' || result || ' (' || year::text || ')',' · ' order by tournament_name || ' — ' || result || ' (' || year::text || ')') as tournament_history
  from public.tournament_entries group by player_id
) t on t.player_id=p.id;
grant select on public.public_player_cards to anon, authenticated;

-- Player and tournament photo gallery.
create table if not exists public.player_gallery(
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references public.players(id) on delete cascade,
  photo_url text not null,
  tournament_name text,
  caption text,
  created_at timestamptz default now()
);
alter table public.player_gallery enable row level security;
do $$ begin
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='player_gallery' and policyname='Public can view player gallery') then
    create policy "Public can view player gallery" on public.player_gallery for select using (true);
  end if;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='player_gallery' and policyname='Players add own gallery photos') then
    create policy "Players add own gallery photos" on public.player_gallery for insert to authenticated with check (auth.uid()=player_id);
  end if;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='player_gallery' and policyname='Players delete own gallery photos') then
    create policy "Players delete own gallery photos" on public.player_gallery for delete to authenticated using (auth.uid()=player_id);
  end if;
end $$;
