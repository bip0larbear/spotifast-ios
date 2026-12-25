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
