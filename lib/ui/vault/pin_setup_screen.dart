import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../providers/app_providers.dart';
import 'widgets/pin_keypad.dart';

/// First-launch PIN setup screen.
class PinSetupScreen extends ConsumerStatefulWidget {
  const PinSetupScreen({super.key});

  @override
  ConsumerState<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends ConsumerState<PinSetupScreen> {
  final _pinController = TextEditingController();
  final _confirmController = TextEditingController();
  var _enableBiometric = false;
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
      if (_enableBiometric) {
        await prefs.setBool(AppConstants.prefBiometricEnabled, true);
      }
      await prefs.setInt(
        AppConstants.prefPinSchemaVersion,
        AppConstants.currentPinSchemaVersion,
      );
      await prefs.setBool(AppConstants.prefForcePinReset, false);
      ref.read(appLockedProvider.notifier).state = false;
      ref.invalidate(pinSetupProvider);
      if (mounted) context.pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set up PIN')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Create a ${AppConstants.pinLength}-digit PIN to protect your gallery and vault.',
            ),
            const SizedBox(height: 24),
            _PinField(
              label: 'PIN',
              controller: _pinController,
              autofocus: true,
            ),
            const SizedBox(height: 20),
            _PinField(label: 'Confirm PIN', controller: _confirmController),
            const SizedBox(height: 12),
            if (_error.isNotEmpty)
              Text(
                _error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              child: SwitchListTile(
                title: const Text(
                  'Enable biometric unlock',
                  style: TextStyle(fontSize: 14),
                ),
                value: _enableBiometric,
                onChanged: (v) => setState(() => _enableBiometric = v),
              ),
            ),
            const Spacer(),
            SafeArea(
              top: false,
              child: FilledButton(
                onPressed: _save,
                child: const Text('Continue'),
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
    super.dispose();
  }
}

/// Six boxes drawn over an invisible number field.
class _PinField extends StatelessWidget {
  const _PinField({
    required this.label,
    required this.controller,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Column(
        children: [
          Text(label),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: Stack(
              children: [
                ListenableBuilder(
                  listenable: controller,
                  builder: (_, __) => PinDots(length: controller.text.length),
                ),
                Positioned.fill(
                  child: Opacity(
                    opacity: 0,
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: AppConstants.pinLength,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
