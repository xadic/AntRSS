-- AntRSS 共享空间后端（Supabase / PostgreSQL）
--
-- 使用方式：在 Supabase 控制台的 SQL Editor 中整段执行本文件。
-- 共享空间与同步账号绑定：未配置同步服务或未登录时，客户端不会访问这些表。
--
-- 权限模型（RLS）：
--   * 空间、成员、文章仅对成员可见；
--   * 创建者自动成为成员并可邀请 / 移除成员、删除空间；
--   * 成员可以在空间里分享文章，分享者本人或创建者可以移除文章；
--   * 邀请成员只能通过 space_invite() 按邮箱添加（需要读取 auth.users）。

-- ---------------------------------------------------------------------------
-- 表结构
-- ---------------------------------------------------------------------------

create table if not exists public.shared_spaces (
  id          uuid        primary key default gen_random_uuid(),
  name        text        not null check (char_length(trim(name)) between 1 and 60),
  description text        not null default '' check (char_length(description) <= 300),
  owner_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  owner_email text        not null default lower(coalesce(auth.jwt() ->> 'email', '')),
  created_at  timestamptz not null default now()
);

create table if not exists public.shared_space_members (
  space_id  uuid        not null references public.shared_spaces (id) on delete cascade,
  user_id   uuid        not null references auth.users (id) on delete cascade,
  email     text        not null default '',
  role      text        not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (space_id, user_id)
);

create table if not exists public.shared_articles (
  id              uuid        primary key default gen_random_uuid(),
  space_id        uuid        not null references public.shared_spaces (id) on delete cascade,
  url             text        not null check (char_length(url) between 1 and 2048),
  title           text        not null default '',
  summary         text        not null default '',
  author          text        not null default '',
  source_name     text        not null default '',
  image_url       text,
  shared_by       uuid        default auth.uid() references auth.users (id) on delete set null,
  shared_by_email text        not null default lower(coalesce(auth.jwt() ->> 'email', '')),
  shared_at       timestamptz not null default now(),
  unique (space_id, url)
);

create index if not exists shared_space_members_user_idx
  on public.shared_space_members (user_id);

create index if not exists shared_articles_space_idx
  on public.shared_articles (space_id, shared_at desc);

-- ---------------------------------------------------------------------------
-- 成员判断（SECURITY DEFINER：避免策略查询自身表时递归触发 RLS）
-- ---------------------------------------------------------------------------

create or replace function public.space_is_member(p_space uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.shared_space_members m
    where m.space_id = p_space and m.user_id = auth.uid()
  );
$$;

create or replace function public.space_is_owner(p_space uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.shared_spaces s
    where s.id = p_space and s.owner_id = auth.uid()
  );
$$;

-- ---------------------------------------------------------------------------
-- 创建空间时自动把创建者写入成员表
-- ---------------------------------------------------------------------------

create or replace function public.shared_spaces_add_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.shared_space_members (space_id, user_id, email, role)
  values (new.id, new.owner_id, new.owner_email, 'owner')
  on conflict (space_id, user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists shared_spaces_add_owner on public.shared_spaces;
create trigger shared_spaces_add_owner
  after insert on public.shared_spaces
  for each row execute function public.shared_spaces_add_owner();

-- ---------------------------------------------------------------------------
-- 按邮箱邀请成员：只有空间创建者可调用，邮箱必须是已注册的同步账号
-- ---------------------------------------------------------------------------

create or replace function public.space_invite(p_space uuid, p_email text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid   uuid;
  v_email text := lower(trim(p_email));
begin
  if auth.uid() is null then
    raise exception '请先登录同步账号';
  end if;
  if not public.space_is_owner(p_space) then
    raise exception '只有空间创建者可以邀请成员';
  end if;
  if v_email = '' or position('@' in v_email) = 0 then
    raise exception '请输入有效的邮箱地址';
  end if;

  select u.id into v_uid
  from auth.users u
  where lower(u.email) = v_email
  limit 1;

  if v_uid is null then
    raise exception '该邮箱尚未注册同步账号，请对方先用该邮箱登录一次 AntRSS';
  end if;
  if v_uid = auth.uid() then
    raise exception '不需要邀请自己';
  end if;

  insert into public.shared_space_members (space_id, user_id, email, role)
  values (p_space, v_uid, v_email, 'member')
  on conflict (space_id, user_id) do nothing;
  return v_email;
end;
$$;

-- ---------------------------------------------------------------------------
-- 行级权限
-- ---------------------------------------------------------------------------

alter table public.shared_spaces enable row level security;
alter table public.shared_space_members enable row level security;
alter table public.shared_articles enable row level security;

-- shared_spaces：成员可读，登录用户可建（只能以自己为创建者），创建者可删
-- 注意：INSERT ... RETURNING（客户端 .insert().select()）会同时校验 SELECT 策略，
-- 此时 AFTER INSERT 触发器尚未写入成员行，所以创建者本人必须能直接读到自己的空间。
drop policy if exists "shared_spaces_select_members" on public.shared_spaces;
create policy "shared_spaces_select_members"
  on public.shared_spaces for select
  to authenticated
  using (owner_id = auth.uid() or public.space_is_member(id));

drop policy if exists "shared_spaces_insert_owner" on public.shared_spaces;
create policy "shared_spaces_insert_owner"
  on public.shared_spaces for insert
  to authenticated
  with check (owner_id = auth.uid());

drop policy if exists "shared_spaces_delete_owner" on public.shared_spaces;
create policy "shared_spaces_delete_owner"
  on public.shared_spaces for delete
  to authenticated
  using (owner_id = auth.uid());

-- shared_space_members：同空间成员可读；创建者可移除他人、成员可退出自己；
-- 创建者那一行不可删除（避免空间没有拥有者）；不开放直接 insert（走触发器 / RPC）
drop policy if exists "shared_space_members_select" on public.shared_space_members;
create policy "shared_space_members_select"
  on public.shared_space_members for select
  to authenticated
  using (user_id = auth.uid() or public.space_is_member(space_id));

drop policy if exists "shared_space_members_delete" on public.shared_space_members;
create policy "shared_space_members_delete"
  on public.shared_space_members for delete
  to authenticated
  using (
    role <> 'owner'
    and (public.space_is_owner(space_id) or user_id = auth.uid())
  );

-- shared_articles：成员可读、可分享（必须以自己名义），分享者本人或创建者可移除
drop policy if exists "shared_articles_select_members" on public.shared_articles;
create policy "shared_articles_select_members"
  on public.shared_articles for select
  to authenticated
  using (public.space_is_member(space_id));

drop policy if exists "shared_articles_insert_members" on public.shared_articles;
create policy "shared_articles_insert_members"
  on public.shared_articles for insert
  to authenticated
  with check (public.space_is_member(space_id) and shared_by = auth.uid());

drop policy if exists "shared_articles_delete" on public.shared_articles;
create policy "shared_articles_delete"
  on public.shared_articles for delete
  to authenticated
  using (shared_by = auth.uid() or public.space_is_owner(space_id));

-- ---------------------------------------------------------------------------
-- 显式授权
--
-- Data API（PostgREST）以 authenticated 角色执行查询；RLS 策略里调用的
-- 辅助函数同样需要该角色的 EXECUTE 权限。缺少这些授权时查询会直接报
-- `42501 permission denied`，因此在这里显式补齐（可重复执行）。
-- ---------------------------------------------------------------------------

grant usage on schema public to authenticated;

grant select, insert, update, delete on table public.shared_spaces to authenticated;
grant select, insert, update, delete on table public.shared_space_members to authenticated;
grant select, insert, update, delete on table public.shared_articles to authenticated;

revoke all on function public.space_is_member(uuid) from public;
revoke all on function public.space_is_owner(uuid) from public;
revoke all on function public.space_invite(uuid, text) from public;
revoke all on function public.shared_spaces_add_owner() from public;

grant execute on function public.space_is_member(uuid) to authenticated;
grant execute on function public.space_is_owner(uuid) to authenticated;
grant execute on function public.space_invite(uuid, text) to authenticated;
