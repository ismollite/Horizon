"""Essai avec les vrais sites, dans les conditions de l'iPhone : aucun programme externe, rappels par pointeurs C.

    python tests/essai_reel.py <video|son> <hauteur> <lien> [node pour tester le solveur]
"""
import ctypes, json, os, pathlib, subprocess, sys, tempfile, time
racine = pathlib.Path(__file__).resolve().parent.parent
ressources = pathlib.Path(os.environ.get('HORIZON_RESSOURCES', racine / 'Ressources'))
sys.path[:0] = [str(racine / 'Moteur'), str(ressources / 'python/paquets')]
sys.dont_write_bytecode = True
vrai_popen = subprocess.Popen
class Interdit(vrai_popen):
    def __init__(self, *a, **k): raise OSError(45, 'ios does not support processes.')
for absent in ('sqlite3', '_sqlite3', 'curses', 'tkinter', 'wsgiref', 'venv', 'brotli', 'requests', 'curl_cffi'): sys.modules[absent] = None
import horizon_moteur as m
genre, hauteur, lien, *node = sys.argv[1:]
avances, tampons = [], {}
@ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_char_p, ctypes.c_char_p)
def evenement(t, j): avances.append(json.loads(j)['avance']); return 0
@ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_char_p)
def js(code):
    # même enveloppe que WKWebView.callAsyncJavaScript dans l'app
    enveloppe = 'const s=[];const console={log:x=>s.push(String(x))};' + code.decode() + '\nreturn s.join("\\n")'
    t = time.time()
    p = vrai_popen([node[0], '-e', "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>process.stdout.write(new Function(s)()))"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    sortie = p.communicate(enveloppe.encode())[0].decode()
    print(f'solveur : {time.time()-t:.1f} s')
    b = ctypes.create_string_buffer(json.dumps({'sortie': sortie}).encode()); a = ctypes.addressof(b); tampons[a] = b; return a
@ctypes.CFUNCTYPE(None, ctypes.c_void_p)
def liberer(a): del tampons[a]
subprocess.Popen = Interdit
adr = lambda f: ctypes.cast(f, ctypes.c_void_p).value
def appel(n, **k):
    t = time.time(); r = json.loads(m.appeler(n, json.dumps(k))); print(f'{n} {time.time()-t:.1f} s', json.dumps(r, ensure_ascii=False)[:900]); return r
with tempfile.TemporaryDirectory() as d:
    appel('brancher', evenement=adr(evenement), javascript=adr(js) if node else 0, liberer=adr(liberer), cache=os.path.join(d, 'cache'))
    if node: m.IMAGE_HD = 99999
    r = appel('analyser', texte=lien)
    if 'ok' in r:
        r = appel('telecharger', travail='t1', lien=r['ok']['lien'], genre=genre, hauteur=int(hauteur), dossier=os.path.join(d, '100% été'))
        for c in (r.get('ok') or {}).get('fichiers', []): print('  ', os.path.basename(c), os.path.getsize(c), 'octets')
        vus = [a for a in avances if a is not None]; print('avances', len(avances), vus[:1], vus[-1:], 'croissantes', vus == sorted(vus))
