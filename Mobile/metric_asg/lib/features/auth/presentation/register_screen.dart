import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/config/env.dart';
import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../data/auth_repository.dart';
import '../models/password_policy.dart';
import 'auth_widgets.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _lastnameCtrl = TextEditingController();
  final _positionCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _lastnameCtrl.dispose();
    _positionCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  String? _validateName(String? value, String label) {
    final text = value?.trim() ?? '';
    if (text.length < 2) {
      return '$label debe tener al menos 2 caracteres.';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty || !text.contains('@') || !text.contains('.')) {
      return 'Ingresa un correo electrónico válido.';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final text = value?.trim() ?? '';
    if (!RegExp(r'^\+?[0-9\s\-()]{10,15}$').hasMatch(text)) {
      return 'Ingresa un teléfono válido (10 a 15 dígitos).';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final text = value ?? '';
    final codePoints = text.runes.length;
    if (codePoints < 8 || codePoints > 72) {
      return 'La contraseña debe tener entre 8 y 72 caracteres.';
    }
    if (!isValidNewPassword(text)) {
      return 'Incluye mayúscula, minúscula, número y símbolo especial.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (!AppEnv.isConfigured) {
      setState(() => _errorMessage = AppEnv.configurationError);
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      await ref
          .read(authRepositoryProvider)
          .register(
            name: _nameCtrl.text,
            lastname: _lastnameCtrl.text,
            position: _positionCtrl.text,
            email: _emailCtrl.text,
            phone: _phoneCtrl.text,
            password: _passwordCtrl.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cuenta creada correctamente. Ya puedes iniciar sesión.',
          ),
        ),
      );
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/login');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _errorMessage =
                'No fue posible completar el registro. Inténtalo nuevamente.',
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final nameField = AsgTextField(
      label: 'Nombre',
      labelIcon: Icons.person_outline_rounded,
      requiredField: true,
      controller: _nameCtrl,
      enabled: !_submitting,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.givenName],
      validator: (v) => _validateName(v, 'Nombre'),
    );

    final lastnameField = AsgTextField(
      label: 'Apellidos',
      labelIcon: Icons.person_outline_rounded,
      requiredField: true,
      controller: _lastnameCtrl,
      enabled: !_submitting,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.familyName],
      validator: (v) => _validateName(v, 'Apellidos'),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Crear cuenta')),
      body: AsgPageCanvas(
        maxWidth: 640,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AsgSpacing.xl),
                child: Form(
                  key: _formKey,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final twoNameColumns =
                          constraints.maxWidth >= 460 && textScale <= 1.5;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const AuthBrandHeader(
                            title: 'Únete a MetricASG',
                            subtitle:
                                'Completa tu información personal para crear tu cuenta.',
                            logoHeight: 48,
                          ),
                          const SizedBox(height: AsgSpacing.xl),
                          if (_errorMessage != null) ...[
                            AuthFeedbackBanner(message: _errorMessage!),
                            const SizedBox(height: AsgSpacing.lg),
                          ],
                          if (twoNameColumns)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: nameField),
                                const SizedBox(width: AsgSpacing.md),
                                Expanded(child: lastnameField),
                              ],
                            )
                          else ...[
                            nameField,
                            const SizedBox(height: AsgSpacing.md),
                            lastnameField,
                          ],
                          const SizedBox(height: AsgSpacing.md),
                          AsgTextField(
                            label: 'Puesto',
                            labelIcon: Icons.work_outline_rounded,
                            requiredField: true,
                            controller: _positionCtrl,
                            enabled: !_submitting,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.next,
                            validator: (v) => _validateName(v, 'Puesto'),
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          AsgTextField(
                            label: 'Correo electrónico',
                            labelIcon: Icons.email_outlined,
                            requiredField: true,
                            controller: _emailCtrl,
                            enabled: !_submitting,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            hintText: 'usuario@empresa.com',
                            validator: _validateEmail,
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          AsgTextField(
                            label: 'Teléfono',
                            labelIcon: Icons.phone_outlined,
                            requiredField: true,
                            controller: _phoneCtrl,
                            enabled: !_submitting,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [
                              AutofillHints.telephoneNumber,
                            ],
                            hintText: '+529991112233',
                            validator: _validatePhone,
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          AsgTextField(
                            label: 'Contraseña',
                            labelIcon: Icons.lock_outline_rounded,
                            requiredField: true,
                            controller: _passwordCtrl,
                            enabled: !_submitting,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.newPassword],
                            suffixIcon: IconButton(
                              tooltip:
                                  _obscurePassword
                                      ? 'Mostrar contraseña'
                                      : 'Ocultar contraseña',
                              onPressed:
                                  _submitting
                                      ? null
                                      : () => setState(
                                        () =>
                                            _obscurePassword =
                                                !_obscurePassword,
                                      ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                            validator: _validatePassword,
                          ),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _passwordCtrl,
                            builder: (context, value, _) {
                              final rules = newPasswordRequirements(value.text);
                              return Column(
                                children: List.generate(rules.length, (index) {
                                  final met = rules[index];
                                  final color = met ? AsgColors.success : AsgColors.textMuted;
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Icon(met ? Icons.check_circle_outline : Icons.radio_button_unchecked,
                                            size: 16, color: color,
                                            semanticLabel: met ? 'Cumplido' : 'Pendiente'),
                                        const SizedBox(width: AsgSpacing.sm),
                                        Expanded(child: Text(passwordRequirementLabels[index],
                                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color))),
                                      ],
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          AsgTextField(
                            label: 'Confirmar contraseña',
                            labelIcon: Icons.lock_outline_rounded,
                            requiredField: true,
                            controller: _confirmCtrl,
                            enabled: !_submitting,
                            obscureText: _obscureConfirm,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                            suffixIcon: IconButton(
                              tooltip:
                                  _obscureConfirm
                                      ? 'Mostrar contraseña'
                                      : 'Ocultar contraseña',
                              onPressed:
                                  _submitting
                                      ? null
                                      : () => setState(
                                        () =>
                                            _obscureConfirm = !_obscureConfirm,
                                      ),
                              icon: Icon(
                                _obscureConfirm
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                            validator: (value) {
                              if (value != _passwordCtrl.text) {
                                return 'Las contraseñas no coinciden.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AsgSpacing.xl),
                          FilledButton(
                            onPressed: _submitting ? null : _submit,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (_submitting)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AsgColors.textInverse,
                                    ),
                                  )
                                else
                                  const Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 18,
                                  ),
                                const SizedBox(width: AsgSpacing.sm),
                                Flexible(
                                  child: Text(
                                    _submitting
                                        ? 'Registrando...'
                                        : 'Crear cuenta',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
