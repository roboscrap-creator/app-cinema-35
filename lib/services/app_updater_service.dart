import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/cinema_widgets.dart';

class AppUpdaterService {
  static String _expectedApkSha256 = '';
  static const String _repoApiUrl =
      'https://api.github.com/repos/roboscrap-creator/app-cinema-35/releases/tags/latest-apk';
  static const String _prefUltimoAssetId = 'cinema_ultimo_apk_asset_id';
  static const String _prefUltimoUpdatedAt = 'cinema_ultimo_apk_updated_at';
  // [BLINDADO - OTA ADIAR 24H] Nao insiste na mesma atualizacao por 24h se usuario clicar Depois.
  static const String _prefAdiadoVersao = 'cinema_ultimo_apk_adiado_versao';
  static const String _prefAdiadoTs = 'cinema_ultimo_apk_adiado_ts';
  static const MethodChannel _channel = MethodChannel('com.chiavegatti.cinema/torrserver');

  static Future<void> verificarAtualizacao(
    BuildContext context, {
    bool silencioso = true,
  }) async {
    try {
      final resp = await http
          .get(Uri.parse(_repoApiUrl), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        if (!silencioso && context.mounted) {
          _mostrarMensagem(context, 'Não foi possível verificar atualizações agora.');
        }
        return;
      }

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final assets = (data['assets'] as List<dynamic>? ?? []);
      Map<String, dynamic>? apkAsset;
      Map<String, dynamic>? verAsset;
      for (final a in assets) {
        if (a is Map<String, dynamic>) {
          final nome = (a['name'] ?? '').toString().toLowerCase();
          if (apkAsset == null && nome.endsWith('.apk')) apkAsset = a;
          if (verAsset == null && nome == 'version.json') verAsset = a;
        }
      }

      if (apkAsset == null) {
        if (!silencioso && context.mounted) {
          _mostrarMensagem(context, 'Nenhuma atualização encontrada.');
        }
        return;
      }

      final assetId = (apkAsset['id'] ?? '').toString();
      final updatedAt = (apkAsset['updated_at'] ?? '').toString();
      final downloadUrl = (apkAsset['browser_download_url'] ?? '').toString();
      final sizeBytes = (apkAsset['size'] as num?)?.toInt() ?? 0;
      final chaveVersao = '${assetId}_$updatedAt';

      final prefs = await SharedPreferences.getInstance();
      final jaInstalada = prefs.getString(_prefUltimoUpdatedAt) ?? '';

      // Na primeira abertura após instalar manualmente, registra a versão atual como base
      if (jaInstalada.isEmpty && silencioso) {
        await prefs.setString(_prefUltimoUpdatedAt, chaveVersao);
        await prefs.setString(_prefUltimoAssetId, assetId);
        return;
      }

      if (jaInstalada == chaveVersao) {
        if (!silencioso && context.mounted) {
          _mostrarMensagem(context, 'Seu aplicativo já está na versão mais recente!');
        }
        return;
      }

      if (silencioso) {
        final adiada = prefs.getString(_prefAdiadoVersao) ?? '';
        final adiadoTs = prefs.getInt(_prefAdiadoTs) ?? 0;
        if (adiada == chaveVersao &&
            (DateTime.now().millisecondsSinceEpoch - adiadoTs) < 86400000) {
          return;
        }
      }

      _expectedApkSha256 = '';
      if (verAsset != null) {
        try {
          final vUrl = (verAsset['browser_download_url'] ?? '').toString();
          if (vUrl.isNotEmpty) {
            final vr = await http.get(Uri.parse(vUrl)).timeout(const Duration(seconds: 5));
            if (vr.statusCode == 200) {
              final vj = jsonDecode(vr.body) as Map<String, dynamic>;
              final h = (vj['sha256'] ?? '').toString().trim().toLowerCase();
              if (h.length == 64) _expectedApkSha256 = h;
            }
          }
        } catch (_) {}
      }

      if (!context.mounted) return;
      _exibirDialogoAtualizacao(
        context: context,
        downloadUrl: downloadUrl,
        sizeBytes: sizeBytes,
        updatedAt: updatedAt,
        onConcluido: () async {
          await prefs.setString(_prefUltimoUpdatedAt, chaveVersao);
          await prefs.setString(_prefUltimoAssetId, assetId);
        },
        onAdiar: () async {
          await prefs.setString(_prefAdiadoVersao, chaveVersao);
          await prefs.setInt(_prefAdiadoTs, DateTime.now().millisecondsSinceEpoch);
        },
      );
    } catch (_) {
      if (!silencioso && context.mounted) {
        _mostrarMensagem(context, 'Erro de conexão ao verificar atualização.');
      }
    }
  }

  static void _mostrarMensagem(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: const Color(0xFF1A202C),
      ),
    );
  }

  static void _exibirDialogoAtualizacao({
    required BuildContext context,
    required String downloadUrl,
    required int sizeBytes,
    required String updatedAt,
    required Future<void> Function() onConcluido,
    Future<void> Function()? onAdiar,
  }) {
    final mb = sizeBytes > 0 ? '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '';
    final dataFmt = updatedAt.length >= 10 ? updatedAt.substring(0, 10) : updatedAt;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool baixando = false;
        double progresso = 0.0;
        String status = 'Uma nova versão do CineMax está disponível${mb.isNotEmpty ? " ($mb)" : ""}.\nPublicado em: $dataFmt';

        return StatefulBuilder(
          builder: (ctx, setModal) {
            Future<void> iniciarDownloadEInstalar() async {
              if (baixando) return;
              setModal(() {
                baixando = true;
                progresso = 0.0;
                status = 'Baixando atualização... 0%';
              });

              try {
                final paths = await _channel.invokeMapMethod<String, dynamic>('getPaths').timeout(const Duration(seconds: 15)); // [BLINDADO - TIMEOUT GETPATHS]
                final filesDir = (paths?['filesDir'] ?? Directory.systemTemp.path).toString();
                final apkFile = File('$filesDir/cinema_update.apk');
                if (await apkFile.exists()) {
                  await apkFile.delete();
                }

                // [BLINDADO - OTA INTEGRIDADE SHA256 E TIMEOUT] Timeout 30s por inatividade, throttle UI 1%/250ms, validacao tamanho e SHA-256.
                final client = http.Client();
                int recebido = 0;
                int total = sizeBytes;
                try {
                  final req = http.Request('GET', Uri.parse(downloadUrl));
                  final streamed = await client.send(req).timeout(const Duration(seconds: 30));
                  total = streamed.contentLength ?? sizeBytes;
                  int ultimoPctInt = -1;
                  int ultimoUiMs = 0;

                  final sink = apkFile.openWrite();
                  try {
                    await for (final chunk in streamed.stream.timeout(const Duration(seconds: 30))) {
                      sink.add(chunk);
                      recebido += chunk.length;
                      if (total > 0 && ctx.mounted) {
                        final pct = (recebido / total).clamp(0.0, 1.0);
                        final pctInt = (pct * 100).floor();
                        final agoraMs = DateTime.now().millisecondsSinceEpoch;
                        if (pctInt != ultimoPctInt || agoraMs - ultimoUiMs >= 250 || pctInt >= 100) {
                          ultimoPctInt = pctInt;
                          ultimoUiMs = agoraMs;
                          setModal(() {
                            progresso = pct;
                            status = 'Baixando atualização... $pctInt%';
                          });
                        }
                      }
                    }
                    await sink.flush();
                  } finally {
                    await sink.close();
                  }
                } finally {
                  client.close();
                }

                if (total > 0 && recebido != total) {
                  try { await apkFile.delete(); } catch (_) {}
                  throw Exception('Download incompleto ($recebido de $total bytes). Tente novamente.');
                }
                if (_expectedApkSha256.length != 64) {
                  throw Exception('SHA-256 do APK ausente ou invalido no version.json');
                }
                {
                  if (ctx.mounted) {
                    setModal(() => status = 'Verificando integridade (SHA-256)...');
                  }
                  final digest = (await sha256.bind(apkFile.openRead()).first).toString().toLowerCase();
                  if (digest != _expectedApkSha256) {
                    try { await apkFile.delete(); } catch (_) {}
                    throw Exception('Arquivo corrompido (SHA-256 divergente). Tente novamente.');
                  }
                }

                if (ctx.mounted) {
                  setModal(() {
                    status = 'Abrindo instalador do Android...';
                  });
                }

                // [BLINDADO - TIMEOUT INSTALLAPK]
                final res = await _channel.invokeMethod<String>('installApk', {
                  'path': apkFile.path,
                }).timeout(const Duration(seconds: 15));

                if (res == 'PERMISSION_NEEDED') {
                  if (ctx.mounted) {
                    setModal(() {
                      baixando = false;
                      status =
                          'Permita "Instalar apps desconhecidos" para o CineMax nas configurações e clique em Atualizar Agora novamente.';
                    });
                  }
                  return;
                }

                await onConcluido();
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                if (ctx.mounted) {
                  setModal(() {
                    baixando = false;
                    status = 'Falha ao baixar atualização: $e';
                  });
                }
              }
            }

            return AlertDialog(
              backgroundColor: const Color(0xFF141821),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFF5B82E), width: 1.8),
              ),
              title: const Row(
                children: [
                  Icon(Icons.system_update, color: Color(0xFFF5B82E), size: 28),
                  SizedBox(width: 10),
                  Text(
                    'Atualização Disponível',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(status, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  if (baixando) ...[
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: progresso > 0 ? progresso : null,
                      minHeight: 8,
                      backgroundColor: Colors.white12,
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFF5B82E)),
                    ),
                  ],
                ],
              ),
              actions: baixando
                  ? []
                  : [
                      CinemaFocusBox(
                        borderRadius: 8,
                        onTap: () async {
                          if (onAdiar != null) await onAdiar();
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Text('Depois', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      CinemaFocusBox(
                        autofocus: true,
                        borderRadius: 8,
                        onTap: iniciarDownloadEInstalar,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5B82E),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Atualizar Agora',
                            style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ],
            );
          },
        );
      },
    );
  }
}
