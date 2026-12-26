"""Moteur d'Horizon : yt-dlp exécuté dans l'app iPhone.

L'app appelle `appeler(fonction, json)` et reçoit toujours du JSON. Pendant un téléchargement, le moteur
prévient l'app par une fonction C dont l'adresse est donnée à `brancher`.
Sur l'iPhone il n'y a ni ffmpeg ni autre programme : l'image et le son sont choisis dans des formats
que l'iPhone lit, téléchargés séparément s'il le faut, puis réunis par l'app.
"""
import ctypes
import hashlib
import ipaddress
import json
import os
import re
import shutil
import ssl
import threading
import time
import urllib.request
import zipfile
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

DUREE_CACHE = 600
IMAGE_HD = 720

_evenement = None  # (travail, json) -> 1 pour annuler
_javascript = None  # (code) -> adresse du résultat, à libérer
_liberer = None
_infos = {}
_verrou = threading.Lock()
_local = threading.local()


class Souci(Exception):
    """Erreur dont le message est destiné à l'utilisateur."""


# ---------- liens ----------

PLATEFORMES = [
    ('YouTube', ('youtube.com', 'youtu.be')), ('Instagram', ('instagram.com',)), ('TikTok', ('tiktok.com',)),
    ('Facebook', ('facebook.com', 'fb.watch')), ('X', ('x.com', 'twitter.com')), ('Reddit', ('reddit.com', 'redd.it')),
    ('Vimeo', ('vimeo.com',)), ('SoundCloud', ('soundcloud.com',)), ('Twitch', ('twitch.tv',)),
    ('Dailymotion', ('dailymotion.com', 'dai.ly')), ('Pinterest', ('pinterest.com', 'pinterest.fr', 'pin.it')),
]


def extraire_lien(texte):
    trouve = re.search(r'https?://[^\s<>"\']+', str(texte or '')[:4000], re.I)
    if not trouve:
        return None
    try:
        u = urlsplit(trouve[0].rstrip(').,;!»'))
        hote = (u.hostname or '').lower()
        if u.username or u.password or u.port:
            return None
    except ValueError:
        return None
    try:
        ipaddress.ip_address(hote)
        return None
    except ValueError:
        pass
    if '.' not in hote or re.search(r'\.(local|localhost|internal|lan|home|test)$', hote):
        return None
    # marqueurs de suivi, différents à chaque partage
    garde = [(k, v) for k, v in parse_qsl(u.query, keep_blank_values=True)
             if not re.fullmatch(r'si|igsh|igshid|fbclid|utm_\w+', k)]
    return urlunsplit((u.scheme.lower(), hote, u.path or '/', urlencode(garde), ''))


def plateforme(lien):
    hote = urlsplit(lien).hostname or ''
    for nom, domaines in PLATEFORMES:
        if any(hote == d or hote.endswith('.' + d) for d in domaines):
            return nom
    return hote.removeprefix('www.')


# ---------- messages ----------

def expliquer(erreur):
    s = str(erreur).lower()
    regles = [
        (r'unsupported url|no suitable extractor', 'Ce site ou ce type de lien n’est pas pris en charge.'),
        (r'\bdrm\b', 'Ce contenu est protégé : il ne peut pas être téléchargé.'),
        (r'not a bot', 'Le site demande une vérification. Réessaie plus tard ou depuis un autre réseau.'),
        (r'private|log ?in|logged|sign in|empty media response|registered users|confirm your age', 'Le site demande une connexion, ou ce contenu est privé.'),
        (r'no video|no media|no formats|requested format', 'Aucune vidéo ni aucun son dans cette publication.'),
        (r'\b429\b|rate.?limit|too many', 'Le site limite les demandes. Réessaie dans quelques minutes.'),
        (r'\b404\b|unavailable|removed|not available|does not exist', 'Ce contenu n’est pas disponible ou a été supprimé.'),
        (r'no space left', 'L’iPhone n’a plus assez de place.'),
        (r'getaddrinfo|nodename nor servname|timed out|unreachable|connection|network is down', 'Le site ne répond pas. Vérifie ta connexion.'),
    ]
    for motif, message in regles:
        if re.search(motif, s):
            return message
    return 'Le téléchargement a échoué. Si cela se répète, mets le moteur à jour dans les réglages.'


# ---------- choix des formats ----------

def _direct(f):
    return str(f.get('protocol', '')).startswith('http') and 'dash_segments' not in str(f.get('protocol'))


def _video(f):
    v = str(f.get('vcodec') or '')
    if v == 'none' or f.get('has_drm') or not f.get('url'):
        return 0
    if v.startswith(('avc', 'h264')):
        return 3
    if v.startswith(('hvc', 'hev', 'h265')):
        return 2
    # codec inconnu : un mp4 donné tel quel par le site est presque toujours du H.264
    return 1 if not v and f.get('ext') in ('mp4', 'mov') and f.get('resolution') != 'audio only' else 0


def _son(f):
    a = str(f.get('acodec') or '')
    if a == 'none' or f.get('has_drm') or not f.get('url'):
        return 0
    if a.startswith(('mp4a', 'aac')):
        return 3
    if a.startswith('mp3') or (not a and f.get('ext') == 'mp3'):
        return 2
    return 0


def _hauteur(f):
    """Le petit côté : 1080 pour une vidéo 1080p, qu'elle soit couchée ou debout."""
    cotes = [c for c in (f.get('width'), f.get('height')) if c]
    return min(cotes) if cotes else 0


def _seulement_son(f):
    return f.get('vcodec') == 'none' or f.get('resolution') == 'audio only'


def _meilleur_son(formats):
    sons = [f for f in formats if _seulement_son(f) and _son(f)]
    return max(sons, default=None, key=lambda f: (
        f.get('language_preference') or -1, _direct(f), _son(f), f.get('preference') or 0, f.get('quality') or 0, f.get('abr') or f.get('tbr') or 0))


def choisir(formats, genre, hauteur=1080):
    """Renvoie les formats à prendre : un seul, ou l'image puis le son."""
    if genre == 'son':
        son = _meilleur_son(formats)
        if son:
            return [son]
        # pas de piste seule : la plus légère des vidéos sonores suffit, l'app en gardera le son
        videos = [f for f in formats if _video(f) and f.get('acodec') != 'none']
        if videos:
            return [max(videos, key=lambda f: (_direct(f), f.get('preference') or 0, f.get('abr') or 0, -(f.get('tbr') or 0)))]
        raise Souci('Aucun son dans cette publication.')

    son = _meilleur_son(formats)
    videos = [f for f in formats if _video(f)]
    if not videos:
        raise Souci('Aucune vidéo lisible par l’iPhone dans cette publication.')
    dans_limite = [f for f in videos if _hauteur(f) <= hauteur] or [min(videos, key=_hauteur)]
    image = max(dans_limite, key=lambda f: (
        _direct(f), (f.get('preference') or 0) > -2, f.get('acodec') != 'none' or son is not None, _hauteur(f),
        min(f.get('fps') or 30, 60) > 30, _video(f), f.get('tbr') or 0))
    if image.get('acodec') == 'none' and son:
        return [image, son]
    return [image]


# ---------- yt-dlp ----------

class _Journal:
    def debug(self, _):
        pass
    info = warning = error = debug


def _options(**plus):
    return {
        'quiet': True, 'no_warnings': True, 'logger': _Journal(), 'noprogress': True, 'color': 'never',
        'noplaylist': True, 'playlist_items': '1', 'socket_timeout': 20, 'retries': 5, 'fragment_retries': 5,
        'concurrent_fragment_downloads': 4, 'fixup': 'never', 'cachedir': _dossier_cache(),
        'allowed_extractors': ['default', '-generic'], 'js_runtimes': {}, **plus,
    }


def _dossier_cache():
    return os.environ.get('HORIZON_CACHE') or False


def _extraire(lien, avec_js):
    import yt_dlp
    _local.js = avec_js
    try:
        with yt_dlp.YoutubeDL(_options()) as y:
            infos = y.extract_info(lien, download=False)
    finally:
        _local.js = False
    while infos and infos.get('_type') in ('playlist', 'multi_video'):
        infos = next(iter(infos.get('entries') or []), None)
    if not infos:
        raise Souci('Aucune vidéo ni aucun son dans cette publication.')
    if infos.get('live_status') in ('is_live', 'is_upcoming'):
        raise Souci('Ce direct n’est pas terminé. Réessaie après sa fin.')
    # restes du choix automatique de yt-dlp : gardés, ils faussent le téléchargement (erreur 400 sur YouTube)
    for reste in ('requested_formats', 'requested_downloads', 'requested_entries'):
        infos.pop(reste, None)
    return infos


def _infos_de(lien, neuf=False):
    with _verrou:
        for vieux in [k for k, (t, _) in _infos.items() if time.time() - t > DUREE_CACHE]:
            del _infos[vieux]
        if not neuf and lien in _infos:
            return _infos[lien][1]
    youtube = plateforme(lien) == 'YouTube'
    try:
        infos = _extraire(lien, False)
        meilleure = max((_hauteur(f) for f in infos.get('formats') or [] if _video(f)), default=0)
        insuffisant = youtube and meilleure < IMAGE_HD
    except Souci:
        raise
    except Exception:
        if not (youtube and _javascript):
            raise
        infos, insuffisant = None, True
    # Voie rapide d'abord. Le solveur JavaScript, plus lent, ne sert que si YouTube cache des formats.
    if insuffisant and _javascript:
        try:
            _installer_solveur()
            infos = _extraire(lien, True)
        except Exception:
            if infos is None:
                raise
    with _verrou:
        _infos[lien] = (time.time(), infos)
    return infos


_solveur_pret = False


def _installer_solveur():
    """Branche le moteur web de l'iPhone comme solveur des vérifications JavaScript de YouTube."""
    global _solveur_pret
    if _solveur_pret:
        return
    import yt_dlp.version
    from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
    from yt_dlp.extractor.youtube.jsc.provider import JsChallengeProviderError, register_preference, register_provider

    @register_provider
    class HorizonJCP(EJSBaseJCP):
        PROVIDER_NAME = 'horizon'
        PROVIDER_VERSION = '1.0.0'
        JS_RUNTIME_NAME = 'webkit'
        BUG_REPORT_LOCATION = 'horizon'

        def is_available(self, /):
            return bool(getattr(_local, 'js', False) and _javascript and self._available)

        def _run_js_runtime(self, stdin, /):
            adresse = _javascript(stdin.encode())
            if not adresse:
                raise JsChallengeProviderError('pas de réponse')
            try:
                reponse = json.loads(ctypes.string_at(adresse))
            finally:
                _liberer(adresse)
            if 'erreur' in reponse:
                raise JsChallengeProviderError(reponse['erreur'])
            return reponse['sortie']

    register_preference(HorizonJCP)(lambda *_: 1000)
    _solveur_pret = True


# ---------- fonctions appelées par l'app ----------

def brancher(evenement=0, javascript=0, liberer=0, cache=None):
    global _evenement, _javascript, _liberer
    _evenement = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_char_p, ctypes.c_char_p)(evenement) if evenement else None
    _javascript = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_char_p)(javascript) if javascript else None
    _liberer = ctypes.CFUNCTYPE(None, ctypes.c_void_p)(liberer) if liberer else None
    if cache:
        os.makedirs(cache, exist_ok=True)
        os.environ['HORIZON_CACHE'] = cache
    import yt_dlp.version
    return {'version': yt_dlp.version.__version__}


def analyser(texte):
    lien = extraire_lien(texte)
    if not lien:
        raise Souci('Colle un lien complet, qui commence par https://')
    i = _infos_de(lien)
    formats = i.get('formats') or []
    hauteurs = {_hauteur(f) for f in formats if _video(f)}
    qualites = sorted({q for q in (2160, 1440, 1080, 720, 480) if any(h >= q for h in hauteurs)}, reverse=True)
    tailles = {}
    for q in qualites or ([0] if hauteurs else []):
        tailles[str(q)] = _taille(choisir(formats, 'video', q or 1080), i)
    son = True
    try:
        tailles['son'] = _taille(choisir(formats, 'son'), i)
    except Souci:
        son = False
    if not hauteurs and not son:
        raise Souci('Aucune vidéo ni aucun son lisible par l’iPhone dans cette publication.')
    titre = re.sub(r'\s+', ' ', str(i.get('title') or '')).strip()
    return {
        'lien': lien, 'site': plateforme(lien), 'source': f"{i.get('extractor_key')}:{i.get('id')}",
        'titre': titre[:200] or 'Sans titre', 'auteur': str(i.get('uploader') or i.get('channel') or i.get('artist') or '')[:100],
        'duree': i.get('duration'), 'miniature': _miniature(i),
        'video': bool(hauteurs), 'son': son, 'qualites': qualites, 'tailles': {k: v for k, v in tailles.items() if v},
    }


def _miniature(i):
    """Une image que l'iPhone affiche, assez grande pour l'aperçu sans être énorme."""
    images = [t for t in i.get('thumbnails') or [] if str(t.get('url', '')).startswith('https://')]
    jpeg = [t for t in images if re.search(r'\.(jpe?g|png)(\?|$)', t['url'])] or images
    moyennes = [t for t in jpeg if 300 <= (t.get('width') or 0) <= 1300]
    if moyennes:
        return max(moyennes, key=lambda t: t['width'])['url']
    adresse = i.get('thumbnail') or (jpeg[-1]['url'] if jpeg else None)
    return adresse if str(adresse).startswith('https://') else None


def _taille(formats, infos):
    total = 0
    for f in formats:
        t = f.get('filesize') or f.get('filesize_approx') or (f.get('tbr') or 0) * 125 * (infos.get('duration') or 0)
        if not t:
            return None
        total += t
    return int(total)


def telecharger(travail, lien, genre, hauteur, dossier):
    """Télécharge dans `dossier`. Renvoie les fichiers à réunir par l'app."""
    dernier = None
    for essai in range(2):
        infos = _infos_de(lien, neuf=essai > 0)
        choix = choisir(infos.get('formats') or [], genre, hauteur or 1080)
        try:
            return {'fichiers': _recuperer(travail, infos, choix, dossier)}
        except Exception as e:
            # adresse expirée : on redemande la page une fois
            if essai or not re.search(r'\b(400|403|404|410)\b', str(e)):
                raise
            dernier = e
    raise dernier


def _recuperer(travail, infos, choix, dossier):
    import yt_dlp
    from yt_dlp.utils import DownloadCancelled
    os.makedirs(dossier, exist_ok=True)
    poids = [_taille([f], infos) or 1 for f in choix]
    noms = {str(f['format_id']): n for n, f in enumerate(choix)}
    dernier = [0.0]

    def suivre(d):
        n = noms.get(str((d.get('info_dict') or {}).get('format_id')), 0)
        total = d.get('total_bytes') or d.get('total_bytes_estimate')
        part = 1 if d['status'] == 'finished' else (d.get('downloaded_bytes') or 0) / total if total else None
        if d['status'] == 'downloading' and time.monotonic() - dernier[0] < 0.2:
            return
        dernier[0] = time.monotonic()
        avance = None if part is None else min(1, (sum(poids[:n]) + poids[n] * part) / sum(poids))
        if _evenement and _evenement(travail.encode(), json.dumps({
                'avance': avance, 'vitesse': d.get('speed'), 'reste': d.get('eta') if n == len(choix) - 1 else None}).encode()):
            raise DownloadCancelled('annulé')

    options = _options(
        format=','.join(str(f['format_id']) for f in choix), progress_hooks=[suivre], overwrites=True,
        outtmpl={'default': os.path.join(dossier.replace('%', '%%'), '%(format_id)s.%(ext)s')}, restrictfilenames=True)
    with yt_dlp.YoutubeDL(options) as y:
        resultat = y.process_ie_result(json.loads(json.dumps(y.sanitize_info(infos))), download=True)
    faits = []
    for d in resultat.get('requested_downloads') or []:
        chemin = d.get('filepath')
        if chemin and os.path.getsize(chemin):
            n = noms.get(str(d.get('format_id')), 0)
            faits.append((n, _verifier(chemin)))
    if len(faits) != len(choix):
        raise Souci('Le fichier reçu est incomplet. Réessaie.')
    return [chemin for _, chemin in sorted(faits)]


def _verifier(chemin):
    """Refuse ce que l'iPhone ne sait pas ouvrir et corrige l'extension d'après le contenu."""
    with open(chemin, 'rb') as f:
        debut = f.read(16)
    if debut[4:8] in (b'ftyp', b'styp', b'moov', b'moof'):
        vraie = '.m4a' if chemin.endswith('.m4a') else '.mov' if debut[8:12] == b'qt  ' else '.mp4'
    elif debut[:3] == b'ID3' or (debut[0] == 0xFF and debut[1] & 0xE6 == 0xE2):
        vraie = '.mp3'
    elif debut[0] == 0xFF and debut[1] & 0xF6 == 0xF0:
        vraie = '.aac'
    else:
        raise Souci('Ce site fournit un format vidéo que l’iPhone ne sait pas enregistrer.')
    bon = os.path.splitext(chemin)[0] + vraie
    if bon != chemin:
        os.replace(chemin, bon)
    return bon


# ---------- mise à jour du moteur ----------

def mettre_a_jour(dossier):
    """Prépare la dernière version officielle de yt-dlp, utilisée au prochain lancement."""
    import yt_dlp.version
    paquet = _pypi('yt-dlp')
    version = paquet['info']['version']
    cle = lambda v: tuple(int(n) for n in re.findall(r'\d+', v))
    if cle(version) <= cle(yt_dlp.version.__version__) or os.path.isdir(os.path.join(dossier, version)):
        return {'version': version, 'nouvelle': False}
    aides = [m[1] for d in paquet['info'].get('requires_dist') or [] if (m := re.match(r'yt-dlp-ejs==([\w.]+)', d))]
    provisoire = os.path.join(dossier, '.provisoire')
    shutil.rmtree(provisoire, ignore_errors=True)
    os.makedirs(provisoire)
    try:
        _deballer(paquet, provisoire)
        if aides:
            _deballer(_pypi('yt-dlp-ejs', aides[0]), provisoire)
        if not os.path.isfile(os.path.join(provisoire, 'yt_dlp', 'version.py')):
            raise Souci('La mise à jour reçue est incomplète.')
        # compilé d'avance, pour que l'app s'ouvre aussi vite qu'avec le moteur d'origine
        import compileall
        import py_compile
        compileall.compile_dir(provisoire, quiet=2, workers=1, invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)
        os.replace(provisoire, os.path.join(dossier, version))
    finally:
        shutil.rmtree(provisoire, ignore_errors=True)
    return {'version': version, 'nouvelle': True}


def _ouvrir(adresse):
    import certifi
    return urllib.request.urlopen(adresse, timeout=30, context=ssl.create_default_context(cafile=certifi.where()))


def _pypi(nom, version=None):
    with _ouvrir(f'https://pypi.org/pypi/{nom}/{version + "/" if version else ""}json') as r:
        return json.load(r)


def _deballer(paquet, dossier):
    roue = next((u for u in paquet['urls'] if u['filename'].endswith('-none-any.whl')), None)
    if not roue or not roue['url'].startswith('https://files.pythonhosted.org/'):
        raise Souci('La mise à jour n’est pas disponible.')
    archive = os.path.join(dossier, 'paquet.whl')
    empreinte = hashlib.sha256()
    with _ouvrir(roue['url']) as r, open(archive, 'wb') as f:
        while bloc := r.read(1 << 18):
            empreinte.update(bloc)
            f.write(bloc)
    if empreinte.hexdigest() != roue['digests']['sha256']:
        raise Souci('La mise à jour reçue est abîmée. Réessaie.')
    with zipfile.ZipFile(archive) as z:
        z.extractall(dossier)
    os.remove(archive)


FONCTIONS = {f.__name__: f for f in (brancher, analyser, telecharger, mettre_a_jour)}


def appeler(fonction, arguments):
    try:
        return json.dumps({'ok': FONCTIONS[fonction](**json.loads(arguments))})
    except Souci as e:
        return json.dumps({'erreur': str(e)})
    except BaseException as e:
        if type(e).__name__ == 'DownloadCancelled':
            return json.dumps({'erreur': 'Annulé', 'annule': True})
        return json.dumps({'erreur': expliquer(e), 'detail': f'{type(e).__name__}: {e}'[:600]})
