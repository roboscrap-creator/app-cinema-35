import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ParentalControlService {
  ParentalControlService._();
  static final ParentalControlService instance = ParentalControlService._();

  static const String _kHash = 'cinemax_parental_pin_hash_v1';
  static const String _kSalt = 'cinemax_parental_pin_salt_v1';
  static const String _kErros = 'cinemax_parental_erros_v1';
  static const String _kLockUntil = 'cinemax_parental_lock_until_v1';
  static const Duration _kSessaoDuracao = Duration(minutes: 10);

  DateTime? _unlockedUntil;
  bool _hasPinCache = false;
  bool _loaded = false;

  Future<void> init() async {
    if (_loaded) return;
    final sp = await SharedPreferences.getInstance();
    final h = sp.getString(_kHash) ?? '';
    _hasPinCache = h.isNotEmpty;
    _loaded = true;
  }

  Future<bool> hasPin() async {
    await init();
    return _hasPinCache;
  }

  bool get isUnlocked {
    final u = _unlockedUntil;
    if (u == null) return false;
    if (DateTime.now().isAfter(u)) {
      _unlockedUntil = null;
      return false;
    }
    return true;
  }

  void lock() {
    _unlockedUntil = null;
  }

  void refreshUnlockWindow() {
    if (isUnlocked) {
      _unlockedUntil = DateTime.now().add(_kSessaoDuracao);
    }
  }

  static bool isValidPinFormat(String pin) {
    return RegExp(r'^\d{4}$').hasMatch(pin.trim());
  }

  String _gerarSalt() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    return base64UrlEncode(bytes);
  }

  String _hashPin(String salt, String pin) {
    return sha256.convert(utf8.encode('$salt:${pin.trim()}')).toString();
  }

  Future<int> remainingLockSeconds() async {
    final sp = await SharedPreferences.getInstance();
    final untilMs = sp.getInt(_kLockUntil) ?? 0;
    final diff = untilMs - DateTime.now().millisecondsSinceEpoch;
    return diff > 0 ? (diff / 1000).ceil() : 0;
  }

  Future<bool> setPin(String pin) async {
    if (!isValidPinFormat(pin)) return false;
    final sp = await SharedPreferences.getInstance();
    final salt = _gerarSalt();
    final hash = _hashPin(salt, pin);
    await sp.setString(_kSalt, salt);
    await sp.setString(_kHash, hash);
    await sp.setInt(_kErros, 0);
    await sp.setInt(_kLockUntil, 0);
    _hasPinCache = true;
    _loaded = true;
    return true;
  }

  /// Retorna null se sucesso; caso contrário, mensagem curta de erro.
  Future<String?> verifyPin(String pin, {bool desbloquear = true}) async {
    await init();
    if (!_hasPinCache) return 'PIN nao configurado.';
    final wait = await remainingLockSeconds();
    if (wait > 0) return 'Aguarde ${wait}s para tentar novamente.';
    if (!isValidPinFormat(pin)) return 'Digite 4 numeros.';

    final sp = await SharedPreferences.getInstance();
    final salt = sp.getString(_kSalt) ?? '';
    final expected = sp.getString(_kHash) ?? '';
    final got = _hashPin(salt, pin);

    if (got == expected) {
      await sp.setInt(_kErros, 0);
      await sp.setInt(_kLockUntil, 0);
      if (desbloquear) {
        _unlockedUntil = DateTime.now().add(_kSessaoDuracao);
      }
      return null;
    }

    final erros = (sp.getInt(_kErros) ?? 0) + 1;
    await sp.setInt(_kErros, erros);
    if (erros >= 5) {
      final until = DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch;
      await sp.setInt(_kLockUntil, until);
      return 'Muitas tentativas. Bloqueado por 5 min.';
    }
    if (erros >= 3) {
      final until = DateTime.now().add(const Duration(seconds: 30)).millisecondsSinceEpoch;
      await sp.setInt(_kLockUntil, until);
      return 'PIN incorreto. Aguarde 30s.';
    }
    return 'PIN incorreto (${3 - erros} tentativa(s) antes da trava).';
  }

  Future<String?> changePin(String atual, String novo) async {
    final err = await verifyPin(atual, desbloquear: false);
    if (err != null) return err;
    final ok = await setPin(novo);
    return ok ? null : 'O novo PIN deve ter 4 numeros.';
  }

  Future<String?> removePin(String atual) async {
    final err = await verifyPin(atual, desbloquear: false);
    if (err != null) return err;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kSalt);
    await sp.remove(_kHash);
    await sp.setInt(_kErros, 0);
    await sp.setInt(_kLockUntil, 0);
    _hasPinCache = false;
    _unlockedUntil = null;
    return null;
  }
}
