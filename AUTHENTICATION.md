# Hisab Sathi — Authentication Architecture (`Phase 6`)

## Supported Flows ([CloudAuthRepository](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/cloud_auth_repository.dart))
- **Email Registration (`registerWithEmail`):** Calls Supabase `/auth/v1/signup`, persists session securely, upserts local `user_profiles`, and registers the current device.
- **Email & Password Login (`loginWithEmail`):** Authenticates via `/auth/v1/token?grant_type=password`, stores tokens in encrypted device storage (`FlutterSecureStorage`), syncs `last_login_at`, and updates device registration.
- **Email Verification (`resendVerificationEmail`):** Triggers verification email resend via `/auth/v1/resend`.
- **Forgot Password (`sendPasswordReset`):** Dispatches password recovery email via `/auth/v1/recover`.
- **Password Reset (`updatePassword`):** Updates password securely for an active authenticated session (`/auth/v1/user`).
- **Session Persistence & Auto Refresh (`getStoredSession`):** Stores JSON session (`accessToken`, `refreshToken`, `expiresAt`, `authUserId`, `profileId`, `accountStatus`) inside `KeyValueSecretStore` (`FlutterSecureStorage`). Automatically refreshes JWTs within 60 seconds of expiry (`grant_type=refresh_token`); clears stale tokens if refresh is rejected with 401/403.
- **Logout (`logout`):** Revokes remote refresh/access session when online (`/auth/v1/logout`) and clears local secure session key cleanly while preserving local offline SQLite records.
- **OAuth Guard:** Google/Apple buttons on [AuthScreen](file:///d:/HIsab%20Sathi%20App/lib/features/auth/presentation/auth_screen.dart) remain hidden unless `--dart-define=SUPABASE_OAUTH_ENABLED=true` so unconfigured providers are never presented as fake working buttons.

## Security Guarantees
- Plain-text passwords are never written to SQLite, `FlutterSecureStorage`, or logs.
- `SafeLogger` redacts tokens, keys, and secrets before debug printing.
- Local offline login/profile continuity remains supported when `SUPABASE_URL` / `SUPABASE_ANON_KEY` are absent or device is offline.
