#ifndef BZ_AIRPLAY_H
#define BZ_AIRPLAY_H
#include <stdint.h>
typedef void (*bz_video_cb)(void *ctx, const uint8_t *data, int len, uint64_t pts);
typedef void (*bz_audio_cb)(void *ctx, const uint8_t *data, int len, int ct);
/* event: 1=client (text=name|model), 2=mirror started, 3=mirror stopped, 4=size (a=w,b=h), 5=volume (a=dB*100), 9=log */
typedef void (*bz_event_cb)(void *ctx, int event, int a, int b, const char *text);
int  bz_airplay_start(const char *name, const char *mac, const char *keyfile,
                      int width, int height, int fps,
                      void *ctx, bz_video_cb v, bz_audio_cb au, bz_event_cb ev);
void bz_airplay_stop(void);
#endif
