#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "bz_airplay.h"
#include "raop.h"
#include "dnssd.h"
#include "logger.h"

static raop_t *g_raop; static dnssd_t *g_dnssd;
static void *g_ctx; static bz_video_cb g_v; static bz_audio_cb g_a; static bz_event_cb g_e;
static int g_conns;

static void ev(int e, int a, int b, const char *t) { if (g_e) g_e(g_ctx, e, a, b, t); }

static void c_video(void *cls, raop_ntp_t *ntp, video_decode_struct *d) {
    if (g_v && d->data && d->data_len > 0 && !d->is_h265) g_v(g_ctx, d->data, d->data_len, d->ntp_time_remote);
}
static void c_audio(void *cls, raop_ntp_t *ntp, audio_decode_struct *d) {
    if (g_a && d->data && d->data_len > 0) g_a(g_ctx, d->data, d->data_len, d->ct);
}
static void c_noop(void *cls) {}
static void c_conn_init(void *cls) { g_conns++; }
static void c_conn_destroy(void *cls) { if (--g_conns <= 0) { g_conns = 0; ev(3, 0, 0, ""); } }
static void c_conn_reset(void *cls, int r) { ev(3, r, 0, "reset"); }
static void c_video_reset(void *cls, reset_type_t t) { }
static int  c_size(void *cls, video_codec_t c, unsigned short ws, unsigned short hs,
                   unsigned short xo, unsigned short yo, unsigned short w, unsigned short h) {
    ev(4, w, h, c == VIDEO_CODEC_H265 ? "h265" : "h264"); return 0;
}
static double c_get_vol(void *cls) { return 0.0; }
static void c_set_vol(void *cls, float v) { ev(5, (int)(v * 100), 0, ""); }
static void c_buf(void *cls, const void *b, int l) {}
static void c_stopcover(void *cls) {}
static void c_progress(void *cls, uint32_t *s, uint32_t *c, uint32_t *e) {}
static void c_format(void *cls, unsigned char *ct, unsigned short *spf, bool *scr, bool *media, uint64_t *fmt) {}
static void c_running(void *cls, bool r) { ev(r ? 2 : 3, 0, 0, ""); }
static void c_client(void *cls, char *id, char *model, char *name, bool *admit) {
    char t[512]; snprintf(t, sizeof t, "%s|%s", name ? name : "iPhone", model ? model : "");
    *admit = true; ev(1, 0, 0, t);
}
static void c_pin(void *cls, char *pin) { ev(6, 0, 0, pin); }
static void c_register(void *cls, const char *id, const char *pk, const char *name) {}
static bool c_check_register(void *cls, const char *pk) { return true; }
static const char *c_passwd(void *cls, int *len) { *len = 0; return NULL; }
static void c_dacp(void *cls, const char *a, const char *b) {}
static void c_play(void *cls, const char *l, const float p) {}
static void c_f(void *cls, const float p) {}
static void c_info(void *cls, playback_info_t *p) {}
static float c_remove(void *cls) { return 0; }
static void c_profile(void *cls, const char **p) { *p = NULL; }
static void c_log(void *cls, int level, const char *msg) { ev(9, level, 0, msg); }

int bz_airplay_start(const char *name, const char *mac, const char *keyfile, int width, int height, int fps,
                     void *ctx, bz_video_cb v, bz_audio_cb au, bz_event_cb e) {
    g_ctx = ctx; g_v = v; g_a = au; g_e = e;
    raop_callbacks_t cb; memset(&cb, 0, sizeof cb);
    cb.video_process = c_video; cb.audio_process = c_audio;
    cb.video_pause = c_noop; cb.video_resume = c_noop; cb.conn_feedback = c_noop;
    cb.conn_init = c_conn_init; cb.conn_destroy = c_conn_destroy; cb.conn_reset = c_conn_reset;
    cb.video_reset = c_video_reset; cb.video_set_codec_and_size = c_size;
    cb.audio_flush = c_noop; cb.video_flush = c_noop;
    cb.audio_set_client_volume = c_get_vol; cb.audio_set_volume = c_set_vol;
    cb.audio_set_metadata = c_buf; cb.audio_set_coverart = c_buf; cb.audio_stop_coverart_rendering = c_stopcover;
    cb.audio_remote_control_id = c_dacp; cb.audio_set_progress = c_progress; cb.audio_get_format = c_format;
    cb.mirror_video_running = c_running; cb.report_client_request = c_client; cb.display_pin = c_pin;
    cb.register_client = c_register; cb.check_register = c_check_register; cb.passwd = c_passwd;
    cb.export_dacp = c_dacp; cb.on_video_play = c_play; cb.on_video_scrub = c_f; cb.on_video_rate = c_f;
    cb.on_video_stop = c_noop; cb.on_video_acquire_playback_info = c_info; cb.on_video_playlist_remove = c_remove;
    cb.get_custom_profile = c_profile;

    /* hw address bytes from "aa:bb:cc:dd:ee:ff" */
    char hw[6]; unsigned int x[6];
    if (sscanf(mac, "%x:%x:%x:%x:%x:%x", &x[0],&x[1],&x[2],&x[3],&x[4],&x[5]) != 6) return -10;
    for (int i = 0; i < 6; i++) hw[i] = (char)x[i];

    int err = 0;
    g_dnssd = dnssd_init(name, (int)strlen(name), hw, 6, 0, &err);
    if (err || !g_dnssd) return -1;
    dnssd_set_airplay_features(g_dnssd, 0, 0);
    dnssd_set_airplay_features(g_dnssd, 4, 0);
    dnssd_set_airplay_features(g_dnssd, 42, 0);
    dnssd_set_airplay_features(g_dnssd, 27, 0);

    g_raop = raop_init(&cb);
    if (!g_raop) return -2;
    raop_set_log_callback(g_raop, c_log, NULL);
    raop_set_log_level(g_raop, LOGGER_INFO);
    if (raop_init2(g_raop, 1, mac, keyfile)) return -3;
    raop_set_plist(g_raop, "width", width);
    raop_set_plist(g_raop, "height", height);
    raop_set_plist(g_raop, "refreshRate", 60);
    raop_set_plist(g_raop, "maxFPS", fps);
    unsigned short tcp[2] = {0, 0}, udp[3] = {0, 0, 0};
    raop_set_tcp_ports(g_raop, tcp); raop_set_udp_ports(g_raop, udp);
    unsigned short port = raop_get_port(g_raop);
    if (raop_start_httpd(g_raop, &port) < 0) return -4;
    raop_set_port(g_raop, port);
    raop_set_dnssd(g_raop, g_dnssd);
    if (dnssd_register_raop(g_dnssd, port)) return -5;
    if (dnssd_register_airplay(g_dnssd, port)) return -6;
    char t[64]; snprintf(t, sizeof t, "AirPlay receiver listening on port %u", port); ev(9, 6, 0, t);
    return 0;
}

void bz_airplay_stop(void) {
    if (g_dnssd) { dnssd_unregister_raop(g_dnssd); dnssd_unregister_airplay(g_dnssd); }
    if (g_raop) { raop_destroy(g_raop); g_raop = NULL; }
    if (g_dnssd) { dnssd_destroy(g_dnssd); g_dnssd = NULL; }
}
