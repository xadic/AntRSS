-- AntRSS 多端同步后端（Supabase / PostgreSQL）
--
-- 使用方式：在 Supabase 控制台的 SQL Editor 中整段执行。
-- 客户端只通过 sync_push / sync_pull 两个 RPC 读写，行级权限由 auth.uid() 保证。

-- 全局单调递增序号：插入与更新都取新值，保证任何修改都能被增量拉取到
create sequence if not exists public.sync_rows_seq;

create table if not exists public.sync_rows (
  user_id    uuid        not null references auth.users (id) on delete cascade,
  table_name text        not null,
  row_key    text        not null,
  payload    jsonb       not null default '{}'::jsonb,
  -- 毫秒时间戳，与客户端一致，避免时区与精度问题
  updated_at bigint      not null,
  -- 非空表示删除墓碑，客户端据此删除本地数据
  deleted_at bigint,
  device_id  text        not null default '',
  -- 每行单调递增序号，客户端按它做增量拉取
  seq        bigint      not null default nextval('public.sync_rows_seq'),
  primary key (user_id, table_name, row_key)
);

create index if not exists sync_rows_user_seq_idx
  on public.sync_rows (user_id, seq);

alter table public.sync_rows enable row level security;

-- 客户端不直接读写表，仅允许读取自己的行（便于排查问题）
drop policy if exists "sync_rows_select_own" on public.sync_rows;
create policy "sync_rows_select_own"
  on public.sync_rows for select
  to authenticated
  using (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- 上传：逐行 LWW
-- 更新时间大者胜；时间相同时设备 ID 字典序大者胜，保证多端收敛一致。
-- ---------------------------------------------------------------------------
create or replace function public.sync_push(p_rows jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  r jsonb;
begin
  if v_user is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;

  for r in
    select value from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb))
  loop
    -- 缺少关键字段的行直接跳过，避免脏数据写入
    if coalesce(r ->> 'table_name', '') = ''
       or coalesce(r ->> 'row_key', '') = '' then
      continue;
    end if;

    insert into public.sync_rows as t (
      user_id, table_name, row_key, payload, updated_at, deleted_at, device_id
    )
    values (
      v_user,
      r ->> 'table_name',
      r ->> 'row_key',
      coalesce(r -> 'payload', '{}'::jsonb),
      coalesce((r ->> 'updated_at')::bigint, 0),
      nullif(r ->> 'deleted_at', '')::bigint,
      coalesce(r ->> 'device_id', '')
    )
    on conflict (user_id, table_name, row_key) do update
      set payload    = excluded.payload,
          updated_at = excluded.updated_at,
          deleted_at = excluded.deleted_at,
          device_id  = excluded.device_id,
          -- 修改也要换新序号，否则已拉取过该行的设备看不到这次变更
          seq        = nextval('public.sync_rows_seq')
      where (excluded.updated_at, excluded.device_id)
          > (t.updated_at, t.device_id);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 拉取：按 seq 增量返回
-- ---------------------------------------------------------------------------
create or replace function public.sync_pull(
  p_since_seq bigint default 0,
  p_max_rows  int    default 200
)
returns table (
  table_name text,
  row_key    text,
  payload    jsonb,
  updated_at bigint,
  deleted_at bigint,
  device_id  text,
  seq        bigint
)
language sql
security definer
set search_path = public
as $$
  select s.table_name,
         s.row_key,
         s.payload,
         s.updated_at,
         s.deleted_at,
         s.device_id,
         s.seq
  from public.sync_rows s
  where s.user_id = auth.uid()
    and s.seq > coalesce(p_since_seq, 0)
  order by s.seq
  limit least(greatest(coalesce(p_max_rows, 200), 1), 500);
$$;

revoke all on function public.sync_push(jsonb) from public, anon;
revoke all on function public.sync_pull(bigint, int) from public, anon;
grant execute on function public.sync_push(jsonb) to authenticated;
grant execute on function public.sync_pull(bigint, int) to authenticated;

-- ---------------------------------------------------------------------------
-- 可选：清理 30 天前的删除墓碑
-- 需要启用 pg_cron 扩展；也可以手动定期执行。
-- ---------------------------------------------------------------------------
-- create extension if not exists pg_cron;
-- select cron.schedule(
--   'antrss-purge-tombstones',
--   '0 3 * * *',
--   $$
--     delete from public.sync_rows
--     where deleted_at is not null
--       and deleted_at < (extract(epoch from now()) * 1000 - 2592000000)::bigint;
--   $$
-- );
