import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/config/env.dart';
import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../data/auth_repository.dart';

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
    if (text.length < 8 || text.length > 72) {
      return 'La contraseña debe tener entre 8 y 72 caracteres.';
    }
    final hasUpper = RegExp(r'[A-Z]').hasMatch(text);
    final hasLower = RegExp(r'[a-z]').hasMatch(text);
    final hasDigit = RegExp(r'[0-9]').hasMatch(text);
    final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(text);
    if (!hasUpper || !hasLower || !hasDigit || !hasSymbol) {
      return 'Incluye mayúscula, minúscula, número y símbolo especial.';
    }
    return null;
  }

  Future<void> _submit() async {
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
    return Scaffold(
      appBar: AppBar(title: const Text('Crear cuenta')),
      body: AsgPageCanvas(
        maxWidth: 600,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AsgSpacing.xl),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Únete a MetricASG',
                        style: TextStyle(
                          color: AsgColors.brandPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Completa tu información personal para crear tu cuenta.',
                        style: TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: AsgSpacing.lg),
                      if (_errorMessage != null) ...[
                        Container(
                          padding: const EdgeInsets.all(AsgSpacing.md),
                          decoration: BoxDecoration(
                            color: AsgColors.errorSurface,
                            borderRadius: BorderRadius.circular(AsgRadii.sm),
                          ),
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: AsgColors.error,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.md),
                      ],
                      TextFormField(
                        controller: _nameCtrl,
                        enabled: !_submitting,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Nombre *',
                        ),
                        validator: (v) => _validateName(v, 'Nombre'),
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      TextFormField(
                        controller: _lastnameCtrl,
                        enabled: !_submitting,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Apellidos *',
                        ),
                        validator: (v) => _validateName(v, 'Apellidos'),
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      TextFormField(
                        controller: _positionCtrl,
                        enabled: !_submitting,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(labelText: 'Cargo *'),
                        validator: (v) => _validateName(v, 'Cargo'),
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      TextFormField(
                        controller: _emailCtrl,
                        enabled: !_submitting,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Correo electrónico *',
                        ),
                        validator: _validateEmail,
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      TextFormField(
                        controller: _phoneCtrl,
                        enabled: !_submitting,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Teléfono *',
                          hintText: '+529991112233',
                        ),
                        validator: _validatePhone,
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      TextFormField(
                        controller: _passwordCtrl,
                        enabled: !_submitting,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Contraseña *',
                          suffixIcon: IconButton(
                            tooltip:
                                _obscurePassword
                                    ? 'Mostrar contraseña'
                                    : 'Ocultar contraseña',
                            onPressed:
                                () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: _validatePassword,
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      TextFormField(
                        controller: _confirmCtrl,
                        enabled: !_submitting,
                        obscureText: _obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'Confirmar contraseña *',
                          suffixIcon: IconButton(
                            tooltip:
                                _obscureConfirm
                                    ? 'Mostrar contraseña'
                                    : 'Ocultar contraseña',
                            onPressed:
                                () => setState(
                                  () => _obscureConfirm = !_obscureConfirm,
                                ),
                            icon: Icon(
                              _obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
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
                        child: Text(
                          _submitting ? 'Registrando...' : 'Crear cuenta',
                        ),
                      ),
                    ],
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
