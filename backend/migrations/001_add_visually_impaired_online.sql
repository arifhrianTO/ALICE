-- Status online/offline perangkat tunanetra.
--
-- Dijalankan sekali oleh admin database (user postgres), bukan app_user:
--   docker compose exec -T db psql -U postgres -d db_alice \
--     -v ON_ERROR_STOP=1 < backend/migrations/001_add_visually_impaired_online.sql
--
-- Setelah kolom ini ada, backend menghitung online dari:
--   is_online = true DAN last_seen_at <= 45 detik yang lalu.
-- Logout mengubah is_online menjadi false.

ALTER TABLE public.visually_impaired
    ADD COLUMN IF NOT EXISTS is_online boolean NOT NULL DEFAULT false;
