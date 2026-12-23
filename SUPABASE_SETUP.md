# Hisab Sathi — Supabase Setup Guide

## 1. Required Environment Variables
Do **not** commit real Supabase keys or service-role secrets to source control. Pass the public project URL and anon key at build/run time using `--dart-define`:

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY \
  --dart-define=SUPABASE_OAUTH_ENABLED=false
```

- `SUPABASE_URL`: Your Supabase project HTTPS base URL.
- `SUPABASE_ANON_KEY`: Public client anon key only. **Never** pass `SUPABASE_SERVICE_ROLE_KEY` into the mobile app.
- `SUPABASE_OAUTH_ENABLED`: Leave `false` unless Google/Apple OAuth providers are explicitly configured in the Supabase Auth dashboard.

## 2. Database & RLS Migrations
Apply the SQL migration scripts in order on your Supabase PostgreSQL instance (`SQL Editor` or `supabase db push`):

1. [0001_phase6_cloud_schema.sql](file:///d:/HIsab%20Sathi%20App/supabase/migrations/0001_phase6_cloud_schema.sql)
   - Creates all 27 cloud tables (`user_profiles`, `workspaces`, `workspace_members`, `workspace_settings`, `accounts`, `categories`, `transactions`, `budgets`, `savings_goals`, `recurring_transactions`, `customers`, `suppliers`, `products`, `inventory`, `stock_movements`, `invoices`, `invoice_items`, `payments`, `journal_entries`, `journal_lines`, `audit_logs`, `documents`, `device_registry`, `sync_metadata`, `sync_events`, `backup_snapshots`, `workspace_invitations`).
   - Adds financial immutability triggers (`prevent_posted_financial_delete`) and `idempotency_key` unique constraints.
2. [0002_phase6_rls_and_storage.sql](file:///d:/HIsab%20Sathi%20App/supabase/migrations/0002_phase6_rls_and_storage.sql)
   - Defines `current_profile_id()`, `has_workspace_role()`, and `accept_workspace_invitation(raw_token_hash)`.
   - Enables Row Level Security (`ENABLE ROW LEVEL SECURITY`) on all 27 tables with strict 5-role policies (`owner`, `admin`, `accountant`, `staff`, `viewer`).
   - Creates private Storage bucket `hisab-private-documents` (`10 MB` file limit; `image/jpeg`, `image/png`, `application/pdf`) and workspace-scoped storage RLS policies.

## 3. Authentication & Email Setup
In Supabase Dashboard -> **Authentication -> Providers -> Email**:
- Enable **Email/Password**.
- Enable **Confirm email** for production email verification (`resendVerificationEmail` uses `/auth/v1/resend`).
- Configure password reset redirect URLs for your deep link scheme if using mobile password recovery links.

## 4. Verification Note
Live Supabase deployment was **not** executed during this offline implementation phase; SQL scripts were authored cleanly against PostgreSQL 15+ / Supabase syntax, and client/RLS behaviors were verified end-to-end against `_FakeRlsSupabaseGateway` in [phase6_cloud_sync_test.dart](file:///d:/HIsab%20Sathi%20App/test/phase6_cloud_sync_test.dart).
