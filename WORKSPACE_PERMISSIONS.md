# Hisab Sathi — Multi-User Workspace Permissions & RLS

Enforced at **PostgreSQL Row Level Security** in [0002_phase6_rls_and_storage.sql](file:///d:/HIsab%20Sathi%20App/supabase/migrations/0002_phase6_rls_and_storage.sql), never by client UI alone.

## Workspace Roles
| Role | Read Financials | Create Tx / Invoices / Payments | Manage Inventory | Edit Workspace Settings | Invite / Manage Members |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `owner` | Yes | Yes | Yes | Yes | Yes |
| `admin` | Yes | Yes | Yes | Yes | Yes |
| `accountant` | Yes | Yes | Read/Ledger | No | No |
| `staff` | Yes | Yes | Yes | No | No |
| `viewer` | Yes | No (403 RLS) | No | No | No |

## Server-Side Enforcement
- Helper `has_workspace_role(ws_id, allowed_roles)` checks `workspaces.owner_user_id = current_profile_id()` OR active non-deleted membership in `workspace_members`.
- All financial tables (`transactions`, `invoices`, `invoice_items`, `payments`, `journal_entries`, `journal_lines`, `stock_movements`) restrict `INSERT`/`UPDATE` to `('owner', 'admin', 'accountant', 'staff')`. Any `viewer` write attempt fails directly with HTTP `403`.
- **Single-Use Invitations (`workspace_invitations`):** Invites hash a 32-byte random token with SHA-256 and expire cleanly. Calling `accept_workspace_invitation` RPC validates unused `status = 'pending'`, checks `expires_at > NOW()`, upserts `workspace_members`, and atomically marks the invitation `'accepted'` so re-use fails.
