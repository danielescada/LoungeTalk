// SPDX-License-Identifier: AGPL-3.0-only
// The device callback only moves PCM through single-producer/single-consumer
// rings. It never calls Dart, allocates, locks or touches the network.
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MA_NO_GENERATION
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"
#include "opus.h"

#ifdef _WIN32
#define API __declspec(dllexport)
#else
#define API __attribute__((visibility("default")))
#endif

enum { RATE = 24000, FRAME = RATE / 50, BUFFER = FRAME * 6 };

typedef struct {
    ma_context context;
    ma_device_info *inputs, *outputs;
    ma_uint32 n_in, n_out;
} Devices;

typedef struct {
    ma_device device;
    ma_pcm_rb ring;
    int input;
} Stream;

API Devices *lt_devices(int simulated) {
    Devices *d = calloc(1, sizeof *d);
    ma_backend backend = ma_backend_null;
    ma_context_config config = ma_context_config_init();
    config.coreaudio.sessionCategory = ma_ios_session_category_play_and_record;
    config.coreaudio.sessionCategoryOptions = ma_ios_session_category_option_allow_bluetooth |
        ma_ios_session_category_option_default_to_speaker;
    if (!d) return NULL;
    if (ma_context_init(simulated ? &backend : NULL, simulated, &config, &d->context)
        != MA_SUCCESS) { free(d); return NULL; }
    if (!simulated && d->context.backend == ma_backend_null) {
        ma_context_uninit(&d->context);
        free(d);
        return NULL;
    }
    ma_context_get_devices(&d->context, &d->outputs, &d->n_out, &d->inputs, &d->n_in);
    return d;
}

API void lt_devices_free(Devices *d) {
    ma_context_uninit(&d->context);
    free(d);
}

static ma_device_info *lookup(Devices *d, int input, int i) {
    ma_uint32 count = input ? d->n_in : d->n_out;
    if (i < 0 || (ma_uint32)i >= count) return NULL;
    return &(input ? d->inputs : d->outputs)[i];
}

API const char *lt_name(Devices *d, int input, int index) {
    ma_device_info *info = lookup(d, input, index);
    return info ? info->name : NULL;
}

static void move_pcm(ma_pcm_rb *ring, int write, float *pcm, ma_uint32 frames) {
    while (frames) {
        void *region;
        ma_uint32 n = frames;
        if (write) ma_pcm_rb_acquire_write(ring, &n, &region);
        else ma_pcm_rb_acquire_read(ring, &n, &region);
        if (!n) {
            if (!write) memset(pcm, 0, frames * sizeof *pcm);
            return;
        }
        if (write) {
            memcpy(region, pcm, n * sizeof *pcm);
            ma_pcm_rb_commit_write(ring, n);
        } else {
            memcpy(pcm, region, n * sizeof *pcm);
            ma_pcm_rb_commit_read(ring, n);
        }
        pcm += n;
        frames -= n;
    }
}

static void pump(ma_device *device, void *out, const void *in, ma_uint32 frames) {
    Stream *s = device->pUserData;
    move_pcm(&s->ring, s->input, s->input ? (float *)in : (float *)out, frames);
}

API Stream *lt_open(Devices *d, int input, int index) {
    ma_device_info *info = lookup(d, input, index);
    if (!info && index != -1) return NULL;
    Stream *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    s->input = input;
    ma_device_config cfg = ma_device_config_init(input ? ma_device_type_capture : ma_device_type_playback);
    cfg.sampleRate = RATE;
    cfg.periodSizeInMilliseconds = 10;
    cfg.capture.channels = cfg.playback.channels = 1;
    cfg.capture.format = cfg.playback.format = ma_format_f32;
    if (input) cfg.capture.pDeviceID = info ? &info->id : NULL;
    else cfg.playback.pDeviceID = info ? &info->id : NULL;
    cfg.pUserData = s;
    cfg.dataCallback = pump;
    if (ma_pcm_rb_init(ma_format_f32, 1, BUFFER, NULL, NULL, &s->ring) != MA_SUCCESS) goto fail;
    if (ma_device_init(&d->context, &cfg, &s->device) != MA_SUCCESS) goto free_ring;
    if (ma_device_start(&s->device) == MA_SUCCESS) return s;
    ma_device_uninit(&s->device);
free_ring:
    ma_pcm_rb_uninit(&s->ring);
fail:
    free(s);
    return NULL;
}

API void lt_close(Stream *s) {
    ma_device_uninit(&s->device);
    ma_pcm_rb_uninit(&s->ring);
    free(s);
}

API int lt_read(Stream *s, float *frame) {
    ma_uint32 available = ma_pcm_rb_available_read(&s->ring);
    if (available < FRAME) return 0;
    // After a stall discard stale samples instead of extending latency.
    if (available > FRAME * 3) ma_pcm_rb_seek_read(&s->ring, available - FRAME);
    move_pcm(&s->ring, 0, frame, FRAME);
    return 1;
}

// Consumer only. Discard samples captured while nobody could hear us.
API void lt_discard_input(Stream *s) {
    if (s->input) {
        ma_uint32 n = ma_pcm_rb_available_read(&s->ring);
        if (n) ma_pcm_rb_seek_read(&s->ring, n);
    }
}

API int lt_queued(Stream *s) { return ma_pcm_rb_available_read(&s->ring); }
API void lt_write(Stream *s, float *frame) { move_pcm(&s->ring, 1, frame, FRAME); }

typedef struct {
    OpusEncoder *opus;
    unsigned int quiet;
} Encoder;

API Encoder *lt_encoder(int bitrate) {
    int error;
    OpusEncoder *e = opus_encoder_create(RATE, 1, OPUS_APPLICATION_VOIP, &error);
    if (!e) return NULL;
    opus_encoder_ctl(e, OPUS_SET_BITRATE(bitrate));
    opus_encoder_ctl(e, OPUS_SET_COMPLEXITY(5));
    opus_encoder_ctl(e, OPUS_SET_SIGNAL(OPUS_SIGNAL_VOICE));
    opus_encoder_ctl(e, OPUS_SET_DTX(1));
    Encoder *encoder = calloc(1, sizeof *encoder);
    if (!encoder) { opus_encoder_destroy(e); return NULL; }
    encoder->opus = e;
    return encoder;
}

API void lt_encoder_free(Encoder *e) {
    opus_encoder_destroy(e->opus);
    free(e);
}

API void lt_bitrate(Encoder *e, int bitrate) {
    opus_encoder_ctl(e->opus, OPUS_SET_BITRATE(bitrate));
}

API int lt_encode(Encoder *e, float *frame, unsigned char *data) {
    // Preserve a 160 ms tail and let Opus handle ordinary background noise.
    // Only bypass the codec when every sample is below about -78 dBFS.
    unsigned int i;
    for (i = 0; i < FRAME; i++) {
        if (frame[i] > 0.000125f || frame[i] < -0.000125f) break;
    }
    if (i == FRAME) {
        if (e->quiet >= 8) {
            if (e->quiet == 8) {
                opus_encoder_ctl(e->opus, OPUS_RESET_STATE);
                e->quiet++;
            }
            return 0;
        }
        e->quiet++;
    } else {
        e->quiet = 0;
    }
    return opus_encode_float(e->opus, frame, FRAME, data, 256);
}

API OpusDecoder *lt_decoder(void) {
    int error;
    return opus_decoder_create(RATE, 1, &error);
}
API void lt_decoder_free(OpusDecoder *d) { opus_decoder_destroy(d); }
API int lt_decode(OpusDecoder *d, unsigned char *data, int size, float *out) {
    if (size < 0 || size > 256) return -1;
    if (size && opus_packet_get_nb_samples(data, size, RATE) != FRAME) return -1;
    return opus_decode_float(d, size ? data : NULL, size, out, FRAME, 0);
}
