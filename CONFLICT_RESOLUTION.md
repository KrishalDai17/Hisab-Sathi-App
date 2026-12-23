# Hisab Sathi — Explicit Conflict Resolution Policy

## Core Rule: No Blind Last-Write-Wins for Financial Records
In [CloudSyncEngine](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/cloud_sync_engine.dart), immutable financial entity types (`transaction`, `invoice`, `payment`, `journal_entry`, `journal_line`, `stock_movement`) **must never** be silently overwritten when concurrent edits diverge across devices.

## Record Classification
1. **Immutable Financial Records (`transactions`, `invoices`, `payments`, `journal_entries`, `journal_lines`, `stock_movements`):**
   - If server `revision > lastKnownRemoteRev` and the remote payload differs from the pending local mutation (or if a pull encounters an entity already queued in local `sync_queue`), sync halts overwriting that entity.
   - Both the local JSON payload and remote JSON payload are stored inside `sync_metadata` (`conflict_state = 'pending_resolution'`).
2. **Ordinary Editable Records (`customers`, `suppliers`, `products`, `categories`, `workspace_settings`):**
   - Divergent revisions are likewise surfaced via `sync_metadata` or resolved cleanly according to user-selected strategy.

## User Resolution Strategies (`resolveConflict`)
Available via **Cloud Sync & Backup -> Conflicts** in [SyncAndCloudScreen](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/presentation/sync_and_cloud_screen.dart):
- `keepLocalCreateReversal`: Promotes local version as `max(localRevision, remoteRevision) + 1` for review/replacement accounting without silent overwrite.
- `acceptRemoteCreateReversal`: Applies verified remote snapshot locally (`applyRemoteRowLocally`) and marks conflict resolved.
- `preserveBothVersions`: Closes active conflict flag while preserving both audited snapshots in `sync_metadata` / accounting ledger history for explicit reversal/adjustment review.
