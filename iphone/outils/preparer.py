"""Assemble ce que l'app embarque : Python pour iPhone, yt-dlp, ses aides et les certificats.

    python outils/preparer.py <Python.xcframework> <site-packages> [dossier de sortie]

À lancer avec la même version de Python (3.14) que celle embarquée. Le résultat va dans Ressources/.
"""
import compileall
import pathlib
import plistlib
import py_compile
import re
import shutil
import sys
import tarfile

racine = pathlib.Path(__file__).resolve().parent.parent
cadre, paquets = map(pathlib.Path, sys.argv[1:3])
sortie = pathlib.Path(sys.argv[3]).resolve() if len(sys.argv) > 3 else racine / 'Ressources'
VERSION = 'python3.14'
assert sys.version_info[:2] == (3, 14), 'Python 3.14 est nécessaire'
INUTILES = {'test', 'tests', 'idlelib', 'tkinter', 'turtledemo', 'ensurepip', 'lib2to3', 'venv', 'pydoc_data', '__pycache__',
            '__phello__', 'curses', 'wsgiref', 'sqlite3', '_pyrepl', 'site-packages', 'lib-dynload'}
MODULES_INUTILES = ('_test', 'xx', '_xxtest', '_ctypes_test', '_remote_debugging', '_sqlite3', '_dbm', '_codecs_', '_lsprof', '_interp')

for nom in ('python', 'Frameworks'):
    shutil.rmtree(sortie / nom, ignore_errors=True)
bib = sortie / 'python' / 'lib' / VERSION
exclure = lambda _, noms: [n for n in noms if n in INUTILES or n.startswith('config-') or n.endswith(('.pyc', '.dylib', '.a'))]
shutil.copytree(cadre / 'lib' / VERSION, bib, ignore=exclure)
propre = cadre / 'ios-arm64' / 'lib-arm64' / VERSION
shutil.copytree(propre, bib, ignore=exclure, dirs_exist_ok=True)

# iOS n'accepte de charger une bibliothèque que si elle est rangée dans son propre « framework »
modele = plistlib.loads((cadre / 'build' / 'iOS-dylib-Info-template.plist').read_bytes())
(bib / 'lib-dynload').mkdir()
modules = 0
for so in sorted((propre / 'lib-dynload').glob('*.so')):
    nom = so.name.split('.')[0]
    if nom.startswith(MODULES_INUTILES):
        continue
    dossier = sortie / 'Frameworks' / f'{nom}.framework'
    dossier.mkdir(parents=True)
    shutil.copy(so, dossier / nom)
    lien = f'python/lib/{VERSION}/lib-dynload/{so.stem}.fwork'
    (sortie / lien).write_text(f'Frameworks/{nom}.framework/{nom}\n', newline='\n')
    (dossier / f'{nom}.origin').write_text(lien + '\n', newline='\n')
    infos = {**modele, 'CFBundleExecutable': nom, 'CFBundlePackageType': 'FMWK', 'CFBundleName': nom,
             'CFBundleIdentifier': 'fr.horizon.python.' + nom.strip('_').replace('_', '-') + ('-c' if nom.startswith('_') else '')}
    (dossier / 'Info.plist').write_bytes(plistlib.dumps(infos))
    modules += 1
shutil.copytree(cadre / 'ios-arm64' / 'Python.framework', sortie / 'Frameworks' / 'Python.framework', ignore=shutil.ignore_patterns('Headers'))

for nom in ('yt_dlp', 'yt_dlp_ejs', 'certifi'):
    shutil.copytree(paquets / nom, sortie / 'python' / 'paquets' / nom, ignore=shutil.ignore_patterns('__pycache__', '__pyinstaller'))
(sortie / 'python' / 'app').mkdir()
shutil.copy(racine / 'Moteur' / 'horizon_moteur.py', sortie / 'python' / 'app')
version = re.search(r"__version__ = '([\d.]+)'", (paquets / 'yt_dlp' / 'version.py').read_text())[1]
(sortie / 'python' / 'version.txt').write_text(version + '\n', newline='\n')

# code compilé d'avance : l'app ne peut pas écrire dans son propre dossier, et s'ouvre ainsi plus vite
assert compileall.compile_dir(sortie / 'python', quiet=2, workers=1, stripdir=str(sortie), maxlevels=30,
                              invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH), 'compilation incomplète'
ids = [plistlib.loads(p.read_bytes())['CFBundleIdentifier'] for p in (sortie / 'Frameworks').glob('*/Info.plist')]
assert len(ids) == len(set(ids)), 'identifiants en double'
poids = sum(f.stat().st_size for f in sortie.rglob('*') if f.is_file()) / 1048576
archive = racine / 'Ressources.tar.gz'
with tarfile.open(archive, 'w:gz', compresslevel=6) as t:
    t.add(sortie, 'Ressources')
print(f'yt-dlp {version}, archive de {archive.stat().st_size / 1048576:.0f} Mo ; {modules} modules, {poids:.0f} Mo dans {sortie}')
