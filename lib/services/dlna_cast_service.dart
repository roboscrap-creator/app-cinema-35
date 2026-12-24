// [BLINDADO - DLNA CAST UNIVERSAL REDE LOCAL] Descoberta SSDP rapida (~2s) e transmissao direta SOAP para Smart TVs sem app instalado.
// [BLINDADO - DLNA LG WEBOS TORRENT E TS] Suporte a IP LAN para Torrent, MIME .ts/.mkv/.mp4, fallback sem DIDL e ponte HTTP local.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

class DlnaDispositivo {
  final String nome;
  final String controlUrl;
  final String host;
  final String serviceType;

  const DlnaDispositivo({
    required this.nome,
    required this.controlUrl,
    required this.host,
    this.serviceType = 'urn:schemas-upnp-org:service:AVTransport:1',
  });
}

class DlnaCastService {
  static DlnaDispositivo? dispositivoAtivo;
  static HttpServer? _localBridge;
  static String _bridgeTargetUrl = '';
  static String _bridgeMime = 'video/mp4';

  static Future<String?> _obterIpLanParaTv(String tvHost) async {
    try {
      final prefixoTv = tvHost.split('.').take(3).join('.');
      String? fallback;
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith(prefixoTv)) return ip;
          if (ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.')) {
            fallback ??= ip;
          }
        }
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }

  static String _detectarMime(String url) {
    final u = url.toLowerCase();
    if (u.contains('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (u.contains('.ts') || u.contains('output=ts') || u.contains('output=mpegts')) return 'video/mp2t';
    if (u.contains('.mkv')) return 'video/x-matroska';
    if (u.contains('.webm')) return 'video/webm';
    return 'video/mp4';
  }

  static String _extPorMime(String mime) {
    if (mime.contains('mpegurl')) return 'stream.m3u8';
    if (mime.contains('mp2t')) return 'stream.ts';
    if (mime.contains('matroska')) return 'video.mkv';
    return 'video.mp4';
  }

  static Future<String?> _iniciarPonteHttpLocal(String targetUrl, String tvHost, String mime) async {
    final lanIp = await _obterIpLanParaTv(tvHost);
    if (lanIp == null) return null;
    _bridgeTargetUrl = targetUrl;
    _bridgeMime = mime;
    if (_localBridge == null) {
      _localBridge = await HttpServer.bind(InternetAddress.anyIPv4, 0, shared: true);
      _localBridge!.listen((HttpRequest req) async {
        HttpClient? hc;
        try {
          req.response.headers.set('Access-Control-Allow-Origin', '*');
          req.response.headers.set('Accept-Ranges', 'bytes');
          req.response.headers.set('transferMode.dlna.org', 'Streaming');
          req.response.headers.set('contentFeatures.dlna.org', 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000');
          if (req.method == 'HEAD') {
            req.response.statusCode = 200;
            req.response.headers.set('Content-Type', _bridgeMime);
            await req.response.close();
            return;
          }
          // [BLINDADO - DLNA HTTPCLIENT SEM CASCATA]
          hc = HttpClient();
          hc.autoUncompress = false;
          hc.connectionTimeout = const Duration(seconds: 10);
          hc.badCertificateCallback = (_, __, ___) => true;
          final upReq = await hc.getUrl(Uri.parse(_bridgeTargetUrl));
          upReq.headers.set('User-Agent', 'VLC/3.0.20 LibVLC/3.0.20');
          final range = req.headers.value('range');
          if (range != null && range.isNotEmpty) upReq.headers.set('Range', range);
          final upResp = await upReq.close();
          req.response.statusCode = upResp.statusCode;
          req.response.headers.set('Content-Type', _bridgeMime);
          if (upResp.contentLength > 0) {
            req.response.headers.set('Content-Length', upResp.contentLength.toString());
          }
          final cr = upResp.headers.value('content-range');
          if (cr != null) req.response.headers.set('Content-Range', cr);
          await req.response.addStream(upResp);
          await req.response.close();
        } catch (_) {
          try { await req.response.close(); } catch (_) {}
        } finally {
          hc?.close(force: true);
        }
      });
    }
    return 'http://$lanIp:${_localBridge!.port}/${_extPorMime(mime)}';
  }

  static Future<List<DlnaDispositivo>> descobrirTvs({Duration tempo = const Duration(milliseconds: 2200)}) async {
    final locations = <String>{};
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      final sub = sock.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final dg = sock?.receive();
        if (dg == null) return;
        final msg = utf8.decode(dg.data, allowMalformed: true);
        final m = RegExp(r'^LOCATION:\s*(\S+)', caseSensitive: false, multiLine: true).firstMatch(msg);
        if (m != null) {
          final loc = m.group(1)?.trim() ?? '';
          if (loc.startsWith('http')) locations.add(loc);
        }
      });

      final group = InternetAddress('239.255.255.250');
      for (final st in [
        'urn:schemas-upnp-org:service:AVTransport:1',
        'urn:schemas-upnp-org:device:MediaRenderer:1',
      ]) {
        final req = 'M-SEARCH * HTTP/1.1\r\n'
            'HOST: 239.255.255.250:1900\r\n'
            'MAN: "ssdp:discover"\r\n'
            'MX: 2\r\n'
            'ST: $st\r\n\r\n';
        sock.send(utf8.encode(req), group, 1900);
      }

      await Future.delayed(tempo);
      await sub.cancel();
    } catch (_) {
    } finally {
      try { sock?.close(); } catch (_) {}
    }

    if (locations.isEmpty) return [];

    final futs = locations.map(_inspecionarXml).toList();
    final res = await Future.wait(futs);
    final vistos = <String>{};
    final out = <DlnaDispositivo>[];
    for (final d in res) {
      if (d != null && vistos.add(d.controlUrl)) out.add(d);
    }
    return out;
  }

  static Future<DlnaDispositivo?> _inspecionarXml(String locationUrl) async {
    try {
      final uri = Uri.parse(locationUrl);
      final r = await http.get(uri).timeout(const Duration(seconds: 2));
      if (r.statusCode != 200) return null;
      final xml = utf8.decode(r.bodyBytes, allowMalformed: true);
      if (!xml.contains('AVTransport')) return null;

      final mNome = RegExp(r'<friendlyName>([^<]+)</friendlyName>', caseSensitive: false).firstMatch(xml);
      final nome = (mNome?.group(1) ?? uri.host).trim();

      final mSvc = RegExp(
        r'<service>.*?AVTransport:1.*?</service>',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(xml);
      if (mSvc == null) return null;
      final svcXml = mSvc.group(0)!;
      final mCtrl = RegExp(r'<controlURL>([^<]+)</controlURL>', caseSensitive: false).firstMatch(svcXml);
      if (mCtrl == null) return null;
      final ctrlRaw = mCtrl.group(1)!.trim();
      final ctrlUrl = uri.resolve(ctrlRaw).toString();

      return DlnaDispositivo(
        nome: nome,
        controlUrl: ctrlUrl,
        host: uri.host,
      );
    } catch (_) {
      return null;
    }
  }

  static String _escXml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static Future<bool> _enviarSoap(DlnaDispositivo tv, String acao, String corpo) async {
    try {
      final envelope = '<?xml version="1.0" encoding="utf-8"?>'
          '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
          '<s:Body><u:$acao xmlns:u="${tv.serviceType}">$corpo</u:$acao></s:Body></s:Envelope>';
      final r = await http.post(
        Uri.parse(tv.controlUrl),
        headers: {
          'Content-Type': 'text/xml; charset="utf-8"',
          'SOAPACTION': '"${tv.serviceType}#$acao"',
        },
        body: utf8.encode(envelope),
      ).timeout(const Duration(seconds: 5));
      return r.statusCode >= 200 && r.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _tentarSetEPlay(DlnaDispositivo tv, String url, String titulo, String mime, {bool comDidl = true}) async {
    final uEsc = _escXml(url);
    final tEsc = _escXml(titulo);
    String meta = '';
    if (comDidl) {
      final isLive = mime.contains('mpegurl') || mime.contains('mp2t');
      final dlnaFlags = isLive
          ? 'DLNA.ORG_OP=00;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000'
          : 'DLNA.ORG_OP=01;DLNA.ORG_CI=0';
      final proto = 'http-get:*:$mime:$dlnaFlags';
      final didl = '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
          'xmlns:dc="http://purl.org/dc/elements/1.1/" '
          'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
          '<item id="0" parentID="-1" restricted="1">'
          '<dc:title>$tEsc</dc:title>'
          '<upnp:class>object.item.videoItem</upnp:class>'
          '<res protocolInfo="$proto">$uEsc</res>'
          '</item></DIDL-Lite>';
      meta = _escXml(didl);
    }
    final okSet = await _enviarSoap(
      tv,
      'SetAVTransportURI',
      '<InstanceID>0</InstanceID><CurrentURI>$uEsc</CurrentURI><CurrentURIMetaData>$meta</CurrentURIMetaData>',
    );
    if (!okSet) return false;
    final okPlay = await _enviarSoap(tv, 'Play', '<InstanceID>0</InstanceID><Speed>1</Speed>');
    if (okPlay) dispositivoAtivo = tv;
    return okPlay;
  }

  static String? _converterTsParaM3u8(String url) {
    final u = url.trim();
    if (RegExp(r'\.ts(\?.*)?$', caseSensitive: false).hasMatch(u)) {
      return u.replaceFirst(RegExp(r'\.ts(\?.*)?$', caseSensitive: false), r'.m3u8$1');
    }
    if (u.contains('output=ts')) return u.replaceAll('output=ts', 'output=m3u8');
    if (u.contains('output=mpegts')) return u.replaceAll('output=mpegts', 'output=m3u8');
    return null;
  }

  static Future<bool> transmitirUrl(DlnaDispositivo tv, String urlOriginal, String titulo) async {
    final mime = _detectarMime(urlOriginal);
    String urlFinal = urlOriginal;

    // 1) Se for TorrServer local (127.0.0.1 / localhost), troca pelo IP real do celular na rede Wi-Fi!
    if (urlFinal.contains('127.0.0.1') || urlFinal.contains('localhost')) {
      final lanIp = await _obterIpLanParaTv(tv.host);
      if (lanIp != null) {
        urlFinal = urlFinal.replaceAll('127.0.0.1', lanIp).replaceAll('localhost', lanIp);
      }
    }

    // 2) Tenta enviar direto (com DIDL e depois sem DIDL — LG webOS costuma preferir sem DIDL)
    await _enviarSoap(tv, 'Stop', '<InstanceID>0</InstanceID>');
    final urlM3u8 = _converterTsParaM3u8(urlFinal);
    if (urlM3u8 != null) {
      const mimeHls = 'application/vnd.apple.mpegurl';
      if (await _tentarSetEPlay(tv, urlM3u8, titulo, mimeHls, comDidl: true)) return true;
      if (await _tentarSetEPlay(tv, urlM3u8, titulo, mimeHls, comDidl: false)) return true;
    }
    if (await _tentarSetEPlay(tv, urlFinal, titulo, mime, comDidl: true)) return true;
    if (await _tentarSetEPlay(tv, urlFinal, titulo, mime, comDidl: false)) return true;

    // 2b) Fallback na VPS (FFmpeg -c copy -> HLS .m3u8) para canais ao vivo .ts ou .mkv sem .m3u8 nativo
    final ehRemuxVps = (mime.contains('mp2t') || mime.contains('matroska')) &&
        !urlFinal.contains('127.0.0.1') &&
        !urlFinal.contains('localhost') &&
        !urlFinal.contains('51.161.161.190');
    if (ehRemuxVps) {
      const mimeHls = 'application/vnd.apple.mpegurl';
      final urlVpsHls = 'https://vps-e2db130e.vps.ovh.ca/hls/live.m3u8?url=${Uri.encodeComponent(urlFinal)}';
      if (await _tentarSetEPlay(tv, urlVpsHls, titulo, mimeHls, comDidl: true)) return true;
      if (await _tentarSetEPlay(tv, urlVpsHls, titulo, mimeHls, comDidl: false)) return true;
    }

    // 3) Fallback inteligente: ponte HTTP local na LAN do celular (resolve HTTPS/redirects/TS/LG webOS!)
    final urlPonte = await _iniciarPonteHttpLocal(urlFinal, tv.host, mime);
    if (urlPonte != null) {
      if (await _tentarSetEPlay(tv, urlPonte, titulo, mime, comDidl: true)) return true;
      if (await _tentarSetEPlay(tv, urlPonte, titulo, mime, comDidl: false)) return true;
    }
    return false;
  }

  static Future<bool> pausar(DlnaDispositivo tv) =>
      _enviarSoap(tv, 'Pause', '<InstanceID>0</InstanceID>');

  static Future<bool> retomar(DlnaDispositivo tv) =>
      _enviarSoap(tv, 'Play', '<InstanceID>0</InstanceID><Speed>1</Speed>');

  static Future<bool> parar(DlnaDispositivo tv) async {
    final ok = await _enviarSoap(tv, 'Stop', '<InstanceID>0</InstanceID>');
    if (dispositivoAtivo?.controlUrl == tv.controlUrl) dispositivoAtivo = null;
    try { await _localBridge?.close(force: true); } catch (_) {}
    _localBridge = null;
    return ok;
  }
}
