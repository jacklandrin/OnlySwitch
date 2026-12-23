#ifndef C_PLAYBACK_TAP_H
#define C_PLAYBACK_TAP_H
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <MediaToolbox/MediaToolbox.h>

/// Lock-free single-producer/single-consumer mono ring fed by an MTAudioProcessingTap.
typedef struct OSPTRing OSPTRing;

/// `capacityFrames` must be a power of two (e.g. 16384). Returns NULL on invalid capacity or allocation failure.
/// The new ring has a reference count of 1.
OSPTRing *OSPTRingCreate(size_t capacityFrames);
void OSPTRingRetain(OSPTRing *ring);
/// Frees the ring when the reference count reaches zero.
void OSPTRingRelease(OSPTRing *ring);
/// Current reference count (diagnostics and tests only).
uint32_t OSPTRingRetainCount(OSPTRing *ring);
/// Producer (realtime). Never blocks or allocates. Overwrites the oldest frames when full.
void OSPTRingWrite(OSPTRing *ring, const float *mono, size_t frames);
/// Consumer (single serial queue). Returns frames copied; skips ahead if the producer lapped it.
size_t OSPTRingRead(OSPTRing *ring, float *destination, size_t maxFrames);
size_t OSPTRingAvailable(OSPTRing *ring);
/// The process callback copies into the ring only when enabled.
void OSPTRingSetEnabled(OSPTRing *ring, bool enabled);
bool OSPTRingIsEnabled(OSPTRing *ring);
/// Configure a live ring before starting the process IO callback.
void OSPTRingSetSampleRate(OSPTRing *ring, double rate);
/// Realtime producer for stereo Float32 audio, interleaved or planar.
void OSPTRingWriteStereo(OSPTRing *ring, const AudioBufferList *buffers);
/// Set in prepare; 0 means unprepared or an unsupported format.
double OSPTRingSampleRate(OSPTRing *ring);
/// Increments on each prepare.
uint32_t OSPTRingFormatGeneration(OSPTRing *ring);
/// Creates a pre-effects tap whose clientInfo is `ring` (retained in init, released in finalize).
OSStatus OSPTCreateTap(OSPTRing *ring, MTAudioProcessingTapRef *outTap);
/// Creates a preferred Float32 mixed-output tap; the caller attaches it to the player-item track mix.
OSStatus OSPTCreateMixedTap(OSPTRing *ring, MTAudioProcessingTapRef *outTap)
    API_AVAILABLE(macos(27.0), ios(27.0), tvos(27.0), visionos(27.0));
#endif
