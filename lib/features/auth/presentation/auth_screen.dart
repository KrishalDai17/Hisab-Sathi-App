import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/router.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/himalayan_backdrop.dart';
import '../../../shared/widgets/hisab_buttons.dart';
import '../../../shared/widgets/hisab_logo.dart';

/// Authentication screen supporting Login & Register pill toggle,
/// local profile persistence, and offline entry into the local-first dashboard.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLoginMode = true;
  bool _obscurePassword = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSubmitting = true);

    try {
      final identifier = _identifierController.text.trim();
      final isEmail = identifier.contains('@');
      if (!_isLoginMode && _nameController.text.trim().isNotEmpty) {
        await ref.read(workspaceRepositoryProvider).upsertLocalProfile(
              fullName: _nameController.text.trim(),
              email: isEmail ? identifier : null,
              phone: isEmail ? null : identifier,
            );
        ref.invalidate(localUserProfileProvider);
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(AppRoutes.dashboard);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _continueWithProvider(String provider) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$provider cloud auth arrives with Supabase sync. Entering local-first workspace.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.of(context).pushReplacementNamed(AppRoutes.dashboard);
  }

  void _showForgotPasswordSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Local Profile & Password', style: AppTypography.headlineMedium),
            const SizedBox(height: 8),
            Text(
              'You are currently using local-first mode. Cloud password recovery via Supabase Auth will be enabled when cloud sync is connected.',
              style: AppTypography.bodyMedium,
            ),
            const SizedBox(height: 20),
            HisabPrimaryButton(
              label: 'Got it',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              // Subtle Himalayan header with centered brand mark
              SizedBox(
                height: 172,
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Positioned.fill(
                      child: HimalayanBackdrop(
                        showPagodas: false,
                        opacity: 0.25,
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppColors.scaffoldBackground.withValues(alpha: 0.2),
                              AppColors.scaffoldBackground,
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: HisabLogo(iconSize: 56, wordmarkFontSize: 24),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.pagePadding,
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      Text(
                        _isLoginMode ? 'Welcome Back!' : 'Create Account',
                        style: AppTypography.headlineLarge.copyWith(
                          fontSize: 23,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "Let's manage your money together.",
                        style: AppTypography.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      HisabSegmentedToggle(
                        leftLabel: 'Login',
                        rightLabel: 'Register',
                        isLeftSelected: _isLoginMode,
                        onChanged: (isLogin) {
                          setState(() => _isLoginMode = isLogin);
                        },
                      ),
                      const SizedBox(height: 18),
                      if (!_isLoginMode) ...[
                        TextFormField(
                          controller: _nameController,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            hintText: 'Full Name',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                          validator: (value) {
                            if (!_isLoginMode &&
                                (value == null || value.trim().isEmpty)) {
                              return 'Please enter your full name';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _identifierController,
                        textInputAction: TextInputAction.next,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          hintText: 'Email or Phone Number',
                          prefixIcon: Icon(Icons.mail_outline_rounded),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your email or phone number';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          hintText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.length < 6) {
                            return 'Password must be at least 6 characters';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _showForgotPasswordSheet,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Forgot Password?',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.forestGreen,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      HisabPrimaryButton(
                        label: _isLoginMode ? 'Login' : 'Create Account',
                        isLoading: _isSubmitting,
                        onPressed: _submit,
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          const Expanded(child: Divider(color: AppColors.borderLight)),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'or continue with',
                              style: AppTypography.bodySmall,
                            ),
                          ),
                          const Expanded(child: Divider(color: AppColors.borderLight)),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: HisabSocialButton(
                              label: 'Google',
                              leading: const GoogleGMark(size: 18),
                              onPressed: () => _continueWithProvider('Google'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: HisabSocialButton(
                              label: 'Apple',
                              leading: const Icon(
                                Icons.apple_rounded,
                                size: 22,
                                color: AppColors.textPrimary,
                              ),
                              onPressed: () => _continueWithProvider('Apple'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _isLoginMode
                                ? "Don't have an account? "
                                : 'Already have an account? ',
                            style: AppTypography.bodySmall,
                          ),
                          GestureDetector(
                            onTap: () => setState(
                              () => _isLoginMode = !_isLoginMode,
                            ),
                            child: Text(
                              _isLoginMode ? 'Register' : 'Login',
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.forestGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => Navigator.of(
                          context,
                        ).pushReplacementNamed(AppRoutes.dashboard),
                        child: Text(
                          'Continue Offline (Local Workspace)',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textMuted,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
