import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/config/env.dart';
import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/session_store.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../data/auth_repository.dart';
import 'auth_widgets.dart';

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
    if (_submitting) return;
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

  Widget _buildFormContent({
    required String? configError,
    required String? bannerMessage,
  }) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AuthBrandHeader(
            title: 'MetricASG',
            subtitle: 'Accede para evaluar y comprender tu nivel de madurez.',
          ),
          const SizedBox(height: AsgSpacing.xl),
          if (configError != null) ...[
            AuthFeedbackBanner(message: configError, isWarning: true),
            const SizedBox(height: AsgSpacing.lg),
          ],
          if (bannerMessage != null) ...[
            AuthFeedbackBanner(message: bannerMessage),
            const SizedBox(height: AsgSpacing.lg),
          ],
          AsgTextField(
            label: 'Correo electrónico',
            labelIcon: Icons.email_outlined,
            controller: _emailController,
            enabled: !_submitting,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            hintText: 'usuario@empresa.com',
            validator: (value) {
              final trimmed = value?.trim() ?? '';
              if (trimmed.isEmpty) {
                return 'Ingresa tu correo electrónico.';
              }
              if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(trimmed)) {
                return 'Ingresa un correo electrónico válido.';
              }
              return null;
            },
          ),
          const SizedBox(height: AsgSpacing.lg),
          AsgTextField(
            label: 'Contraseña',
            labelIcon: Icons.lock_outline_rounded,
            controller: _passwordController,
            enabled: !_submitting,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) => _submit(),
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
            label: Text(_submitting ? 'Iniciando sesión...' : 'Iniciar sesión'),
          ),
          const SizedBox(height: AsgSpacing.lg),
          const Row(
            children: [
              Expanded(child: Divider(color: AsgColors.borderSubtle)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: AsgSpacing.md),
                child: Text(
                  'o',
                  style: TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(child: Divider(color: AsgColors.borderSubtle)),
            ],
          ),
          const SizedBox(height: AsgSpacing.sm),
          Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  '¿No tienes cuenta?',
                  style: TextStyle(color: AsgColors.textMuted, fontSize: 14),
                ),
                TextButton(
                  onPressed:
                      _submitting ? null : () => context.push('/register'),
                  child: const Text('Regístrate'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final configError = AppEnv.configurationError;
    final bannerMessage = _errorMessage ?? authState.expiredMessage;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return Scaffold(
      body: AsgPageCanvas(
        maxWidth: 1020,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  constraints.maxWidth >= AsgBreakpoints.railMin &&
                  constraints.maxHeight >= 540 &&
                  textScale <= 1.6;
              final formContent = _buildFormContent(
                configError: configError,
                bannerMessage: bannerMessage,
              );

              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.lg,
                    vertical: AsgSpacing.xl,
                  ),
                  child:
                      wide
                          ? Card(
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AsgRadii.dialog,
                              ),
                              side: const BorderSide(
                                color: AsgColors.borderSubtle,
                              ),
                            ),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Expanded(
                                    flex: 11,
                                    child: _LoginPhotoPanel(),
                                  ),
                                  Expanded(
                                    flex: 10,
                                    child: Padding(
                                      padding: const EdgeInsets.all(
                                        AsgSpacing.xl * 1.25,
                                      ),
                                      child: Center(child: formContent),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          : ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(AsgSpacing.xl),
                                child: formContent,
                              ),
                            ),
                          ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LoginPhotoPanel extends StatelessWidget {
  const _LoginPhotoPanel();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/login.jpg',
          fit: BoxFit.cover,
          semanticLabel: 'Imagen institucional MetricASG',
          errorBuilder:
              (_, __, ___) => const ColoredBox(color: AsgColors.brandPrimary),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AsgColors.brandPrimary.withValues(alpha: 0.85),
                AsgColors.brandNavyLight.withValues(alpha: 0.78),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AsgSpacing.xl * 1.25),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/logo_white.png',
                height: 64,
                semanticLabel: 'Logotipo MetricASG blanco',
                errorBuilder:
                    (_, __, ___) => const Icon(
                      Icons.eco_rounded,
                      color: AsgColors.gaugeAccent,
                      size: 48,
                    ),
              ),
              const SizedBox(height: AsgSpacing.lg),
              const Text(
                '“Las empresas que lideran con propósito lideran el mercado.”',
                style: TextStyle(
                  color: AsgColors.textInverse,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
