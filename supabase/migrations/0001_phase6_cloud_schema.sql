-- ============================================================================
-- HISAB SATHI — PHASE 6: POSTGRESQL SCHEMA MIGRATION (SUPABASE)
-- Maps SQLite/Drift v4 local-first schema to PostgreSQL with UUID PKs,
-- BIGINT integer paisa monetary fields, TIMESTAMPTZ, foreign-key integrity,
-- accounting immutability triggers, and transactional sync/backup support.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ----------------------------------------------------------------------------
-- 1. IDENTITY, WORKSPACES, COLLABORATION & DEVICES
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.user_profiles (
  id UUID PRIMARY KEY,
  auth_subject_id UUID UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL,
  full_name TEXT NOT NULL,
  email TEXT,
  phone TEXT,
  avatar_url TEXT,
  preferred_language TEXT NOT NULL DEFAULT 'en',
  is_local_only BOOLEAN NOT NULL DEFAULT FALSE,
  account_status TEXT NOT NULL DEFAULT 'active'
    CHECK (account_status IN ('active', 'deletion_requested', 'deleted')),
  last_login_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.workspaces (
  id UUID PRIMARY KEY,
  owner_user_id UUID NOT NULL REFERENCES public.user_profiles(id),
  name TEXT NOT NULL,
  workspace_type TEXT NOT NULL CHECK (workspace_type IN ('personal', 'business')),
  business_category TEXT,
  currency_code TEXT NOT NULL DEFAULT 'NPR',
  is_default BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_pg_workspaces_owner ON public.workspaces(owner_user_id);

CREATE TABLE IF NOT EXISTS public.workspace_members (
  id UUID PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.user_profiles(id),
  role TEXT NOT NULL DEFAULT 'owner'
    CHECK (role IN ('owner', 'admin', 'accountant', 'staff', 'viewer')),
  membership_status TEXT NOT NULL DEFAULT 'active'
    CHECK (membership_status IN ('active', 'invited', 'revoked')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ,
  UNIQUE (workspace_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_pg_ws_members_user ON public.workspace_members(user_id);

CREATE TABLE IF NOT EXISTS public.workspace_invitations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id) ON DELETE CASCADE,
  invited_by_user_id UUID NOT NULL REFERENCES public.user_profiles(id),
  invited_email TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('admin', 'accountant', 'staff', 'viewer')),
  token_hash TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'accepted', 'revoked', 'expired')),
  expires_at TIMESTAMPTZ NOT NULL,
  accepted_by_user_id UUID REFERENCES public.user_profiles(id),
  accepted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.workspace_settings (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL UNIQUE REFERENCES public.workspaces(id) ON DELETE CASCADE,
  default_language TEXT NOT NULL DEFAULT 'en',
  currency_code TEXT NOT NULL DEFAULT 'NPR',
  app_lock_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  voice_confirm_required BOOLEAN NOT NULL DEFAULT TRUE,
  business_address TEXT,
  business_phone TEXT,
  business_email TEXT,
  pan_number TEXT,
  vat_number TEXT,
  default_tax_rate_bps INTEGER NOT NULL DEFAULT 0,
  is_tax_inclusive BOOLEAN NOT NULL DEFAULT FALSE,
  allow_negative_stock BOOLEAN NOT NULL DEFAULT FALSE,
  business_logo_path TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

CREATE TABLE IF NOT EXISTS public.device_registry (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  device_name TEXT NOT NULL,
  platform TEXT NOT NULL,
  app_version TEXT NOT NULL DEFAULT '1.0.0',
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'revoked')),
  last_sync_at TIMESTAMPTZ,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  sync_status TEXT NOT NULL DEFAULT 'synced'
);
CREATE INDEX IF NOT EXISTS idx_pg_devices_user ON public.device_registry(user_id);

-- ----------------------------------------------------------------------------
-- 2. PERSONAL FINANCE TABLES (INTEGER PAISA)
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.accounts (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  name TEXT NOT NULL,
  account_kind TEXT NOT NULL,
  code TEXT,
  opening_balance_paisa BIGINT NOT NULL DEFAULT 0,
  current_balance_paisa BIGINT NOT NULL DEFAULT 0,
  currency_code TEXT NOT NULL DEFAULT 'NPR',
  is_system_account BOOLEAN NOT NULL DEFAULT FALSE,
  is_archived BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_pg_accounts_ws_upd ON public.accounts(workspace_id, updated_at);

CREATE TABLE IF NOT EXISTS public.categories (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  name TEXT NOT NULL,
  name_ne TEXT,
  category_type TEXT NOT NULL CHECK (category_type IN ('income', 'expense')),
  icon_name TEXT NOT NULL DEFAULT 'category',
  color_hex TEXT NOT NULL DEFAULT '#14593E',
  is_system BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_pg_categories_ws ON public.categories(workspace_id, updated_at);

CREATE TABLE IF NOT EXISTS public.transactions (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  account_id TEXT NOT NULL REFERENCES public.accounts(id),
  category_id TEXT REFERENCES public.categories(id),
  transaction_type TEXT NOT NULL CHECK (transaction_type IN ('income', 'expense', 'transfer')),
  amount_paisa BIGINT NOT NULL CHECK (amount_paisa > 0),
  description TEXT NOT NULL,
  notes TEXT,
  destination_account_id TEXT REFERENCES public.accounts(id),
  transfer_group_id TEXT,
  transaction_date TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('draft', 'posted', 'reversed')),
  reversed_transaction_id TEXT,
  idempotency_key TEXT NOT NULL,
  currency_code TEXT NOT NULL DEFAULT 'NPR',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ,
  UNIQUE (workspace_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS idx_pg_tx_ws_date ON public.transactions(workspace_id, transaction_date DESC);

CREATE TABLE IF NOT EXISTS public.budgets (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  category_id TEXT REFERENCES public.categories(id),
  name TEXT NOT NULL,
  limit_paisa BIGINT NOT NULL CHECK (limit_paisa >= 0),
  period_type TEXT NOT NULL DEFAULT 'monthly',
  year INTEGER NOT NULL,
  month INTEGER NOT NULL,
  alert_threshold_percent INTEGER NOT NULL DEFAULT 80,
  danger_threshold_percent INTEGER NOT NULL DEFAULT 100,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.savings_goals (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  name TEXT NOT NULL,
  target_amount_paisa BIGINT NOT NULL,
  saved_amount_paisa BIGINT NOT NULL DEFAULT 0,
  target_date TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.recurring_transactions (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  account_id TEXT NOT NULL REFERENCES public.accounts(id),
  category_id TEXT REFERENCES public.categories(id),
  transaction_type TEXT NOT NULL,
  amount_paisa BIGINT NOT NULL CHECK (amount_paisa > 0),
  description TEXT NOT NULL,
  frequency TEXT NOT NULL CHECK (frequency IN ('daily', 'weekly', 'monthly', 'yearly')),
  next_due_date TIMESTAMPTZ NOT NULL,
  last_generated_due_date TIMESTAMPTZ,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

-- ----------------------------------------------------------------------------
-- 3. BUSINESS ACCOUNTING TABLES
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.customers (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  name TEXT NOT NULL,
  phone TEXT,
  address TEXT,
  email TEXT,
  opening_balance_paisa BIGINT NOT NULL DEFAULT 0,
  receivable_balance_paisa BIGINT NOT NULL DEFAULT 0,
  credit_limit_paisa BIGINT,
  is_archived BOOLEAN NOT NULL DEFAULT FALSE,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_pg_customers_ws ON public.customers(workspace_id, updated_at);

CREATE TABLE IF NOT EXISTS public.suppliers (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  name TEXT NOT NULL,
  phone TEXT,
  address TEXT,
  email TEXT,
  opening_balance_paisa BIGINT NOT NULL DEFAULT 0,
  payable_balance_paisa BIGINT NOT NULL DEFAULT 0,
  is_archived BOOLEAN NOT NULL DEFAULT FALSE,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_pg_suppliers_ws ON public.suppliers(workspace_id, updated_at);

CREATE TABLE IF NOT EXISTS public.products (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  sku TEXT,
  barcode TEXT,
  category_name TEXT,
  name TEXT NOT NULL,
  unit TEXT NOT NULL DEFAULT 'pcs',
  cost_price_paisa BIGINT NOT NULL DEFAULT 0,
  selling_price_paisa BIGINT NOT NULL DEFAULT 0,
  reorder_level INTEGER NOT NULL DEFAULT 5,
  description TEXT,
  image_path TEXT,
  is_taxable BOOLEAN NOT NULL DEFAULT TRUE,
  is_archived BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.inventory (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  product_id TEXT NOT NULL REFERENCES public.products(id),
  quantity_on_hand INTEGER NOT NULL DEFAULT 0,
  weighted_avg_cost_paisa BIGINT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ,
  UNIQUE (workspace_id, product_id)
);

CREATE TABLE IF NOT EXISTS public.stock_movements (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  product_id TEXT NOT NULL REFERENCES public.products(id),
  movement_type TEXT NOT NULL CHECK (movement_type IN ('in', 'out', 'adjustment')),
  quantity_delta INTEGER NOT NULL,
  unit_cost_paisa BIGINT NOT NULL DEFAULT 0,
  reference_type TEXT,
  reference_id TEXT,
  notes TEXT,
  occurred_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.invoices (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  customer_id TEXT REFERENCES public.customers(id),
  supplier_id TEXT REFERENCES public.suppliers(id),
  invoice_number TEXT NOT NULL,
  invoice_type TEXT NOT NULL CHECK (invoice_type IN ('sale', 'purchase', 'sales_return', 'purchase_return')),
  subtotal_paisa BIGINT NOT NULL DEFAULT 0,
  discount_paisa BIGINT NOT NULL DEFAULT 0,
  tax_amount_paisa BIGINT NOT NULL DEFAULT 0,
  tax_rate_basis_points INTEGER NOT NULL DEFAULT 0,
  is_tax_inclusive BOOLEAN NOT NULL DEFAULT FALSE,
  total_amount_paisa BIGINT NOT NULL,
  paid_amount_paisa BIGINT NOT NULL DEFAULT 0,
  outstanding_amount_paisa BIGINT NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'posted',
  notes TEXT,
  payment_terms TEXT,
  parent_invoice_id TEXT,
  issued_at TIMESTAMPTZ NOT NULL,
  due_at TIMESTAMPTZ,
  idempotency_key TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ,
  UNIQUE (workspace_id, invoice_number),
  UNIQUE (workspace_id, idempotency_key)
);
CREATE INDEX IF NOT EXISTS idx_pg_invoices_ws ON public.invoices(workspace_id, issued_at DESC);

CREATE TABLE IF NOT EXISTS public.invoice_items (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  invoice_id TEXT NOT NULL REFERENCES public.invoices(id) ON DELETE RESTRICT,
  product_id TEXT REFERENCES public.products(id),
  item_name TEXT NOT NULL,
  quantity INTEGER NOT NULL,
  unit_price_paisa BIGINT NOT NULL,
  discount_paisa BIGINT NOT NULL DEFAULT 0,
  tax_amount_paisa BIGINT NOT NULL DEFAULT 0,
  is_taxable BOOLEAN NOT NULL DEFAULT TRUE,
  cost_price_at_sale_paisa BIGINT NOT NULL DEFAULT 0,
  line_total_paisa BIGINT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.payments (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  invoice_id TEXT REFERENCES public.invoices(id),
  customer_id TEXT REFERENCES public.customers(id),
  supplier_id TEXT REFERENCES public.suppliers(id),
  account_id TEXT NOT NULL REFERENCES public.accounts(id),
  payment_direction TEXT NOT NULL CHECK (payment_direction IN ('inbound', 'outbound')),
  payment_method TEXT NOT NULL DEFAULT 'cash',
  payment_category TEXT NOT NULL DEFAULT 'customer_receipt',
  transaction_id TEXT,
  amount_paisa BIGINT NOT NULL CHECK (amount_paisa > 0),
  paid_at TIMESTAMPTZ NOT NULL,
  notes TEXT,
  idempotency_key TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ,
  UNIQUE (workspace_id, idempotency_key)
);

-- ----------------------------------------------------------------------------
-- 4. DOUBLE-ENTRY ACCOUNTING & IMMUTABILITY TRIGGERS
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.journal_entries (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  description TEXT NOT NULL,
  transaction_date TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('draft', 'posted', 'reversed')),
  idempotency_key TEXT NOT NULL,
  reversed_entry_id TEXT,
  source_entity_type TEXT,
  source_entity_id TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ,
  UNIQUE (workspace_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS public.journal_lines (
  id TEXT PRIMARY KEY,
  journal_entry_id TEXT NOT NULL REFERENCES public.journal_entries(id) ON DELETE RESTRICT,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  account_id TEXT NOT NULL REFERENCES public.accounts(id),
  debit_amount_paisa BIGINT NOT NULL DEFAULT 0 CHECK (debit_amount_paisa >= 0),
  credit_amount_paisa BIGINT NOT NULL DEFAULT 0 CHECK (credit_amount_paisa >= 0),
  line_memo TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  CHECK (
    (debit_amount_paisa > 0 AND credit_amount_paisa = 0)
    OR (credit_amount_paisa > 0 AND debit_amount_paisa = 0)
  )
);
CREATE INDEX IF NOT EXISTS idx_pg_jlines_entry ON public.journal_lines(journal_entry_id);

CREATE TABLE IF NOT EXISTS public.audit_logs (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  actor_user_id UUID,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  action TEXT NOT NULL,
  previous_summary TEXT,
  new_summary TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

CREATE OR REPLACE FUNCTION public.fn_prevent_posted_financial_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status IN ('posted', 'reversed') THEN
      RAISE EXCEPTION 'Posted or reversed financial records cannot be deleted';
    END IF;
    RETURN OLD;
  END IF;
  IF OLD.status = 'posted' AND (
    NEW.amount_paisa IS DISTINCT FROM OLD.amount_paisa OR
    NEW.transaction_type IS DISTINCT FROM OLD.transaction_type OR
    NEW.account_id IS DISTINCT FROM OLD.account_id OR
    NEW.workspace_id IS DISTINCT FROM OLD.workspace_id
  ) THEN
    RAISE EXCEPTION 'Posted financial records cannot be silently modified; record a reversal';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pg_transactions_immutable ON public.transactions;
CREATE TRIGGER trg_pg_transactions_immutable
  BEFORE UPDATE OR DELETE ON public.transactions
  FOR EACH ROW EXECUTE FUNCTION public.fn_prevent_posted_financial_mutation();

-- ----------------------------------------------------------------------------
-- 5. DOCUMENTS, SYNC METADATA, SYNC EVENTS & BACKUP VERIFICATION
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.documents (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  linked_entity_type TEXT NOT NULL,
  linked_entity_id TEXT NOT NULL,
  file_name TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  local_private_path TEXT,
  cloud_storage_path TEXT,
  sha256_checksum TEXT NOT NULL,
  size_bytes INTEGER NOT NULL CHECK (size_bytes >= 0 AND size_bytes <= 10485760),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revision INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  deleted_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.sync_metadata (
  id TEXT PRIMARY KEY,
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  device_id UUID REFERENCES public.device_registry(id),
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  local_revision INTEGER NOT NULL DEFAULT 1,
  remote_revision INTEGER NOT NULL DEFAULT 1,
  last_synced_at TIMESTAMPTZ,
  conflict_state TEXT NOT NULL DEFAULT 'none',
  conflict_payload_json JSONB,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (workspace_id, entity_type, entity_id)
);

CREATE TABLE IF NOT EXISTS public.sync_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  device_id UUID REFERENCES public.device_registry(id),
  actor_user_id UUID REFERENCES public.user_profiles(id),
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  operation TEXT NOT NULL,
  idempotency_key TEXT NOT NULL UNIQUE,
  payload_json JSONB NOT NULL,
  server_revision INTEGER NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_pg_sync_events_ws ON public.sync_events(workspace_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.backup_snapshots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.user_profiles(id),
  workspace_id UUID NOT NULL REFERENCES public.workspaces(id),
  record_count INTEGER NOT NULL,
  checksum_sha256 TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('completed', 'failed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
