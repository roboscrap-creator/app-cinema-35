import io,sys
p = 'lib/services/supabase_service.dart'
s = io.open(p, encoding='utf-8').read()
if 'CACHE TMDB VAZIA SEM REDE' in s:
    print('ja aplicado'); sys.exit(0)
i = s.find('static Future<void> _enriquecerNotasEmSegundoPlano')
j = s.find('final key = await getAnonKey();', i)
if i < 0 or j < 0 or j - i > 2000:
    print('ABORTADO: posicoes invalidas'); sys.exit(1)
D = chr(36)
guard = []
guard.append('    // [BLINDADO - CACHE TMDB VAZIA SEM REDE] Sem linhas na cache, nao ha o que enriquecer.')
guard.append('    final totalCache = await _contarCacheTmdb();')
guard.append('    if (totalCache == 0) return;')
bloco = chr(10).join(guard) + chr(10)
s2 = s[:j] + bloco + s[j:]
io.open(p, 'w', encoding='utf-8').write(s2)
print('OK: guarda inserida')
