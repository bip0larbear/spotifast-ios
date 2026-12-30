// The sound from Spotifast's engine, read on iOS's audio thread
// (core/src/audio.rs). Fills `frames` frames of interleaved stereo floats
// and returns how many came from the player; the rest is silence.
#pragma once
#include <stdbool.h>
#include <stdint.h>

uint32_t spotifast_render(float *out, uint32_t frames);

// What the visualizers draw (core/src/visual.rs): the sound being heard,
// `lag` frames behind the newest, at the speed it's played at.
void spotifast_watch(bool on);
void spotifast_spectrum(float *out, uint32_t bands, uint32_t lag, float speed);
void spotifast_wave(float *out, uint32_t points, uint32_t lag, float speed);

// Karaoke's song remover (core/src/remover.rs). The song that waits to be heard is
// handed out in windows; the voice found in one is taken out as it is heard.
typedef struct { uint64_t at; uint32_t side, step, past; } SongPiece;
void spotifast_voice_on(bool on);
void spotifast_voice_level(float level);
bool spotifast_voice_next(float *left, float *right, uint32_t window, SongPiece *piece);
void spotifast_voice_done(SongPiece piece, const float *left, const float *right, uint32_t window);
bool spotifast_voice_here(void);
uint64_t spotifast_voice_missed(void);
uint64_t spotifast_voice_longest(void);
uint64_t spotifast_voice_times(void);

// Karaoke by iOS's filter (core/src/sing.rs): lays a thin, steady voice under what it left.
// `late` is iOS's own delay in samples; the sound to hear is written over the song.
typedef struct Softener Softener;
Softener *spotifast_sing_new(uint32_t late);
void spotifast_sing_run(Softener *it, float *left, float *right, const float *rest_left, const float *rest_right, uint32_t frames, float level);
void spotifast_sing_free(Softener *it);
