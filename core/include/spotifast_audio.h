// The sound from Spotifast's engine, read on iOS's audio thread
// (core/src/audio.rs). Fills `frames` frames of interleaved stereo floats
// and returns how many came from the player; the rest is silence.
#pragma once
#include <stdint.h>

uint32_t spotifast_render(float *out, uint32_t frames);
