-- ============================================================================
-- HISAB SATHI — PHASE 6: ROW LEVEL SECURITY (RLS), RBAC & PRIVATE STORAGE
-- Ensures database-level workspace isolation and role enforcement regardless of
-- client application code. Service-role credentials must NEVER enter mobile apps.
-- ============================================================================

-- Resolves the current authenticated user's profile UUID via Supabase JWT `auth.uid()`.
CREATE OR REPLACE FUNCTION public.current_profile_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT id FROM public.user_profiles
  WHERE auth_subject_id = auth.uid()
    AND deleted_at IS NULL
  LIMIT 1;
$$;

-- Verifies whether the authenticated user owns the workspace or holds one of
-- the allowed active roles (`owner`, `admin`, `accountant`, `staff`, `viewer`).
CREATE OR REPLACE FUNCTION public.has_workspace_role(
  target_ws_id UUID,
  allowed_roles TEXT[] DEFAULT ARRAY['owner', 'admin', 'accountant', 'staff', 'viewer']
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.workspaces w
    WHERE w.id = target_ws_id
      AND w.owner_user_id = public.current_profile_id()
      AND w.deleted_at IS NULL
  )
  OR EXISTS (
    SELECT 1 FROM public.workspace_members m
    JOIN public.workspaces w ON w.id = m.workspace_id
    WHERE m.workspace_id = target_ws_id
      AND m.user_id = public.current_profile_id()
      AND m.membership_status = 'active'
      AND m.deleted_at IS NULL
      AND w.deleted_at IS NULL
      AND m.role = ANY(allowed_roles)
  );
$$;

-- Enable & Force RLS across EVERY private table
ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspace_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspace_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspace_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_registry ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.savings_goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recurring_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.journal_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.journal_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sync_metadata ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sync_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.backup_snapshots ENABLE ROW LEVEL SECURITY;

-- User Profiles: only owner can view/update their own profile
CREATE POLICY rls_user_profiles_self ON public.user_profiles
  FOR ALL
  USING (auth_subject_id = auth.uid())
  WITH CHECK (auth_subject_id = auth.uid());

-- Device Registry: only owner can manage/revoke their own devices
CREATE POLICY rls_device_registry_self ON public.device_registry
  FOR ALL
  USING (user_id = public.current_profile_id())
  WITH CHECK (user_id = public.current_profile_id());

-- Workspaces: read by active members; create/update/delete strictly controlled
CREATE POLICY rls_workspaces_select ON public.workspaces
  FOR SELECT USING (public.has_workspace_role(id));
CREATE POLICY rls_workspaces_insert ON public.workspaces
  FOR INSERT WITH CHECK (owner_user_id = public.current_profile_id());
CREATE POLICY rls_workspaces_update ON public.workspaces
  FOR UPDATE
  USING (public.has_workspace_role(id, ARRAY['owner', 'admin']))
  WITH CHECK (public.has_workspace_role(id, ARRAY['owner', 'admin']));

-- Workspace Members & Invitations: only Owner/Admin can invite or revoke access
CREATE POLICY rls_ws_members_select ON public.workspace_members
  FOR SELECT USING (public.has_workspace_role(workspace_id));
CREATE POLICY rls_ws_members_write ON public.workspace_members
  FOR ALL
  USING (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin']))
  WITH CHECK (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin']));

CREATE POLICY rls_ws_invitations_manage ON public.workspace_invitations
  FOR ALL
  USING (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin']))
  WITH CHECK (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin']));

-- Settings: all members read; Owner/Admin write
CREATE POLICY rls_ws_settings_read ON public.workspace_settings
  FOR SELECT USING (public.has_workspace_role(workspace_id));
CREATE POLICY rls_ws_settings_write ON public.workspace_settings
  FOR ALL
  USING (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin']))
  WITH CHECK (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin']));

-- Financial & Operational Tables: Viewer reads only; Staff/Accountant/Admin/Owner write
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'accounts', 'categories', 'transactions', 'budgets', 'savings_goals',
    'recurring_transactions', 'customers', 'suppliers', 'products',
    'inventory', 'stock_movements', 'invoices', 'invoice_items', 'payments',
    'journal_entries', 'journal_lines', 'documents', 'sync_metadata', 'sync_events'
  ]
  LOOP
    EXECUTE format(
      'CREATE POLICY rls_%I_select ON public.%I FOR SELECT USING (public.has_workspace_role(workspace_id));',
      tbl, tbl
    );
    EXECUTE format(
      'CREATE POLICY rls_%I_insert ON public.%I FOR INSERT WITH CHECK (public.has_workspace_role(workspace_id, ARRAY[''owner'', ''admin'', ''accountant'', ''staff'']));',
      tbl, tbl
    );
    EXECUTE format(
      'CREATE POLICY rls_%I_update ON public.%I FOR UPDATE USING (public.has_workspace_role(workspace_id, ARRAY[''owner'', ''admin'', ''accountant'', ''staff''])) WITH CHECK (public.has_workspace_role(workspace_id, ARRAY[''owner'', ''admin'', ''accountant'', ''staff'']));',
      tbl, tbl
    );
  END LOOP;
END $$;

-- Audit logs & Backup Snapshots: append-only/read by workspace role
CREATE POLICY rls_audit_select ON public.audit_logs
  FOR SELECT USING (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin', 'accountant']));
CREATE POLICY rls_audit_insert ON public.audit_logs
  FOR INSERT WITH CHECK (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin', 'accountant', 'staff']));

CREATE POLICY rls_backup_self ON public.backup_snapshots
  FOR ALL
  USING (public.has_workspace_role(workspace_id, ARRAY['owner', 'admin', 'accountant']))
  WITH CHECK (user_id = public.current_profile_id() AND public.has_workspace_role(workspace_id, ARRAY['owner', 'admin', 'accountant']));

-- ----------------------------------------------------------------------------
-- SERVER-SIDE RPC: SINGLE-USE INVITATION ACCEPTANCE
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.accept_workspace_invitation(raw_token_hash TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_inv public.workspace_invitations%ROWTYPE;
  v_profile_id UUID;
BEGIN
  v_profile_id := public.current_profile_id();
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT * INTO v_inv
  FROM public.workspace_invitations
  WHERE token_hash = raw_token_hash
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invalid invitation token';
  END IF;
  IF v_inv.status <> 'pending' THEN
    RAISE EXCEPTION 'Invitation has already been used or revoked';
  END IF;
  IF v_inv.expires_at < NOW() THEN
    UPDATE public.workspace_invitations SET status = 'expired' WHERE id = v_inv.id;
    RAISE EXCEPTION 'Invitation expired';
  END IF;

  INSERT INTO public.workspace_members (id, workspace_id, user_id, role, membership_status)
  VALUES (gen_random_uuid(), v_inv.workspace_id, v_profile_id, v_inv.role, 'active')
  ON CONFLICT (workspace_id, user_id)
  DO UPDATE SET role = EXCLUDED.role, membership_status = 'active', deleted_at = NULL, updated_at = NOW();

  UPDATE public.workspace_invitations
  SET status = 'accepted', accepted_by_user_id = v_profile_id, accepted_at = NOW()
  WHERE id = v_inv.id;

  RETURN v_inv.workspace_id;
END;
$$;

-- ----------------------------------------------------------------------------
-- PRIVATE SUPABASE STORAGE BUCKET & WORKSPACE ISOLATION POLICIES
-- Object key convention: `<workspace_uuid>/<entity_type>/<file_name>`
-- ----------------------------------------------------------------------------

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'hisab-private-documents',
  'hisab-private-documents',
  FALSE,
  10485760,
  ARRAY['image/jpeg', 'image/png', 'application/pdf']
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY rls_storage_private_docs_select ON storage.objects
  FOR SELECT
  USING (
    bucket_id = 'hisab-private-documents'
    AND public.has_workspace_role((string_to_array(name, '/'))[1]::UUID)
  );

CREATE POLICY rls_storage_private_docs_insert ON storage.objects
  FOR INSERT
  WITH CHECK (
    bucket_id = 'hisab-private-documents'
    AND public.has_workspace_role(
      (string_to_array(name, '/'))[1]::UUID,
      ARRAY['owner', 'admin', 'accountant', 'staff']
    )
  );

CREATE POLICY rls_storage_private_docs_delete ON storage.objects
  FOR DELETE
  USING (
    bucket_id = 'hisab-private-documents'
    AND public.has_workspace_role(
      (string_to_array(name, '/'))[1]::UUID,
      ARRAY['owner', 'admin']
    )
  );
