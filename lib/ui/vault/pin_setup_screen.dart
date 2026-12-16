import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../providers/app_providers.dart';
import 'widgets/pin_keypad.dart';

/// Unified 4-digit PIN setup screen using the device numeric keyboard.
class PinSetupScreen extends ConsumerStatefulWidget {
  const PinSetupScreen({super.key});

  @override
  ConsumerState<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends ConsumerState<PinSetupScreen> {
  final _pinController = TextEditingController();
  final _confirmController = TextEditingController();
  final _pinFocus = FocusNode();
  final _confirmFocus = FocusNode();
  var _error = '';

  Future<void> _save() async {
    final pin = _pinController.text;
    final confirm = _confirmController.text;
    if (pin.length != AppConstants.pinLength) {
      setState(
        () => _error = 'PIN must be exactly ${AppConstants.pinLength} digits',
      );
      return;
    }
    if (pin != confirm) {
      setState(() => _error = 'PINs do not match');
      return;
    }
    try {
      await ref.read(pinServiceProvider).setPin(pin);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        AppConstants.prefPinSchemaVersion,
        AppConstants.currentPinSchemaVersion,
      );
      await prefs.setBool(AppConstants.prefForcePinReset, false);
      ref.invalidate(pinSetupProvider);
      if (mounted) context.pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set 4-digit PIN')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Create a single ${AppConstants.pinLength}-digit PIN for locked folders.',
            ),
            const SizedBox(height: 24),
            _PinField(
              label: 'PIN',
              controller: _pinController,
              focusNode: _pinFocus,
              autofocus: true,
              onCompleted: () => _confirmFocus.requestFocus(),
            ),
            const SizedBox(height: 20),
            _PinField(
              label: 'Confirm PIN',
              controller: _confirmController,
              focusNode: _confirmFocus,
              onCompleted: _save,
            ),
            const SizedBox(height: 12),
            if (_error.isNotEmpty)
              Text(
                _error,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const Spacer(),
            SafeArea(
              top: false,
              child: FilledButton(
                onPressed: _save,
                child: const Text('Save PIN'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _pinController.dispose();
    _confirmController.dispose();
    _pinFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }
}

/// Four squircle boxes over an invisible numeric-only device keyboard field.
class _PinField extends StatelessWidget {
  const _PinField({
    required this.label,
    required this.controller,
    required this.focusNode,
    this.autofocus = false,
    this.onCompleted,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback? onCompleted;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Column(
        children: [
          Text(label),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => focusNode.requestFocus(),
            child: SizedBox(
              height: 52,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ListenableBuilder(
                    listenable: controller,
                    builder: (_, __) => PinDots(
                      length: controller.text.length,
                      maxLength: AppConstants.pinLength,
                    ),
                  ),
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0,
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        autofocus: autofocus,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        maxLength: AppConstants.pinLength,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (v) {
                          if (v.length == AppConstants.pinLength) {
                            onCompleted?.call();
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
