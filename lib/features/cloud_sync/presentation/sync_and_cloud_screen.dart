import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../synchronisation/domain/sync_models.dart';
import '../domain/cloud_sync_models.dart';

/// Complete Phase 6 Sync, Verified Cloud Backup, Restore/Recovery,
/// Registered Devices, Collaborators & Data Export / Account Deletion center.
class SyncAndCloudScreen extends ConsumerStatefulWidget {
  const SyncAndCloudScreen({super.key, this.workspaceId});

  final String? workspaceId;

  @override
  ConsumerState<SyncAndCloudScreen> createState() => _SyncAndCloudScreenState();
}

class _SyncAndCloudScreenState extends ConsumerState<SyncAndCloudScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy h:mm a');
  bool _busy = false;
  double _progress = 0;
  String? _progressLabel;
  late final Future<String> _workspaceIdFuture;

  @override
  void initState() {
    super.initState();
    _workspaceIdFuture = _resolveWorkspaceId();
  }

  Future<String> _resolveWorkspaceId() async {
    if (widget.workspaceId != null) return widget.workspaceId!;
    final ws = await ref.read(activeWorkspaceProvider.future);
    return ws.id;
  }

  Future<void> _syncNow(String workspaceId) async {
    setState(() {
      _busy = true;
      _progress = 0.35;
      _progressLabel = 'Synchronising outbox & incremental updates...';
    });
    try {
      final res = await ref.read(cloudSyncEngineProvider).syncWorkspace(
            workspaceId,
          );
      if (mounted) {
        refreshBusinessModule(ref);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.statusMessage ?? 'Sync finished.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressLabel = null;
        });
      }
    }
  }

  Future<void> _backupNow(String workspaceId) async {
    setState(() {
      _busy = true;
      _progress = 0.05;
      _progressLabel = 'Starting verified cloud backup...';
    });
    try {
      final rec = await ref
          .read(backupAndDocumentSyncServiceProvider)
          .performVerifiedBackup(
            workspaceId,
            onProgress: (p, label) {
              if (mounted) {
                setState(() {
                  _progress = p;
                  _progressLabel = label;
                });
              }
            },
          );
      if (mounted) {
        refreshBusinessModule(ref);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Verified backup complete (${rec.recordCount} records, SHA-256 confirmed).',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        refreshBusinessModule(ref);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressLabel = null;
        });
      }
    }
  }

  Future<void> _openRestoreSheet() async {
    setState(() => _busy = true);
    try {
      final service = ref.read(backupAndDocumentSyncServiceProvider);
      final candidates = await service.discoverCloudWorkspaces();
      if (!mounted) return;
      setState(() => _busy = false);

      if (candidates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No cloud workspaces found for this account.')),
        );
        return;
      }

      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.surfaceWhite,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Restore Cloud Workspace', style: AppTypography.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Select a cloud workspace to validate and restore into local SQLite.',
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              ...candidates.map(
                (c) => ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.mintTint,
                    child: Icon(Icons.cloud_download_outlined, color: AppColors.forestGreen),
                  ),
                  title: Text(c.name, style: AppTypography.titleSmall),
                  subtitle: Text(
                    '${c.workspaceType.value.toUpperCase()} • Updated ${_dateFmt.format(c.updatedAt.toLocal())}',
                    style: AppTypography.bodySmall,
                  ),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await _executeRestore(c);
                  },
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _executeRestore(CloudWorkspaceCandidate candidate) async {
    final service = ref.read(backupAndDocumentSyncServiceProvider);
    final pendingLocal = await service.countUnsyncedLocalChanges(
      candidate.workspaceId,
    );
    var allowMerge = false;

    if (pendingLocal > 0 && mounted) {
      final decision = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Unsynchronised Local Records Detected'),
          content: Text(
            'This device has $pendingLocal unsynchronised local change(s) in "${candidate.name}". Restoring will safely merge verified server records without deleting pending outbox entries. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Merge & Restore'),
            ),
          ],
        ),
      );
      if (decision != true) return;
      allowMerge = true;
    }

    setState(() {
      _busy = true;
      _progress = 0.1;
      _progressLabel = 'Restoring ${candidate.name}...';
    });

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final report = await service.restoreCloudWorkspace(
        candidate: candidate,
        allowMergeOverLocal: allowMerge,
        overrideDocumentsDir: docsDir,
        onProgress: (p, label) {
          if (mounted) {
            setState(() {
              _progress = p;
              _progressLabel = label;
            });
          }
        },
      );
      if (!mounted) return;
      refreshBusinessModule(ref);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            report.allChecksPassed
                ? 'Restore & Integrity Verified'
                : 'Restore Completed with Warnings',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Records restored: ${report.restoredRecordCount}'),
              Text('Journal entries verified: ${report.journalEntryCount}'),
              Text('Journals balanced: ${report.balancedJournalsVerified ? "Yes" : "No"}'),
              Text('Documents restored: ${report.documentsRestored}'),
              if (report.warnings.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(report.warnings.join('\n')),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressLabel = null;
        });
      }
    }
  }

  Future<void> _openConflictsSheet(String workspaceId) async {
    final conflicts = await ref
        .read(syncRepositoryProvider)
        .listUnresolvedConflicts(workspaceId);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sync Conflicts', style: AppTypography.headlineMedium),
            const SizedBox(height: 4),
            Text(
              'Financial records are never overwritten blindly. Review both versions explicitly.',
              style: AppTypography.bodySmall,
            ),
            const SizedBox(height: 12),
            if (conflicts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No unresolved sync conflicts.'),
              )
            else
              ...conflicts.map(
                (c) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.entityType.toUpperCase()} (${c.entityId.substring(0, 8)}...)',
                        style: AppTypography.titleSmall,
                      ),
                      Text(
                        'Local rev ${c.localRevision} vs Server rev ${c.remoteRevision}',
                        style: AppTypography.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () async {
                              await ref
                                  .read(cloudSyncEngineProvider)
                                  .resolveConflict(
                                    conflict: c,
                                    strategy: ConflictResolutionStrategy
                                        .keepLocalCreateReversal,
                                  );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (mounted) refreshBusinessModule(ref);
                            },
                            child: const Text('Keep Local'),
                          ),
                          OutlinedButton(
                            onPressed: () async {
                              await ref
                                  .read(cloudSyncEngineProvider)
                                  .resolveConflict(
                                    conflict: c,
                                    strategy: ConflictResolutionStrategy
                                        .acceptRemoteCreateReversal,
                                  );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (mounted) refreshBusinessModule(ref);
                            },
                            child: const Text('Accept Server'),
                          ),
                          TextButton(
                            onPressed: () async {
                              await ref
                                  .read(cloudSyncEngineProvider)
                                  .resolveConflict(
                                    conflict: c,
                                    strategy: ConflictResolutionStrategy
                                        .preserveBothVersions,
                                  );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (mounted) refreshBusinessModule(ref);
                            },
                            child: const Text('Preserve History'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportJson(String workspaceId) async {
    final jsonStr = await ref
        .read(cloudAuthRepositoryProvider)
        .exportWorkspaceBundleJson(workspaceId);
    await Clipboard.setData(ClipboardData(text: jsonStr));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Workspace Data Exported (Copied to Clipboard)'),
        content: SizedBox(
          width: double.maxFinite,
          height: 220,
          child: SingleChildScrollView(
            child: SelectableText(
              jsonStr,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openInviteCollaboratorDialog(String workspaceId) async {
    final emailCtrl = TextEditingController();
    var role = WorkspaceRole.staff;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Invite Business Collaborator'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Collaborator Email *',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<WorkspaceRole>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: const [
                  DropdownMenuItem(value: WorkspaceRole.admin, child: Text('Admin')),
                  DropdownMenuItem(
                    value: WorkspaceRole.accountant,
                    child: Text('Accountant'),
                  ),
                  DropdownMenuItem(value: WorkspaceRole.staff, child: Text('Staff')),
                  DropdownMenuItem(value: WorkspaceRole.viewer, child: Text('Viewer')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => role = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Create Single-Use Invite'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !emailCtrl.text.contains('@')) return;

    try {
      final res = await ref
          .read(backupAndDocumentSyncServiceProvider)
          .createCollaboratorInvitation(
            workspaceId: workspaceId,
            invitedEmail: emailCtrl.text,
            role: role,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Single-use invite created for ${res.invitation.invitedEmail} (${res.invitation.role.label}).',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _requestAccountDeletion() async {
    var wipeLocal = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Request Cloud Account Deletion'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '• Cloud data: Your personal profile and sole-owned workspaces will be queued for permanent cloud deletion.\n'
                '• Shared businesses: Businesses with other active collaborators require transferring ownership first so co-members keep legitimate records.',
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: wipeLocal,
                onChanged: (v) => setDlg(() => wipeLocal = v ?? false),
                title: const Text('Also clear local device sync metadata & outbox'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep Account'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.expenseRed),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm Deletion Request'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    try {
      final msg = await ref
          .read(cloudAuthRepositoryProvider)
          .requestAccountDeletion(wipeLocalDatabaseRecords: wipeLocal);
      if (mounted) {
        refreshBusinessModule(ref);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(cloudSessionProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Cloud Sync & Backup')),
      body: FutureBuilder<String>(
        future: _workspaceIdFuture,
        builder: (context, wsIdSnap) {
          if (!wsIdSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final wsId = wsIdSnap.data!;
          final statusAsync = ref.watch(workspaceCloudSyncStatusProvider(wsId));

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              if (_busy && _progressLabel != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.mintTint,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_progressLabel!, style: AppTypography.titleSmall),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: _progress),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              statusAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('Sync status error: $e'),
                data: (status) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Hero Sync Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            AppColors.forestGreen,
                            AppColors.forestGreenDark,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                status.isOnline ? 'Online' : 'Offline Mode',
                                style: AppTypography.labelSmall.copyWith(
                                  color: status.isOnline
                                      ? AppColors.incomeArrowBright
                                      : const Color(0xFFE6B85C),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                status.isSignedIn ? 'Cloud Linked' : 'Local Only',
                                style: AppTypography.labelSmall.copyWith(
                                  color: AppColors.mintText,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            status.userStatusBanner,
                            style: AppTypography.titleMedium.copyWith(
                              color: AppColors.surfaceWhite,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 14,
                            runSpacing: 6,
                            children: [
                              _MetricChip('Pending: ${status.pendingUploads}'),
                              _MetricChip('Failed: ${status.failedUploads}'),
                              _MetricChip('Conflicts: ${status.unresolvedConflicts}'),
                            ],
                          ),
                          if (status.lastSyncedAt != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Last Sync: ${_dateFmt.format(status.lastSyncedAt!.toLocal())}',
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.mintText,
                              ),
                            ),
                          ],
                          if (status.latestBackup != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Last Backup: ${status.latestBackup!.status.toUpperCase()} (${status.latestBackup!.recordCount} records)',
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.mintText,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy ? null : () => _syncNow(wsId),
                            icon: const Icon(Icons.sync_rounded),
                            label: Text(
                              status.failedUploads > 0
                                  ? 'Retry Failed Sync'
                                  : 'Sync Now',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : () => _backupNow(wsId),
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: const Text('Back Up Now'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _openRestoreSheet,
                            icon: const Icon(Icons.restore_rounded),
                            label: const Text('Restore Cloud'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _openConflictsSheet(wsId),
                            icon: const Icon(Icons.warning_amber_rounded),
                            label: Text('Conflicts (${status.unresolvedConflicts})'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text('Account & Registered Devices', style: AppTypography.titleMedium),
              const SizedBox(height: 8),
              sessionAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
                data: (session) => Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session != null
                            ? '${session.displayName} (${session.email})'
                            : 'Not signed into Supabase Cloud Auth',
                        style: AppTypography.titleSmall,
                      ),
                      Text(
                        session != null
                            ? 'Verified email: ${session.emailVerified ? "Yes" : "Pending"} • Status: ${session.accountStatus}'
                            : 'Use Auth Screen -> Login/Register when SUPABASE_URL & SUPABASE_ANON_KEY are configured.',
                        style: AppTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ref.watch(cloudDevicesProvider).when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const Text('Unable to load devices.'),
                data: (devices) {
                  if (devices.isEmpty) {
                    return const Text('No registered devices recorded yet.');
                  }
                  return Column(
                    children: devices
                        .map(
                          (d) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceWhite,
                              borderRadius:
                                  BorderRadius.circular(AppSpacing.radiusSm),
                              border: Border.all(color: AppColors.borderLight),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.devices_rounded),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${d.deviceName} (${d.platform})',
                                        style: AppTypography.titleSmall,
                                      ),
                                      Text(
                                        'v${d.appVersion} • Status: ${d.status}'
                                        '${d.lastSyncAt != null ? ' • Synced ${_dateFmt.format(d.lastSyncAt!.toLocal())}' : ''}',
                                        style: AppTypography.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                if (!d.isRevoked)
                                  TextButton(
                                    onPressed: () async {
                                      await ref
                                          .read(cloudAuthRepositoryProvider)
                                          .revokeDevice(d.id);
                                      ref.invalidate(cloudDevicesProvider);
                                    },
                                    child: const Text(
                                      'Revoke',
                                      style: TextStyle(color: AppColors.expenseRed),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 16),
              Text('Collaboration, Data Export & Privacy',
                  style: AppTypography.titleMedium),
              const SizedBox(height: 8),
              ListTile(
                tileColor: AppColors.surfaceWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  side: const BorderSide(color: AppColors.borderLight),
                ),
                leading: const Icon(Icons.group_add_outlined),
                title: const Text('Invite Business Collaborator'),
                subtitle: const Text(
                  'Roles: Admin, Accountant, Staff, Viewer (Server RLS enforced)',
                ),
                onTap: () => _openInviteCollaboratorDialog(wsId),
              ),
              const SizedBox(height: 8),
              ListTile(
                tileColor: AppColors.surfaceWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  side: const BorderSide(color: AppColors.borderLight),
                ),
                leading: const Icon(Icons.download_outlined),
                title: const Text('Export Workspace Financial Data (JSON)'),
                subtitle: const Text(
                  'Personal & Business accounts, transactions, invoices, parties',
                ),
                onTap: () => _exportJson(wsId),
              ),
              const SizedBox(height: 8),
              ListTile(
                tileColor: AppColors.alertBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  side: const BorderSide(color: AppColors.alertBorder),
                ),
                leading: const Icon(
                  Icons.delete_forever_outlined,
                  color: AppColors.expenseRed,
                ),
                title: const Text(
                  'Request Account Deletion',
                  style: TextStyle(color: AppColors.alertText),
                ),
                subtitle: const Text(
                  'Safely handles cloud data and preserves co-member business records',
                ),
                onTap: _requestAccountDeletion,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: AppTypography.labelSmall.copyWith(color: AppColors.surfaceWhite),
      ),
    );
  }
}
