"""Tests sans internet : python -m unittest discover iphone/tests"""
import json
import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'Moteur'))
import horizon_moteur as m


def f(id, v='none', a='none', h=None, w=None, p='https', **k):
    return {'format_id': id, 'url': 'https://x', 'vcodec': v, 'acodec': a, 'height': h, 'width': w, 'protocol': p, 'ext': 'mp4', **k}


YT = [f('140', a='mp4a.40.2', abr=128, language_preference=10, ext='m4a'), f('140-en', a='mp4a.40.2', abr=128, language_preference=-1, ext='m4a'),
      f('251', a='opus', abr=160, ext='webm'), f('18', 'avc1.42', 'mp4a.40.2', 360, 640), f('136', 'avc1.4d', h=720, w=1280),
      f('312', 'avc1.64', h=1080, w=1920, p='m3u8_native', tbr=7000), f('299', 'avc1.64', h=1080, w=1920, fps=60, tbr=3500),
      f('399', 'av01', h=1080, w=1920), f('313', 'vp9', h=2160, w=3840)]
ids = lambda fs: [x['format_id'] for x in fs]


class Moteur(unittest.TestCase):
    def test_liens(self):
        self.assertEqual(m.extraire_lien('Regarde ! https://youtu.be/abc?si=X&t=3).'), 'https://youtu.be/abc?t=3')
        self.assertEqual(m.extraire_lien('HTTPS://WWW.Instagram.com/reel/A1/?igsh=zz'), 'https://www.instagram.com/reel/A1/')
        for non in ('', None, 'bonjour', 'http://127.0.0.1/a', 'http://[::1]/', 'http://box.local/', 'https://a:b@x.com/', 'https://x.com:99/', 'http://[a', 'file:///etc'):
            self.assertIsNone(m.extraire_lien(non), non)
        self.assertEqual(m.plateforme('https://vm.tiktok.com/x'), 'TikTok')
        self.assertEqual(m.plateforme('https://faux-tiktok.com/x'), 'faux-tiktok.com')

    def test_choix_video(self):
        self.assertEqual(ids(m.choisir(YT, 'video', 1080)), ['299', '140'])
        self.assertEqual(ids(m.choisir(YT, 'video', 720)), ['136', '140'])
        self.assertEqual(ids(m.choisir(YT, 'video', 480)), ['18'])
        self.assertEqual(ids(m.choisir(YT, 'son')), ['140'])

    def test_choix_vertical_et_filigrane(self):
        tt = [f('download', 'h264', 'aac', preference=-2), f('h264', 'h264', 'aac', 1024, 576, tbr=800), f('h265', 'h265', 'aac', 1920, 1080)]
        self.assertEqual(ids(m.choisir(tt, 'video', 1080)), ['h265'])
        self.assertEqual(ids(m.choisir(tt, 'video', 720)), ['h264'])

    def test_choix_codec_inconnu(self):
        insta = [f('0', None, None, resolution=None), f('dash-v', 'avc1', h=1280, w=720), f('dash-a', a='mp4a.40.5', ext='m4a')]
        self.assertEqual(ids(m.choisir(insta, 'video', 1080)), ['dash-v', 'dash-a'])
        self.assertEqual(ids(m.choisir(insta[:1], 'video', 1080)), ['0'])
        self.assertEqual(ids(m.choisir(insta[:1], 'son')), ['0'])

    def test_prefere_le_son(self):
        muette = [f('hd', 'avc1', h=1280, w=720), f('0', None, None)]
        self.assertEqual(ids(m.choisir(muette, 'video', 1080)), ['0'])
        self.assertEqual(ids(m.choisir(muette[:1], 'video', 1080)), ['hd'])
        drc = [f('140-drc', a='mp4a', abr=130, quality=2.5), f('140', a='mp4a', abr=129, quality=3)]
        self.assertEqual(ids(m.choisir(drc, 'son')), ['140'])

    def test_refuse_l_illisible(self):
        with self.assertRaises(m.Souci):
            m.choisir([f('v', 'vp9', h=720), f('d', 'avc1', h=720, has_drm=True)], 'video')
        with self.assertRaises(m.Souci):
            m.choisir([f('v', 'avc1', h=720)], 'son')

    def test_contenu_du_fichier(self):
        with tempfile.TemporaryDirectory() as d:
            def fichier(nom, debut):
                c = os.path.join(d, nom)
                pathlib.Path(c).write_bytes(debut + b'\0' * 32)
                return c
            self.assertTrue(m._verifier(fichier('a.mp4', b'\0\0\0\x20ftypisom')).endswith('a.mp4'))
            self.assertTrue(m._verifier(fichier('b.m4a', b'\0\0\0\x20ftypM4A ')).endswith('b.m4a'))
            self.assertTrue(m._verifier(fichier('c.mp4', b'\xff\xf1\x50\x80')).endswith('c.aac'))
            self.assertTrue(m._verifier(fichier('d.m4a', b'ID3\x04')).endswith('d.mp3'))
            with self.assertRaises(m.Souci):
                m._verifier(fichier('e.mp4', b'\x47\x40\x00\x10'))

    def test_messages(self):
        for brut, attendu in [('Private video. Sign in', 'privé'), ('HTTP Error 429', 'limite'), ('Unsupported URL', 'pris en charge'),
                              ('This video is unavailable', 'disponible'), ('[Errno 28] No space left on device', 'place'), ('bizarre', 'réglages')]:
            self.assertIn(attendu, m.expliquer(brut))
        self.assertNotIn('connexion, ou', m.expliquer('language page error'))

    def test_appel_ne_leve_jamais(self):
        self.assertIn('https://', json.loads(m.appeler('analyser', '{"texte": "rien"}'))['erreur'])
        self.assertIn('erreur', json.loads(m.appeler('inconnue', '{}')))
        self.assertIn('erreur', json.loads(m.appeler('analyser', 'pas du json')))


if __name__ == '__main__':
    unittest.main()
