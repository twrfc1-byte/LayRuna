-- Resume where the learner left off (Classroom lesson, deck, Café), on any device.
-- One row per learner × kind × layer × target language; deleted (or marked complete) when finished.
-- Shared by iOS and web — see supabase/functions/ai-tutor/CONTRACT.md "Resume where you left off".

create table if not exists public.learning_sessions (
  user_id     uuid        not null references auth.users (id) on delete cascade,
  kind        text        not null check (kind in ('lesson', 'cafe', 'deck')),
  layer_code  text        not null check (char_length(layer_code) between 1 and 20),
  target_lang text        not null check (char_length(target_lang) between 2 and 12),
  state       jsonb       not null default '{}'::jsonb check (pg_column_size(state) <= 65536),
  updated_at  timestamptz not null default now(),
  primary key (user_id, kind, layer_code, target_lang)
);

comment on table public.learning_sessions is
  'In-progress Classroom lessons, decks and Café scenes, so every app resumes where the learner left off.';

alter table public.learning_sessions enable row level security;

drop policy if exists "learning_sessions owner select" on public.learning_sessions;
drop policy if exists "learning_sessions owner insert" on public.learning_sessions;
drop policy if exists "learning_sessions owner update" on public.learning_sessions;
drop policy if exists "learning_sessions owner delete" on public.learning_sessions;

create policy "learning_sessions owner select" on public.learning_sessions
  for select to authenticated using (user_id = auth.uid());
create policy "learning_sessions owner insert" on public.learning_sessions
  for insert to authenticated with check (user_id = auth.uid());
create policy "learning_sessions owner update" on public.learning_sessions
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "learning_sessions owner delete" on public.learning_sessions
  for delete to authenticated using (user_id = auth.uid());

revoke all on public.learning_sessions from anon;
grant select, insert, update, delete on public.learning_sessions to authenticated;

create index if not exists learning_sessions_user_updated on public.learning_sessions (user_id, updated_at desc);
