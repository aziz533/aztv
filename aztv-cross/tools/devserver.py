#!/usr/bin/env python3
"""Local test server for the AZ TV web UI.

Serves ../web on http://localhost:8765, relays cross-site requests through /proxy (packaged TV apps
don't need this), and fakes an Xtream Codes panel under /mock so every screen can be tried without
a real subscription. Test account: server http://localhost:8765/mock  user test  pass test
"""
import http.server, json, os, shutil, socketserver, subprocess, urllib.parse, urllib.request

# Endless fake live channels (a moving counter + a tone) for long playback tests. Needs ffmpeg
# (on PATH, or AZTV_FFMPEG=/path/to/ffmpeg); without it live channels fall back to the short sample clip.
FFMPEG = os.environ.get('AZTV_FFMPEG') or shutil.which('ffmpeg')

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'web')
SAMPLE = '/sample.mp4'  # tools/sample.mp4, any short local clip

LIVE_CATS = [{'category_id': str(i), 'category_name': n} for i, n in enumerate(['رياضة', 'أخبار', 'أفلام', 'أطفال', 'وثائقي'], 1)]
# AZTV_MOCK_LIVE=30000 fakes a big provider (real subscriptions list tens of thousands of channels).
PER_CAT = max(14, int(os.environ.get('AZTV_MOCK_LIVE', '70')) // len(LIVE_CATS))
LIVE = [{'num': i, 'stream_id': 1000 + i, 'name': f'{c["category_name"]} {i}', 'stream_icon': '', 'category_id': c['category_id']}
        for i, c in enumerate([c for c in LIVE_CATS for _ in range(PER_CAT)], 1)]
VOD_CATS = [{'category_id': str(i), 'category_name': n} for i, n in enumerate(['أفلام عربية', 'أفلام أجنبية', 'كرتون'], 1)]
VOD = [{'stream_id': 2000 + i, 'name': f'فيلم تجريبي {i}', 'stream_icon': '', 'rating': str(5 + i % 5), 'year': str(2010 + i % 15),
        'container_extension': 'mp4', 'category_id': str(1 + i % 3), 'added': str(1700000000 + i)} for i in range(1, 70)]
SER = [{'series_id': 3000 + i, 'name': f'مسلسل تجريبي {i}', 'cover': '', 'rating': '7.5', 'year': '2024', 'category_id': str(1 + i % 3)} for i in range(1, 30)]


def mock(path, q):
    if path.startswith('/mock/player_api.php'):
        if q.get('username') != 'test' or q.get('password') != 'test':
            return {'user_info': {'auth': 0}}
        a = q.get('action')
        cat = q.get('category_id')
        if not a:
            return {'user_info': {'auth': 1, 'status': 'Active', 'exp_date': '1924992000', 'max_connections': '1'}, 'server_info': {}}
        if a == 'get_live_categories': return LIVE_CATS
        if a == 'get_short_epg':
            # Now/Next for one stream: two fake programmes spanning the current
            # half-hour, so the EPG screen and live-hero enrichment render.
            import datetime
            now = datetime.datetime.now().replace(minute=0, second=0, microsecond=0)
            fmt = '%Y-%m-%d %H:%M:%S'
            return {'epg_listings': [
                {'id': '1', 'title': 'برنامج تجريبي: الآن', 'start': now.strftime(fmt), 'end': (now + datetime.timedelta(minutes=30)).strftime(fmt),
                 'description': 'وصف البرنامج الحالي — يظهر في البحث عن كلمة "تجريبي".'},
                {'id': '2', 'title': 'برنامج تجريبي: التالي', 'start': (now + datetime.timedelta(minutes=30)).strftime(fmt), 'end': (now + datetime.timedelta(minutes=60)).strftime(fmt),
                 'description': 'البرنامج التالي بعد نصف ساعة.'},
            ]}
        if a == 'get_live_streams': return LIVE
        if a == 'get_vod_categories': return VOD_CATS
        if a == 'get_series_categories': return VOD_CATS
        if a == 'get_vod_streams': return [v for v in VOD if not cat or v['category_id'] == cat]
        if a == 'get_series': return [s for s in SER if not cat or s['category_id'] == cat]
        if a == 'get_vod_info':
            return {'info': {'plot': 'قصة الفيلم التجريبي لاختبار الواجهة.', 'genre': 'دراما', 'duration': '01:35:00', 'director': 'مخرج', 'cast': 'ممثل ١، ممثل ٢'},
                    'movie_data': {'container_extension': 'mp4'}}
        if a == 'get_series_info':
            eps = {str(s): [{'id': str(9000 + s * 100 + e), 'episode_num': e, 'title': f'الحلقة {e}', 'container_extension': 'mp4', 'season': s,
                             'info': {'plot': 'وصف الحلقة.', 'duration': '00:45:00'}} for e in range(1, 9)] for s in (1, 2)}
            return {'info': {'plot': 'قصة المسلسل التجريبي.', 'genre': 'دراما'}, 'episodes': eps}
    return None


# Phase 6 — phone-as-controller relay (dev/test only). The TV publishes the
# current game question/options and polls for commands; the phone opens
# /controller.html?s=<code> and sends pick/arrows/OK/back. Sessions live in
# memory, expire after 15 minutes of inactivity, and hold no accounts or
# passwords — only the current question text and one-word commands.
import re, socket, time
RELAY = {}
RELAY_CODE = re.compile(r'^[A-Za-z0-9-]{4,16}$')
HOST = os.environ.get('AZTV_HOST', '127.0.0.1')


def relay_session(code):
    now = time.time()
    for k in [k for k, v in RELAY.items() if now - v['last'] > 900]:
        del RELAY[k]
    if len(RELAY) > 100:
        return None
    s = RELAY.get(code)
    if s is None:
        s = RELAY[code] = {'state': None, 'cmds': [], 'last': now}
    s['last'] = now
    return s


def relay_json(self, obj, code=200):
    body = json.dumps(obj, ensure_ascii=False).encode()
    self.send_response(code)
    self.send_header('Content-Type', 'application/json')
    self.send_header('Access-Control-Allow-Origin', '*')
    self.end_headers()
    self.wfile.write(body)


def lan_ip():
    try:
        sk = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sk.connect(('8.8.8.8', 80))
        ip = sk.getsockname()[0]
        sk.close()
        return ip
    except Exception:
        return '127.0.0.1'


class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def log_message(self, *a):
        pass

    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

    def _proxy(self, method):
        q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        url = q.get('u', [''])[0]
        u = urllib.parse.urlparse(url)
        if u.hostname in ('localhost', '127.0.0.1') and u.path.startswith('/mock/player_api.php'):
            data = mock(u.path, {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()})
            body = json.dumps(data if data is not None else [], ensure_ascii=False).encode()
            self.send_response(200); self.send_header('Content-Type', 'application/json'); self.end_headers(); self.wfile.write(body)
            return
        headers = {k[6:]: v for k, v in self.headers.items() if k.lower().startswith('x-fwd-')}
        headers.setdefault('User-Agent', 'VLC/3.0.24 LibVLC/3.0.24')
        body = None
        if method == 'POST':
            body = self.rfile.read(int(self.headers.get('Content-Length', 0) or 0))
        try:
            with urllib.request.urlopen(urllib.request.Request(url, data=body, headers=headers, method=method), timeout=60) as r:
                data = r.read(); code = r.status; ctype = r.headers.get('Content-Type', 'text/plain')
        except urllib.error.HTTPError as e:
            data = e.read(); code = e.code; ctype = 'text/plain'
        except Exception as e:
            data = str(e).encode(); code = 502; ctype = 'text/plain'
        self.send_response(code); self.send_header('Content-Type', ctype); self.end_headers(); self.wfile.write(data)

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.end_headers()

    def do_GET(self):
        if self.path.startswith('/aztv-lan'):
            return relay_json(self, {'host': lan_ip(), 'port': 8765})
        if self.path.startswith('/aztv-relay'):
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            code = q.get('s', [''])[0]
            if not RELAY_CODE.match(code):
                return relay_json(self, {'error': 'bad session code'}, 400)
            s = relay_session(code)
            if s is None:
                return relay_json(self, {'error': 'too many sessions'}, 503)
            # Phone polls state only; it must NOT consume the TV-bound command
            # queue (only the TV's POST op=state reads and clears it).
            return relay_json(self, {'state': s['state']})
        if self.path.startswith('/proxy'):
            return self._proxy('GET')
        if self.path in ('/sample.mp4', '/sample-video.mp4'):
            f = os.path.join(os.path.dirname(os.path.abspath(__file__)), self.path[1:])
            data = open(f, 'rb').read()
            self.send_response(200); self.send_header('Content-Type', 'video/mp4'); self.send_header('Content-Length', str(len(data))); self.end_headers(); self.wfile.write(data); return
        if self.path.startswith('/mock/player_api.php'):
            u = urllib.parse.urlparse(self.path)
            data = mock(u.path, {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()})
            body = json.dumps(data if data is not None else [], ensure_ascii=False).encode()
            self.send_response(200); self.send_header('Content-Type', 'application/json'); self.end_headers(); self.wfile.write(body); return
        if self.path.startswith('/mock/movie/') and self.path.split('?')[0].endswith('.ar.srt'):
            srt = '1\n00:00:00,000 --> 00:00:04,000\nهذه ترجمة عربية تجريبية\n\n2\n00:00:04,500 --> 00:00:09,000\nالسطر الثاني من <i>الترجمة</i>\n'
            data = srt.encode('cp1256')
            self.send_response(200); self.send_header('Content-Type', 'text/plain'); self.end_headers(); self.wfile.write(data); return
        if self.path.startswith('/mock/') and self.path.split('?')[0].endswith(('.srt', '.vtt', '.ass')):
            self.send_response(404); self.end_headers(); return
        if self.path.startswith('/mock/live/') and FFMPEG:
            return self._live()
        if self.path.startswith('/mock/') and ('/live/' in self.path or '/movie/' in self.path or '/series/' in self.path):
            self.send_response(302); self.send_header('Location', '/sample-video.mp4' if '/live/' in self.path else SAMPLE); self.end_headers(); return
        if self.path.startswith('/mock/xmltv.php') or self.path.startswith('/xmltv.php'):
            # Mock EPG file for every stream: 3 programmes from now, so the
            # xmltv fallback path is exercised (get_short_epg is tried first).
            import datetime
            now = datetime.datetime.now().replace(minute=0, second=0, microsecond=0)
            fmt = '%Y%m%d%H%M%S +0000'
            out = ['<?xml version="1.0" encoding="UTF-8"?>', '<tv>']
            # Programmes for the first three mock streams (stream_id 1001-1003),
            # so the xmltv fallback matches real channel ids.
            for cid in (1001, 1002, 1003):
                for n in range(3):
                    s = now + datetime.timedelta(minutes=30 * n)
                    e = s + datetime.timedelta(minutes=30)
                    out.append('<programme start="%s" stop="%s" channel="%d"><title>برنامج XMLTV %d</title><desc>وصف من ملف xmltv.php</desc></programme>' % (s.strftime(fmt), e.strftime(fmt), cid, n + 1))
            out.append('</tv>')
            self.send_response(200); self.send_header('Content-Type', 'application/xml'); self.end_headers(); self.wfile.write('\n'.join(out).encode('utf-8')); return
        if self.path.startswith('/jf/'):
            return self._jf()
        return super().do_GET()

    def _jf(self):
        """Minimal fake Jellyfin (Phase 4): login, resume, chapters and local
        trailers, so the hero trailer and real skip positions can be tried
        without a real server. Server: http://localhost:8765/jf  user test."""
        u = urllib.parse.urlparse(self.path)
        p = u.path

        def send(obj, code=200):
            body = json.dumps(obj, ensure_ascii=False).encode()
            self.send_response(code); self.send_header('Content-Type', 'application/json'); self.end_headers(); self.wfile.write(body)

        if p == '/jf/System/Info/Public':
            return send({'ServerName': 'Mock Jellyfin', 'Version': '10.9.0'})
        if p.startswith('/jf/Videos/') and p.endswith('/stream'):
            f = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'sample.mp4')
            data = open(f, 'rb').read()
            self.send_response(200); self.send_header('Content-Type', 'video/mp4'); self.send_header('Content-Length', str(len(data))); self.end_headers(); self.wfile.write(data); return
        if '/LocalTrailers' in p:
            return send({'Items': [{'Id': 'tr1', 'Name': 'Trailer', 'Type': 'Trailer', 'MediaType': 'Video'}], 'TotalRecordCount': 1})
        if p.endswith('/Items/Resume'):
            return send({'Items': [{'Id': 'jf1', 'Name': 'فيلم تجريبي', 'Type': 'Movie', 'RunTimeTicks': 54000000000,
                                    'Overview': 'فيلم تجريبي لاختبار التريلر والتخطي.',
                                    'UserData': {'PlaybackPositionTicks': 600000000, 'PlayedPercentage': 10}}], 'TotalRecordCount': 1})
        if p.endswith('/Items/jf1'):
            # Chapters: Intro 0:00–1:25, Main, Credits at 8:30 — the player must
            # jump to 1:25 (85 s) on Green, not to a fixed guess of its own.
            return send({'Id': 'jf1', 'Name': 'فيلم تجريبي', 'Type': 'Movie', 'RunTimeTicks': 54000000000,
                         'Overview': 'فيلم تجريبي لاختبار التريلر والتخطي.',
                         'Chapters': [{'Name': 'Intro', 'StartPositionTicks': 0},
                                      {'Name': 'Main', 'StartPositionTicks': 850000000},
                                      {'Name': 'Credits', 'StartPositionTicks': 5100000000}]})
        self.send_response(404); self.end_headers()

    def _live(self):
        sid = ''.join(ch for ch in self.path.split('/')[-1].split('.')[0] if ch.isdigit()) or '0'
        freq = 300 + (int(sid) % 20) * 40
        clip = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'test-clip.mp4')
        if os.path.exists(clip):
            # Every channel shows the same clip in step with the wall clock, each delayed by its own few seconds
            # (like one match on several channels) - for testing the two-channel automatic sync.
            import time
            delay = (int(sid) % 4) * 1.7
            pos = (time.time() - delay) % float(os.environ.get('AZTV_CLIP_LEN', '42'))
            src = ['-re', '-stream_loop', '-1', '-ss', f'{pos:.2f}', '-i', clip]
        else:
            src = ['-re', '-f', 'lavfi', '-i', 'testsrc=size=1280x720:rate=25']
        cmd = [FFMPEG, '-hide_banner', '-loglevel', 'error'] + src + [
               '-re', '-f', 'lavfi', '-i', f'sine=frequency={freq}:beep_factor=4',
               '-vf', ('drawbox=x=40:y=30:w=300:h=70:color=red@0.9:t=fill,' if int(sid) % 2 else 'drawbox=x=900:y=600:w=320:h=80:color=blue@0.9:t=fill,') + os.environ.get('AZTV_MOCK_SCALE', 'scale=1280:720'), '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-profile:v', 'main', '-preset', 'ultrafast', '-tune', 'zerolatency', '-g', '50', '-b:v', '2500k',
               '-map', '0:v'] + ([] if os.environ.get('AZTV_MOCK_NOAUDIO') else ['-map', '1:a', '-c:a', 'aac', '-b:a', '128k']) + ['-f', 'mpegts', 'pipe:1']
        self.send_response(200); self.send_header('Content-Type', 'video/mp2t'); self.end_headers()
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE)
        try:
            while True:
                chunk = p.stdout.read(65536)
                if not chunk: break
                self.wfile.write(chunk)
        except Exception:
            pass
        finally:
            p.kill(); p.wait()

    def do_POST(self):
        if self.path.startswith('/aztv-relay'):
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            code, op = q.get('s', [''])[0], q.get('op', [''])[0]
            if not RELAY_CODE.match(code):
                return relay_json(self, {'error': 'bad session code'}, 400)
            s = relay_session(code)
            if s is None:
                return relay_json(self, {'error': 'too many sessions'}, 503)
            try:
                data = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0) or 0)) or b'{}')
            except Exception:
                return relay_json(self, {'error': 'bad json'}, 400)
            if op == 'state':
                s['state'] = data.get('state')
                cmds, s['cmds'] = s['cmds'], []
                return relay_json(self, {'ok': True, 'cmds': cmds})
            if op == 'cmd':
                if isinstance(data.get('cmd'), dict) and len(s['cmds']) < 20:
                    s['cmds'].append(data['cmd'])
                return relay_json(self, {'ok': True})
            return relay_json(self, {'error': 'bad op'}, 400)
        if self.path.startswith('/proxy'):
            return self._proxy('POST')
        if self.path.startswith('/jf/Users/AuthenticateByName'):
            body = json.dumps({'User': {'Id': 'u1'}, 'AccessToken': 'mock-token'}, ensure_ascii=False).encode()
            self.send_response(200); self.send_header('Content-Type', 'application/json'); self.end_headers(); self.wfile.write(body); return
        self.send_response(404); self.end_headers()


class S(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == '__main__':
    print('AZ TV dev server on http://localhost:8765', flush=True)
    if HOST != '127.0.0.1':
        print('AZ TV dev server on LAN http://%s:8765 (phone: open that address)' % lan_ip(), flush=True)
    S((HOST, 8765), H).serve_forever()
