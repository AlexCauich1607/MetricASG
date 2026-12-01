import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/config/env.dart';
import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/session_store.dart';
import '../data/auth_repository.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    ref.read(authStateProvider.notifier).clearExpiredMessage();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (!AppEnv.isConfigured) {
      setState(() {
        _errorMessage = AppEnv.configurationError;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      final result = await ref
          .read(authRepositoryProvider)
          .login(
            email: _emailController.text,
            password: _passwordController.text,
          );

      if (result.role.toLowerCase() == 'admin') {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _errorMessage =
              'Las cuentas de administración global deben utilizar la plataforma web.';
        });
        return;
      }

      await ref
          .read(authStateProvider.notifier)
          .setAuthenticated(
            accessToken: result.accessToken,
            refreshToken: result.refreshToken,
            user: StoredUserSummary(
              id: result.userId,
              name: result.name,
              email: result.email,
              role: result.role,
              profilePhoto: result.profilePhoto,
            ),
          );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'No fue posible iniciar sesión. Inténtalo nuevamente.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final configError = AppEnv.configurationError;
    final bannerMessage = _errorMessage ?? authState.expiredMessage;

    return Scaffold(
      backgroundColor: AsgColors.surfaceDefault,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AsgSpacing.lg,
              vertical: AsgSpacing.xl,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset(
                        'assets/images/logo.png',
                        height: 52,
                        semanticLabel: 'Logotipo MetricASG',
                        errorBuilder:
                            (_, __, ___) => const Icon(
                              Icons.eco_rounded,
                              size: 48,
                              color: AsgColors.brandPrimary,
                            ),
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.sm),
                    const Text(
                      'MetricASG',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AsgColors.brandPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.xs),
                    const Text(
                      'Accede para evaluar y comprender tu nivel de madurez.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.xl),
                    if (configError != null) ...[
                      _FeedbackBanner(message: configError, isWarning: true),
                      const SizedBox(height: AsgSpacing.lg),
                    ],
                    if (bannerMessage != null) ...[
                      _FeedbackBanner(message: bannerMessage),
                      const SizedBox(height: AsgSpacing.lg),
                    ],
                    TextFormField(
                      controller: _emailController,
                      enabled: !_submitting,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        hintText: 'usuario@empresa.com',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (value) {
                        final trimmed = value?.trim() ?? '';
                        if (trimmed.isEmpty) {
                          return 'Ingresa tu correo electrónico.';
                        }
                        if (!RegExp(
                          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                        ).hasMatch(trimmed)) {
                          return 'Ingresa un correo electrónico válido.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AsgSpacing.lg),
                    TextFormField(
                      controller: _passwordController,
                      enabled: !_submitting,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          tooltip:
                              _obscurePassword
                                  ? 'Mostrar contraseña'
                                  : 'Ocultar contraseña',
                          onPressed:
                              _submitting
                                  ? null
                                  : () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Ingresa tu contraseña.';
                        }
                        if (value.length < 8) {
                          return 'La contraseña debe tener mínimo 8 caracteres.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AsgSpacing.xl),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon:
                          _submitting
                              ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AsgColors.textInverse,
                                ),
                              )
                              : const Icon(Icons.login_rounded),
                      label: Text(
                        _submitting ? 'Iniciando sesión...' : 'Iniciar sesión',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({required this.message, this.isWarning = false});

  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final fg = isWarning ? AsgColors.warning : AsgColors.error;
    final bg = isWarning ? AsgColors.warningSurface : AsgColors.errorSurface;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: fg.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isWarning
                  ? Icons.settings_suggest_outlined
                  : Icons.error_outline_rounded,
              color: fg,
              size: 20,
            ),
            const SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
