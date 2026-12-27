-- FlatVibe: run once in Supabase > SQL Editor
create table profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null, age int not null check (age >= 18), gender text, job text,
  city text not null, area text, rent int not null, mode text check (mode in ('have','need')),
  move_in date, habits jsonb not null default '{}',
  dealbreakers text[] not null default '{}' check (cardinality(dealbreakers) <= 2),
  verified boolean not null default false
);
create table swipes (
  swiper uuid references profiles on delete cascade, target uuid references profiles on delete cascade,
  action text not null check (action in ('pass','save','like')),
  primary key (swiper, target), check (swiper <> target)
);
create table matches (
  id bigint generated always as identity primary key,
  a uuid not null references profiles on delete cascade, b uuid not null references profiles on delete cascade,
  unique (a, b), check (a < b)
);
create table messages (
  id bigint generated always as identity primary key,
  match_id bigint not null references matches on delete cascade,
  sender uuid not null default auth.uid() references profiles on delete cascade,
  body text not null check (length(body) between 1 and 2000), created_at timestamptz default now()
);
create table meetups (
  id bigint generated always as identity primary key,
  match_id bigint not null references matches on delete cascade,
  proposer uuid not null default auth.uid() references profiles on delete cascade,
  kind text not null, at timestamptz not null, place text not null,
  status text not null default 'proposed' check (status in ('proposed','accepted','declined'))
);
create table listings (
  id bigint generated always as identity primary key,
  owner uuid not null default auth.uid() references profiles on delete cascade,
  city text not null, area text not null, rent int not null, deposit int not null,
  details text, approved boolean not null default false
);
create table blocks (
  blocker uuid default auth.uid() references profiles on delete cascade,
  blocked uuid references profiles on delete cascade, primary key (blocker, blocked)
);
create table reports (
  id bigint generated always as identity primary key,
  reporter uuid not null default auth.uid() references profiles on delete cascade,
  reported uuid not null references profiles on delete cascade, reason text not null
);

create function is_blocked(other uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from blocks where (blocker = auth.uid() and blocked = other) or (blocker = other and blocked = auth.uid()))
$$;
create function in_match(m bigint) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from matches where id = m and auth.uid() in (a, b)
    and not is_blocked(case when a = auth.uid() then b else a end))
$$;

-- a match is created only when both people like each other
create function make_match() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.action = 'like' then
    perform pg_advisory_xact_lock(hashtext(least(new.swiper, new.target)::text || greatest(new.swiper, new.target)::text));
    if exists (select 1 from swipes where swiper = new.target and target = new.swiper and action = 'like') then
      insert into matches (a, b) values (least(new.swiper, new.target), greatest(new.swiper, new.target)) on conflict do nothing;
    end if;
  end if;
  return new;
end $$;
create trigger on_swipe after insert or update on swipes for each row execute function make_match();

create function delete_me() returns void language sql security definer set search_path = public as $$
  delete from auth.users where id = auth.uid()
$$;
revoke execute on function delete_me() from public, anon;
grant execute on function delete_me() to authenticated;

-- permissions: users can never set "verified" or "approved" themselves
revoke all on profiles, swipes, matches, messages, meetups, listings, blocks, reports from anon, authenticated;
grant select on profiles, swipes, matches, messages, meetups, listings, blocks to authenticated;
grant insert (id,name,age,gender,job,city,area,rent,mode,move_in,habits,dealbreakers),
      update (id,name,age,gender,job,city,area,rent,mode,move_in,habits,dealbreakers) on profiles to authenticated;
grant insert, update on swipes to authenticated;
grant insert (match_id, body) on messages to authenticated;
grant insert (match_id, kind, at, place), update (status) on meetups to authenticated;
grant insert (city, area, rent, deposit, details), delete on listings to authenticated;
grant insert, delete on blocks to authenticated;
grant insert (reported, reason) on reports to authenticated;

alter table profiles enable row level security;
alter table swipes enable row level security;
alter table matches enable row level security;
alter table messages enable row level security;
alter table meetups enable row level security;
alter table listings enable row level security;
alter table blocks enable row level security;
alter table reports enable row level security;

create policy p_read on profiles for select to authenticated using (not is_blocked(id));
create policy p_add on profiles for insert to authenticated with check (id = auth.uid());
create policy p_edit on profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy s_read on swipes for select to authenticated using (swiper = auth.uid());
create policy s_add on swipes for insert to authenticated with check (swiper = auth.uid() and not is_blocked(target));
create policy s_edit on swipes for update to authenticated using (swiper = auth.uid()) with check (swiper = auth.uid() and not is_blocked(target));
create policy m_read on matches for select to authenticated using (in_match(id));
create policy msg_read on messages for select to authenticated using (in_match(match_id));
create policy msg_add on messages for insert to authenticated with check (sender = auth.uid() and in_match(match_id));
create policy mt_read on meetups for select to authenticated using (in_match(match_id));
create policy mt_add on meetups for insert to authenticated with check (proposer = auth.uid() and in_match(match_id));
create policy mt_answer on meetups for update to authenticated using (in_match(match_id) and proposer <> auth.uid());
create policy l_read on listings for select to authenticated using ((approved or owner = auth.uid()) and not is_blocked(owner));
create policy l_add on listings for insert to authenticated with check (owner = auth.uid());
create policy l_del on listings for delete to authenticated using (owner = auth.uid());
create policy b_own on blocks for all to authenticated using (blocker = auth.uid()) with check (blocker = auth.uid());
create policy r_add on reports for insert to authenticated with check (reporter = auth.uid());

alter publication supabase_realtime add table messages, matches;
