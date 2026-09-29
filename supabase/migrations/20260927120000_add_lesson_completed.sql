-- Persist classroom-lesson completion in the cloud.
-- Until now lesson_completed_<code> lived only in iOS UserDefaults
-- (LocalProgressStore), so a reinstall / new device lost it and re-locked
-- layers behind the lesson gate. The web app writes this column (and falls
-- back to local storage while it doesn't exist).
alter table public.layer_progress
  add column if not exists lesson_completed boolean not null default false;

-- Backfill with the same recovery rule the clients use: a layer studied to
-- 90%+ with its café completed must have had its lesson done.
update public.layer_progress
   set lesson_completed = true
 where coalesce(progress, 0) >= 0.9 and coalesce(cafe_completed, false) = true;
