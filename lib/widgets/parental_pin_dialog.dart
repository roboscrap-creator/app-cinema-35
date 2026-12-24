import 'package:flutter/material.dart';
import '../services/parental_control_service.dart';

enum ParentalPinMode { unlock, setup, change }

class ParentalPinDialog extends StatefulWidget {
  final ParentalPinMode mode;
  final String? title;

  const ParentalPinDialog({
    super.key,
    required this.mode,
    this.title,
  });

  static Future<bool> show(
    BuildContext context, {
    required ParentalPinMode mode,
    String? title,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => ParentalPinDialog(mode: mode, title: title),
    );
    return ok == true;
  }

  @override
  State<ParentalPinDialog> createState() => _ParentalPinDialogState();
}

class _ParentalPinDialogState extends State<ParentalPinDialog> {
  String _digits = '';
  String? _pinAtualVerificado;
  String? _novoPinPrimeiro;
  String? _erro;
  bool _ocupado = false;

  String get _titulo {
    if (widget.mode == ParentalPinMode.setup) {
      return _novoPinPrimeiro == null
          ? 'Criar PIN Parental (4 dígitos)'
          : 'Confirmar novo PIN';
    }
    if (widget.mode == ParentalPinMode.change) {
      if (_pinAtualVerificado == null) return 'Digite o PIN atual';
      return _novoPinPrimeiro == null ? 'Digite o novo PIN' : 'Confirme o novo PIN';
    }
    return widget.title ?? 'Conteúdo +18 — Digite o PIN';
  }

  void _addDigit(String d) {
    if (_ocupado || _digits.length >= 4) return;
    setState(() {
      _erro = null;
      _digits += d;
    });
    if (_digits.length == 4) {
      _submit();
    }
  }

  void _backspace() {
    if (_ocupado || _digits.isEmpty) return;
    setState(() {
      _erro = null;
      _digits = _digits.substring(0, _digits.length - 1);
    });
  }

  Future<void> _submit() async {
    if (_ocupado || _digits.length != 4) return;
    setState(() => _ocupado = true);
    final svc = ParentalControlService.instance;

    if (widget.mode == ParentalPinMode.unlock) {
      final err = await svc.verifyPin(_digits);
      if (!mounted) return;
      if (err == null) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _erro = err;
          _digits = '';
          _ocupado = false;
        });
      }
      return;
    }

    if (widget.mode == ParentalPinMode.setup) {
      if (_novoPinPrimeiro == null) {
        setState(() {
          _novoPinPrimeiro = _digits;
          _digits = '';
          _ocupado = false;
        });
        return;
      }
      if (_digits != _novoPinPrimeiro) {
        setState(() {
          _erro = 'Os PINs não coincidem. Tente novamente.';
          _novoPinPrimeiro = null;
          _digits = '';
          _ocupado = false;
        });
        return;
      }
      await svc.setPin(_digits);
      await svc.verifyPin(_digits);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    }

    // change
    if (_pinAtualVerificado == null) {
      final err = await svc.verifyPin(_digits, desbloquear: false);
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _erro = err;
          _digits = '';
          _ocupado = false;
        });
      } else {
        setState(() {
          _pinAtualVerificado = _digits;
          _digits = '';
          _ocupado = false;
        });
      }
      return;
    }
    if (_novoPinPrimeiro == null) {
      setState(() {
        _novoPinPrimeiro = _digits;
        _digits = '';
        _ocupado = false;
      });
      return;
    }
    if (_digits != _novoPinPrimeiro) {
      setState(() {
        _erro = 'Os novos PINs não coincidem.';
        _novoPinPrimeiro = null;
        _digits = '';
        _ocupado = false;
      });
      return;
    }
    final err = await svc.changePin(_pinAtualVerificado!, _digits);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _erro = err;
        _digits = '';
        _ocupado = false;
      });
    } else {
      Navigator.of(context).pop(true);
    }
  }

  Widget _keyButton(String label, {VoidCallback? onTap, IconData? icon}) {
    return SizedBox(
      width: 68,
      height: 52,
      child: ElevatedButton(
        onPressed: _ocupado ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1F2433),
          foregroundColor: Colors.white,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: icon != null
            ? Icon(icon, size: 20)
            : Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF121622),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, color: Color(0xFFE50914), size: 32),
              const SizedBox(height: 8),
              Text(
                _titulo,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(4, (i) {
                  final filled = i < _digits.length;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: filled ? const Color(0xFFE50914) : Colors.transparent,
                      border: Border.all(color: Colors.white54, width: 1.5),
                    ),
                  );
                }),
              ),
              if (_erro != null) ...[
                const SizedBox(height: 12),
                Text(
                  _erro!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12.5),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  for (final n in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
                    _keyButton(n, onTap: () => _addDigit(n)),
                  _keyButton('⌫', icon: Icons.backspace_outlined, onTap: _backspace),
                  _keyButton('0', onTap: () => _addDigit('0')),
                  _keyButton('✕', icon: Icons.close, onTap: () => Navigator.of(context).pop(false)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
