import ctypes
import os
import sys
import tempfile
import time
import zipfile


class Event(ctypes.Structure):
    _fields_ = [('id', ctypes.c_int), ('error', ctypes.c_int), ('user', ctypes.c_uint64), ('data', ctypes.c_void_p)]


class Log(ctypes.Structure):
    _fields_ = [('prefix', ctypes.c_char_p), ('level', ctypes.c_char_p), ('text', ctypes.c_char_p), ('n', ctypes.c_int)]


class EndFile(ctypes.Structure):
    _fields_ = [('reason', ctypes.c_int), ('error', ctypes.c_int)]


class Param(ctypes.Structure):
    _fields_ = [('type', ctypes.c_int), ('data', ctypes.c_void_p)]


class Fbo(ctypes.Structure):
    _fields_ = [('fbo', ctypes.c_int), ('w', ctypes.c_int), ('h', ctypes.c_int), ('format', ctypes.c_int)]


PROC = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_char_p)


class InitParams(ctypes.Structure):
    _fields_ = [('get', PROC), ('ctx', ctypes.c_void_p)]


def load(mpv_path):
    mpv = ctypes.CDLL(mpv_path)
    mpv.mpv_create.restype = ctypes.c_void_p
    mpv.mpv_wait_event.restype = ctypes.POINTER(Event)
    mpv.mpv_wait_event.argtypes = [ctypes.c_void_p, ctypes.c_double]
    mpv.mpv_get_property_string.restype = ctypes.c_void_p
    mpv.mpv_render_context_update.restype = ctypes.c_uint64
    for name in ['mpv_initialize', 'mpv_set_option_string', 'mpv_command', 'mpv_command_string', 'mpv_request_log_messages',
                 'mpv_get_property_string', 'mpv_render_context_create', 'mpv_render_context_update',
                 'mpv_render_context_render', 'mpv_render_context_report_swap', 'mpv_terminate_destroy', 'mpv_free',
                 'mpv_render_context_free']:
        getattr(mpv, name).argtypes = None
    return mpv


class Gles:
    def __init__(self, egl_path, gles_path, width, height):
        self.egl, self.gl = ctypes.CDLL(egl_path), ctypes.CDLL(gles_path)
        egl, gl = self.egl, self.gl
        for name in ['eglGetDisplay', 'eglCreatePbufferSurface', 'eglCreateContext', 'eglGetProcAddress']:
            getattr(egl, name).restype = ctypes.c_void_p
        gl.glGetString.restype = ctypes.c_char_p
        V, I = ctypes.c_void_p, ctypes.c_int
        display = V(egl.eglGetDisplay(V(0)))
        assert egl.eglInitialize(display, None, None), 'EGL does not start'
        egl.eglBindAPI(0x30A0)
        config, count = V(), I()
        attributes = (I * 13)(0x3040, 0x40, 0x3033, 1, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3038)
        egl.eglChooseConfig(display, attributes, ctypes.byref(config), 1, ctypes.byref(count))
        surface = V(egl.eglCreatePbufferSurface(display, config, (I * 5)(0x3057, 16, 0x3056, 16, 0x3038)))
        context = V(egl.eglCreateContext(display, config, V(0), (I * 3)(0x3098, 3, 0x3038)))
        assert context.value and egl.eglMakeCurrent(display, surface, surface, context), 'no OpenGL ES 3 context'
        print('GL', gl.glGetString(0x1F02).decode(), '|', gl.glGetString(0x1F01).decode())
        texture, self.fbo = ctypes.c_uint(), ctypes.c_uint()
        gl.glGenTextures(1, ctypes.byref(texture))
        gl.glBindTexture(0x0DE1, texture)
        gl.glTexImage2D(0x0DE1, 0, 0x8058, width, height, 0, 0x1908, 0x1401, None)
        gl.glGenFramebuffers(1, ctypes.byref(self.fbo))
        gl.glBindFramebuffer(0x8D40, self.fbo)
        gl.glFramebufferTexture2D(0x8D40, 0x8CE0, 0x0DE1, texture, 0)
        self.size = width, height
        self.proc = PROC(lambda _, name: egl.eglGetProcAddress(name))

    def pixels(self):
        width, height = self.size
        pixels = (ctypes.c_ubyte * (width * height * 4))()
        self.gl.glBindFramebuffer(0x8D40, self.fbo)
        self.gl.glReadPixels(0, 0, width, height, 0x1908, 0x1401, pixels)
        return bytes(pixels)


def play(mpv, media, options=(), commands=(), properties=(), seconds=6, gles=None):
    handle = ctypes.c_void_p(mpv.mpv_create())
    base = [('vo', 'libmpv' if gles else 'null'), ('ao', 'null'), ('ytdl', 'no'), ('config', 'no'), ('hwdec', 'no')]
    for key, value in base + list(options):
        assert mpv.mpv_set_option_string(handle, key.encode(), value.encode()) >= 0, f'option {key}={value}'
    mpv.mpv_request_log_messages(handle, b'v')
    assert mpv.mpv_initialize(handle) >= 0
    render = ctypes.c_void_p()
    if gles:
        init = InitParams(gles.proc, None)
        params = (Param * 3)(Param(1, ctypes.cast(ctypes.c_char_p(b'opengl'), ctypes.c_void_p)),
                             Param(2, ctypes.cast(ctypes.pointer(init), ctypes.c_void_p)), Param(0, None))
        assert mpv.mpv_render_context_create(ctypes.byref(render), handle, params) >= 0, 'no render context'
    mpv.mpv_command(handle, (ctypes.c_char_p * 3)(b'loadfile', media.encode(), None))
    result = {'frames': 0, 'log': [], 'end': None}
    pending, start = list(commands), time.time()
    while time.time() - start < seconds and result['end'] is None:
        event = mpv.mpv_wait_event(handle, 0.005).contents
        if event.id == 2:
            line = ctypes.cast(event.data, ctypes.POINTER(Log)).contents
            result['log'].append(f"[{line.prefix.decode()}] {line.level.decode()}: {line.text.decode(errors='replace').rstrip()}")
        if event.id == 7:
            end = ctypes.cast(event.data, ctypes.POINTER(EndFile)).contents
            result['end'] = (end.reason, end.error)
        while pending and time.time() - start >= pending[0][0]:
            command = pending.pop(0)[1]
            if command.startswith('?'):
                for name in command[1:].split(','):
                    value = mpv.mpv_get_property_string(handle, name.encode())
                    result[name] = ctypes.cast(value, ctypes.c_char_p).value.decode() if value else None
            else:
                assert mpv.mpv_command_string(handle, command.encode()) >= 0, command
        if gles and mpv.mpv_render_context_update(render) & 1:
            target, flip = Fbo(gles.fbo.value, gles.size[0], gles.size[1], 0), ctypes.c_int(0)
            params = (Param * 3)(Param(3, ctypes.cast(ctypes.pointer(target), ctypes.c_void_p)),
                                 Param(4, ctypes.cast(ctypes.pointer(flip), ctypes.c_void_p)), Param(0, None))
            mpv.mpv_render_context_render(render, params)
            gles.gl.glFlush()
            mpv.mpv_render_context_report_swap(render)
            result['frames'] += 1
    for name in properties:
        value = mpv.mpv_get_property_string(handle, name.encode())
        result[name] = ctypes.cast(value, ctypes.c_char_p).value.decode() if value else None
    if gles:
        result['pixels'] = gles.pixels()
        mpv.mpv_render_context_free(render)
    mpv.mpv_terminate_destroy(handle)
    result['errors'] = [line for line in result['log'] if '] error:' in line or '] fatal:' in line]
    return result


def main(mpv_path, egl_path, gles_path, media):
    mpv_path, egl_path, gles_path = (os.path.abspath(path) for path in (mpv_path, egl_path, gles_path))
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    work = tempfile.mkdtemp()
    zipfile.ZipFile(f'{root}/assets/mangayomi_mpv.zip').extractall(work)
    shaders, own_shader = f'{work}/shaders', f'{work}/artcnn.glsl'
    source = open(f'{root}/assets/video_shaders_glitch/ArtCNN_C4F16_v1.1.0.glsl', encoding='utf-8').read()
    assert '//!COMPONENTS 4' in source
    open(own_shader, 'w', encoding='utf-8').write('//!COMPONENTS 1'.join(source.rsplit('//!COMPONENTS 4', 1)))
    mpv = load(mpv_path)
    failed = []

    def check(name, ok, detail=''):
        print('PASS' if ok else 'FAIL', name, detail)
        if not ok:
            failed.append(name)

    first = play(mpv, f'{media}/h264.mkv', seconds=1, properties=['mpv-version', 'ffmpeg-version', 'tls-verify'])
    print('version', first['mpv-version'], '| ffmpeg', first['ffmpeg-version'], '| tls-verify default', first['tls-verify'])
    for name in ['h264.mkv', 'hevc10.mp4', 'av1.mkv', 'vp9.webm']:
        out = play(mpv, f'{media}/{name}', options=[('audio', 'no')], commands=[(0.6, '?video-format,video-params/pixelformat')])
        check(f'decode {name}', out['end'] == (0, 0) and not out['errors'],
              f"{out.get('video-format')} {out.get('video-params/pixelformat')} end={out['end']} {out['errors'][:2]}")
    out = play(mpv, f'{media}/h264.mkv', commands=[(0.6, '?audio-codec-name')])
    check('decode aac', out.get('audio-codec-name') == 'aac' and not out['errors'], str(out['errors'][:2]))
    for sid, text in [('1', 'SRT'), ('2', 'ASS')]:
        out = play(mpv, f'{media}/h264.mkv', options=[('sid', sid), ('start', '1'), ('pause', 'yes')], seconds=2,
                   commands=[(1.2, '?sub-text')])
        check(f'subtitle {text}', text in (out.get('sub-text') or ''), repr(out.get('sub-text')))
    script = f'{work}/smoke.lua'
    open(script, 'w').write("mp.register_script_message('smoke', function(v) mp.set_property('user-data/smoke', v) end)")
    out = play(mpv, f'{media}/h264.mkv', seconds=3, properties=['user-data/smoke'],
               commands=[(0.5, f'load-script "{script.replace(os.sep, "/")}"'), (1.5, 'script-message smoke 42')])
    check('lua script-message', out.get('user-data/smoke') == '"42"', repr(out.get('user-data/smoke')))

    gles = Gles(egl_path, gles_path, 1280, 720)
    plain = None
    chains = {
        'no shader': '',
        'Anime4K': os.pathsep.join(f'{shaders}/{name}' for name in ['Anime4K_Clamp_Highlights.glsl', 'Anime4K_Upscale_CNN_x2_M.glsl']),
        'FSR 1': f'{shaders}/FSR.glsl',
        'ArtCNN': own_shader,
    }
    for name, chain in chains.items():
        out = play(mpv, f'{media}/h264.mkv', seconds=3, gles=gles,
                   options=[('audio', 'no'), ('start', '1'), ('pause', 'yes'), ('glsl-shaders', chain)])
        bad = [line for line in out['log'] if 'shader' in line.lower() and any(f'] {level}:' in line for level in ('warn', 'error', 'fatal'))]
        mean = sum(out['pixels'][1::4]) * 4 / len(out['pixels'])
        plain = plain or out['pixels']
        check(f'render {name}', out['frames'] > 0 and 20 < mean < 235 and not bad and (not chain) == (out['pixels'] == plain),
              f"frames={out['frames']} mean={mean:.1f} {(bad + out['errors'])[:3]}")
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main(*sys.argv[1:5])
