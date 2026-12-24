import 'package:flutter/material.dart';
import '../services/parental_control_service.dart';
import '../widgets/parental_pin_dialog.dart';

class ParentalSettingsScreen extends StatefulWidget {
  const ParentalSettingsScreen({super.key});

  @override
  State<ParentalSettingsScreen> createState() => _ParentalSettingsScreenState();
}

class _ParentalSettingsScreenState extends State<ParentalSettingsScreen> {
  final _svc = ParentalControlService.instance;
  bool _temPin = false;
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final tem = await _svc.hasPin();
    if (!mounted) return;
    setState(() {
      _temPin = tem;
      _carregando = false;
    });
  }

  Future<void> _abrirAreaAdulta() async {
    final ok = await ParentalPinDialog.show(
      context,
      mode: _temPin ? ParentalPinMode.unlock : ParentalPinMode.setup,
      title: 'Conteúdo +18 — Digite o PIN',
    );
    if (!ok || !mounted) return;
    await _carregar();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const _AdultVaultScreen()),
    );
    _svc.lock();
    if (mounted) setState(() {});
  }

  Future<void> _alterarPin() async {
    final ok = await ParentalPinDialog.show(context, mode: ParentalPinMode.change);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PIN parental alterado com sucesso.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0E17),
        title: const Text('Controle Parental & +18'),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141A29),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _temPin ? Icons.verified_user : Icons.shield_outlined,
                        color: _temPin ? const Color(0xFF2ECC71) : const Color(0xFFE5A93B),
                        size: 32,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          _temPin
                              ? 'PIN ativo. Conteúdo +18 permanece oculto das abas normais, busca e IA Max até você desbloquear aqui.'
                              : 'Nenhum PIN configurado ainda. Crie um PIN de 4 dígitos para proteger e acessar a área +18.',
                          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ListTile(
                  tileColor: const Color(0xFF141A29),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: const Icon(Icons.lock_open, color: Color(0xFFE50914)),
                  title: Text(
                    _temPin ? 'Abrir área +18 (Protegida por PIN)' : 'Criar PIN e ativar área +18',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Trava e oculta automaticamente ao sair ou minimizar.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.white54),
                  onTap: _abrirAreaAdulta,
                ),
                if (_temPin) ...[
                  const SizedBox(height: 12),
                  ListTile(
                    tileColor: const Color(0xFF141A29),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: const Icon(Icons.pin, color: Colors.white70),
                    title: const Text('Alterar PIN parental', style: TextStyle(color: Colors.white)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white54),
                    onTap: _alterarPin,
                  ),
                  if (_svc.isUnlocked) ...[
                    const SizedBox(height: 12),
                    ListTile(
                      tileColor: const Color(0xFF141A29),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      leading: const Icon(Icons.lock, color: Color(0xFFE5A93B)),
                      title: const Text('Bloquear sessão agora', style: TextStyle(color: Colors.white)),
                      onTap: () {
                        _svc.lock();
                        setState(() {});
                      },
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}

class _AdultVaultScreen extends StatefulWidget {
  const _AdultVaultScreen();

  @override
  State<_AdultVaultScreen> createState() => _AdultVaultScreenState();
}

class _AdultVaultScreenState extends State<_AdultVaultScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      ParentalControlService.instance.lock();
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ParentalControlService.instance.lock();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0E17),
        title: const Text('Conteúdo +18 (Desbloqueado)'),
        actions: [
          IconButton(
            tooltip: 'Bloquear e sair',
            icon: const Icon(Icons.lock_outline),
            onPressed: () {
              ParentalControlService.instance.lock();
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_user_outlined, color: Color(0xFF2ECC71), size: 48),
              SizedBox(height: 14),
              Text(
                'Área +18 isolada e protegida por PIN',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 8),
              Text(
                'No momento não há canais ou vídeos explícitos no catálogo. Quando forem adicionados, aparecerão exclusivamente aqui.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60, fontSize: 13.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
