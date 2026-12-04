// [BLINDADO - DLNA CAST UNIVERSAL REDE LOCAL] Descoberta SSDP rapida (~2s) e transmissao direta SOAP para Smart TVs sem app instalado.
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

  static Future<bool> transmitirUrl(DlnaDispositivo tv, String url, String titulo) async {
    final uEsc = _escXml(url);
    final tEsc = _escXml(titulo);
    final isHls = url.toLowerCase().contains('.m3u8');
    final proto = isHls
        ? 'http-get:*:application/vnd.apple.mpegurl:*'
        : 'http-get:*:video/mp4:*';
    final didl = '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
        '<item id="0" parentID="-1" restricted="1">'
        '<dc:title>$tEsc</dc:title>'
        '<upnp:class>object.item.videoItem</upnp:class>'
        '<res protocolInfo="$proto">$uEsc</res>'
        '</item></DIDL-Lite>';
    final okSet = await _enviarSoap(
      tv,
      'SetAVTransportURI',
      '<InstanceID>0</InstanceID><CurrentURI>$uEsc</CurrentURI><CurrentURIMetaData>${_escXml(didl)}</CurrentURIMetaData>',
    );
    if (!okSet) return false;
    final okPlay = await _enviarSoap(tv, 'Play', '<InstanceID>0</InstanceID><Speed>1</Speed>');
    if (okPlay) dispositivoAtivo = tv;
    return okPlay;
  }

  static Future<bool> pausar(DlnaDispositivo tv) =>
      _enviarSoap(tv, 'Pause', '<InstanceID>0</InstanceID>');

  static Future<bool> retomar(DlnaDispositivo tv) =>
      _enviarSoap(tv, 'Play', '<InstanceID>0</InstanceID><Speed>1</Speed>');

  static Future<bool> parar(DlnaDispositivo tv) async {
    final ok = await _enviarSoap(tv, 'Stop', '<InstanceID>0</InstanceID>');
    if (dispositivoAtivo?.controlUrl == tv.controlUrl) dispositivoAtivo = null;
    return ok;
  }
}
