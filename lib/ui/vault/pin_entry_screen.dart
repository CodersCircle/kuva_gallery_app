import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/pin_service.dart';
import '../../providers/app_providers.dart';
import 'widgets/pin_keypad.dart';

/// Unified 4-digit PIN entry screen using the device numeric keyboard.
class PinEntryScreen extends ConsumerStatefulWidget {
  const PinEntryScreen({
    super.key,
    required this.title,
    this.albumId,
    required this.onSuccessRoute,
    this.popOnSuccess = false,
  });

  final String title;
  final String? albumId;
  final String onSuccessRoute;
  final bool popOnSuccess;

  @override
  ConsumerState<PinEntryScreen> createState() => _PinEntryScreenState();
}

class _PinEntryScreenState extends ConsumerState<PinEntryScreen> {
  final _pinController = TextEditingController();
  final _focusNode = FocusNode();
  var _error = '';
  var _loading = false;
  var _ready = false;
  var _deviceAuthAvailable = false;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    await ref.read(pinServiceProvider).isPinSet();
    final bioAvailable = await ref.read(biometricServiceProvider).isAvailable();

    if (!mounted) return;
    setState(() {
      _deviceAuthAvailable = bioAvailable;
      _ready = true;
    });
    _focusNode.requestFocus();
  }

  void _onChanged(String value) {
    if (!_ready || _loading) return;
    if (_error.isNotEmpty) setState(() => _error = '');
    if (value.length == AppConstants.pinLength) {
      _submit();
    }
  }

  Future<void> _submit() async {
    final pin = _pinController.text;
    if (!_ready || _loading || !PinService.isValidFormat(pin)) return;

    setState(() {
      _loading = true;
      _error = '';
    });

    var valid = false;
    if (widget.albumId != null) {
      valid = await ref
          .read(lockRepositoryProvider)
          .verifyAlbumPin(widget.albumId!, pin);
      if (valid) {
        ref
            .read(unlockedAlbumsProvider.notifier)
            .update((s) => {...s, widget.albumId!});
      }
    } else {
      valid = await ref.read(pinServiceProvider).verifyPin(pin);
    }

    if (!mounted) return;
    setState(() => _loading = false);

    if (valid) {
      _onUnlockSuccess();
    } else {
      _pinController.clear();
      setState(() => _error = 'Incorrect PIN');
      _focusNode.requestFocus();
    }
  }

  void _onUnlockSuccess() {
    if (widget.popOnSuccess) {
      context.pop(true);
    } else {
      context.go(widget.onSuccessRoute);
    }
  }

  Future<void> _useDeviceAuth() async {
    if (!_ready || _loading) return;
    final ok = await ref
        .read(biometricServiceProvider)
        .authenticate(reason: widget.title);
    if (!ok || !mounted) return;
    if (widget.albumId != null) {
      ref
          .read(unlockedAlbumsProvider.notifier)
          .update((s) => {...s, widget.albumId!});
    }
    _onUnlockSuccess();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              Text(
                'Enter your ${AppConstants.pinLength}-digit PIN',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 24),
              GestureDetector(
                onTap: () => _focusNode.requestFocus(),
                child: SizedBox(
                  height: 56,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ListenableBuilder(
                        listenable: _pinController,
                        builder: (_, __) => PinDots(
                          length: _pinController.text.length,
                          maxLength: AppConstants.pinLength,
                        ),
                      ),
                      Positioned.fill(
                        child: Opacity(
                          opacity: 0,
                          child: TextField(
                            controller: _pinController,
                            focusNode: _focusNode,
                            autofocus: true,
                            enabled: _ready && !_loading,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            maxLength: AppConstants.pinLength,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: _onChanged,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _error,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (_loading) ...[
                const SizedBox(height: 20),
                const Center(child: CircularProgressIndicator()),
              ],
              const SizedBox(height: 28),
              ListenableBuilder(
                listenable: _pinController,
                builder: (_, __) => FilledButton(
                  onPressed:
                      _ready &&
                          PinService.isValidFormat(_pinController.text) &&
                          !_loading
                      ? _submit
                      : null,
                  child: const Text('Unlock'),
                ),
              ),
              if (_deviceAuthAvailable) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _ready && !_loading ? _useDeviceAuth : null,
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedFingerprintScan,
                    size: 20,
                  ),
                  label: const Text('Use device lock'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
