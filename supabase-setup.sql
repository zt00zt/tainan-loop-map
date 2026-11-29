-- 府城迴圈小地圖：雲端資料庫設定
-- 在 Supabase 專案的 SQL Editor 貼上整份，按 Run 一次即可。

-- 1. 打卡紀錄：每個人只能讀寫自己的
create table if not exists public.checkins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  place text not null,
  date date not null,
  note text not null default '' check (char_length(note) <= 1000),
  mood text not null default '',
  photos jsonb not null default '[]'::jsonb,
  ts bigint,
  created_at timestamptz not null default now()
);
create index if not exists checkins_user_idx on public.checkins (user_id);
alter table public.checkins enable row level security;
drop policy if exists "checkins own rows" on public.checkins;
create policy "checkins own rows" on public.checkins
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- 2. 收藏與蓋章（☆ 和 印）
create table if not exists public.prefs (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  favs jsonb not null default '[]'::jsonb,
  done jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.prefs enable row level security;
drop policy if exists "prefs own row" on public.prefs;
create policy "prefs own row" on public.prefs
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- 3. 照片：私人空間，每人一個資料夾，只有本人看得到
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', false, 5242880, array['image/jpeg'])
on conflict (id) do nothing;

drop policy if exists "photos own read" on storage.objects;
drop policy if exists "photos own insert" on storage.objects;
drop policy if exists "photos own delete" on storage.objects;
create policy "photos own read" on storage.objects for select to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "photos own insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "photos own delete" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- 4. 讓登入的使用者可以存取資料表（新專案預設沒有開）
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.checkins, public.prefs to authenticated;

-- 5. 瀏覽次數
create table if not exists public.site_stats (id text primary key, views bigint not null default 0);
alter table public.site_stats enable row level security;
insert into public.site_stats (id, views) values ('home', 0) on conflict (id) do nothing;
create or replace function public.hit_view() returns bigint language sql security definer set search_path = public as $$ update public.site_stats set views = views + 1 where id = 'home' returning views; $$;
create or replace function public.get_views() returns bigint language sql security definer stable set search_path = public as $$ select views from public.site_stats where id = 'home'; $$;
revoke all on function public.hit_view() from public; revoke all on function public.get_views() from public;
grant execute on function public.hit_view() to anon, authenticated; grant execute on function public.get_views() to anon, authenticated;
