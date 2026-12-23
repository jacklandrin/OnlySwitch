#include "CPlaybackTap.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "ring requires lock-free 32-bit atomics");
_Static_assert(ATOMIC_LLONG_LOCK_FREE == 2, "ring requires lock-free 64-bit atomics");
_Static_assert(sizeof(float) == sizeof(uint32_t), "float must be 32 bits");

enum { scratchFrames = 4096 };

// Samples are stored as relaxed 32-bit atomics so a consumer that is lapped mid-copy never races on plain memory.
// `claimed` is advanced before the producer overwrites slots; `committed` after the data is written. A consumer
// copies, then re-reads `claimed` to discard any frames that were overwritten while it copied (seqlock pattern).
struct OSPTRing {
    size_t capacity;
    size_t mask;
    _Atomic uint32_t *samples;
    _Atomic uint64_t claimed;
    _Atomic uint64_t committed;
    _Atomic uint64_t readIndex;
    _Atomic uint32_t refCount;
    _Atomic bool enabled;
    _Atomic uint64_t sampleRateBits;
    _Atomic uint32_t formatGeneration;
};

static uint32_t floatBits(float value) { uint32_t bits; memcpy(&bits, &value, sizeof(bits)); return bits; }
static float bitsFloat(uint32_t bits) { float value; memcpy(&value, &bits, sizeof(value)); return value; }
static uint64_t doubleBits(double value) { uint64_t bits; memcpy(&bits, &value, sizeof(bits)); return bits; }
static double bitsDouble(uint64_t bits) { double value; memcpy(&value, &bits, sizeof(value)); return value; }

OSPTRing *OSPTRingCreate(size_t capacityFrames) {
    if (capacityFrames == 0 || (capacityFrames & (capacityFrames - 1)) != 0) return NULL;
    OSPTRing *ring = calloc(1, sizeof(OSPTRing));
    if (!ring) return NULL;
    ring->samples = calloc(capacityFrames, sizeof(_Atomic uint32_t));
    if (!ring->samples) { free(ring); return NULL; }
    ring->capacity = capacityFrames;
    ring->mask = capacityFrames - 1;
    atomic_init(&ring->claimed, 0);
    atomic_init(&ring->committed, 0);
    atomic_init(&ring->readIndex, 0);
    atomic_init(&ring->refCount, 1);
    atomic_init(&ring->enabled, false);
    atomic_init(&ring->sampleRateBits, doubleBits(0));
    atomic_init(&ring->formatGeneration, 0);
    return ring;
}

void OSPTRingRetain(OSPTRing *ring) {
    if (!ring) return;
    atomic_fetch_add_explicit(&ring->refCount, 1, memory_order_relaxed);
}

void OSPTRingRelease(OSPTRing *ring) {
    if (!ring) return;
    if (atomic_fetch_sub_explicit(&ring->refCount, 1, memory_order_acq_rel) == 1) {
        free((void *)ring->samples);
        free(ring);
    }
}

uint32_t OSPTRingRetainCount(OSPTRing *ring) {
    return ring ? atomic_load_explicit(&ring->refCount, memory_order_relaxed) : 0;
}

void OSPTRingWrite(OSPTRing *ring, const float *mono, size_t frames) {
    if (!ring || !mono || frames == 0) return;
    uint64_t write = atomic_load_explicit(&ring->committed, memory_order_relaxed);
    uint64_t end = write + frames;
    atomic_store_explicit(&ring->claimed, end, memory_order_relaxed);
    atomic_thread_fence(memory_order_release);
    // A single write larger than the ring only keeps its newest frames.
    size_t first = frames > ring->capacity ? frames - ring->capacity : 0;
    for (size_t i = first; i < frames; i++) {
        atomic_store_explicit(&ring->samples[(write + i) & ring->mask], floatBits(mono[i]), memory_order_relaxed);
    }
    atomic_store_explicit(&ring->committed, end, memory_order_release);
}

size_t OSPTRingRead(OSPTRing *ring, float *destination, size_t maxFrames) {
    if (!ring || !destination || maxFrames == 0) return 0;
    uint64_t read = atomic_load_explicit(&ring->readIndex, memory_order_relaxed);
    uint64_t write = atomic_load_explicit(&ring->committed, memory_order_acquire);
    if (write - read > ring->capacity) read = write - ring->capacity;
    uint64_t available = write - read;
    size_t count = available < maxFrames ? (size_t)available : maxFrames;
    for (size_t i = 0; i < count; i++) {
        destination[i] = bitsFloat(atomic_load_explicit(&ring->samples[(read + i) & ring->mask], memory_order_relaxed));
    }
    atomic_thread_fence(memory_order_acquire);
    uint64_t claimed = atomic_load_explicit(&ring->claimed, memory_order_relaxed);
    atomic_store_explicit(&ring->readIndex, read + count, memory_order_relaxed);
    if (claimed > ring->capacity && claimed - ring->capacity > read) {
        // The producer overwrote the start of what we copied; keep only the frames that are still intact.
        uint64_t stale = claimed - ring->capacity - read;
        if (stale >= count) return 0;
        memmove(destination, destination + stale, (count - (size_t)stale) * sizeof(float));
        count -= (size_t)stale;
    }
    return count;
}

size_t OSPTRingAvailable(OSPTRing *ring) {
    if (!ring) return 0;
    uint64_t read = atomic_load_explicit(&ring->readIndex, memory_order_relaxed);
    uint64_t write = atomic_load_explicit(&ring->committed, memory_order_acquire);
    uint64_t available = write - read;
    return available > ring->capacity ? ring->capacity : (size_t)available;
}

void OSPTRingSetEnabled(OSPTRing *ring, bool enabled) {
    if (ring) atomic_store_explicit(&ring->enabled, enabled, memory_order_relaxed);
}

bool OSPTRingIsEnabled(OSPTRing *ring) {
    return ring ? atomic_load_explicit(&ring->enabled, memory_order_relaxed) : false;
}

double OSPTRingSampleRate(OSPTRing *ring) {
    return ring ? bitsDouble(atomic_load_explicit(&ring->sampleRateBits, memory_order_relaxed)) : 0;
}

uint32_t OSPTRingFormatGeneration(OSPTRing *ring) {
    return ring ? atomic_load_explicit(&ring->formatGeneration, memory_order_relaxed) : 0;
}

// MARK: - MTAudioProcessingTap callbacks (C only: no Swift runtime, ARC, allocation or locks on the audio thread)

static void tapInit(MTAudioProcessingTapRef tap, void *clientInfo, void **tapStorageOut) {
    (void)tap;
    OSPTRingRetain((OSPTRing *)clientInfo);
    *tapStorageOut = clientInfo;
}

static void tapFinalize(MTAudioProcessingTapRef tap) {
    OSPTRingRelease((OSPTRing *)MTAudioProcessingTapGetStorage(tap));
}

void OSPTRingSetSampleRate(OSPTRing *ring, double rate) {
    atomic_store_explicit(&ring->sampleRateBits, doubleBits(rate), memory_order_relaxed);
    atomic_fetch_add_explicit(&ring->formatGeneration, 1, memory_order_release);
}

static void tapPrepare(MTAudioProcessingTapRef tap, CMItemCount maxFrames,
                       const AudioStreamBasicDescription *format) {
    (void)maxFrames;
    OSPTRing *ring = (OSPTRing *)MTAudioProcessingTapGetStorage(tap);
    bool supported = format->mFormatID == kAudioFormatLinearPCM
        && (format->mFormatFlags & kAudioFormatFlagIsFloat) != 0
        && format->mBitsPerChannel == 32
        && format->mChannelsPerFrame >= 1
        && format->mSampleRate > 0;
    OSPTRingSetSampleRate(ring, supported ? format->mSampleRate : 0);
}

static void tapUnprepare(MTAudioProcessingTapRef tap) {
    OSPTRing *ring = (OSPTRing *)MTAudioProcessingTapGetStorage(tap);
    atomic_store_explicit(&ring->sampleRateBits, doubleBits(0), memory_order_relaxed);
}

static void writeDownmix(OSPTRing *ring, const AudioBufferList *bufferList, size_t frames);

static void tapProcess(MTAudioProcessingTapRef tap, CMItemCount numberFrames, MTAudioProcessingTapFlags flags,
                       AudioBufferList *bufferList, CMItemCount *numberFramesOut,
                       MTAudioProcessingTapFlags *flagsOut) {
    // Always fetch the source first: audio must pass through even when analysis is off.
    OSStatus status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferList, flagsOut, NULL,
                                                         numberFramesOut);
    (void)flags;
    if (status != noErr) { *numberFramesOut = 0; return; }
    OSPTRing *ring = (OSPTRing *)MTAudioProcessingTapGetStorage(tap);
    if (!atomic_load_explicit(&ring->enabled, memory_order_relaxed)) return;
    if (bitsDouble(atomic_load_explicit(&ring->sampleRateBits, memory_order_relaxed)) <= 0) return;

    writeDownmix(ring, bufferList, *numberFramesOut > 0 ? (size_t)*numberFramesOut : 0);
}

void OSPTRingWriteStereo(OSPTRing *ring, const AudioBufferList *buffers) {
    if (!OSPTRingIsEnabled(ring) || !buffers) return;
    if (buffers->mNumberBuffers == 1) {
        if (buffers->mBuffers[0].mNumberChannels != 2) return;
    } else if (buffers->mNumberBuffers != 2 || buffers->mBuffers[0].mNumberChannels != 1
               || buffers->mBuffers[1].mNumberChannels != 1) return;
    writeDownmix(ring, buffers, SIZE_MAX);
}

static void writeDownmix(OSPTRing *ring, const AudioBufferList *bufferList, size_t frames) {
    UInt32 bufferCount = bufferList->mNumberBuffers;
    size_t totalChannels = 0;
    for (UInt32 b = 0; b < bufferCount; b++) {
        const AudioBuffer *buffer = &bufferList->mBuffers[b];
        if (!buffer->mData || buffer->mNumberChannels == 0) return;
        size_t available = buffer->mDataByteSize / (sizeof(float) * buffer->mNumberChannels);
        if (available < frames) frames = available;
        totalChannels += buffer->mNumberChannels;
    }
    if (frames == 0 || totalChannels == 0) return;

    float scratch[scratchFrames];
    const float inverse = 1.0f / (float)totalChannels;
    for (size_t offset = 0; offset < frames; offset += scratchFrames) {
        size_t chunk = frames - offset < scratchFrames ? frames - offset : scratchFrames;
        memset(scratch, 0, chunk * sizeof(float));
        // Handles planar (one channel per buffer) and interleaved (channels inside a buffer) alike.
        for (UInt32 b = 0; b < bufferCount; b++) {
            const AudioBuffer *buffer = &bufferList->mBuffers[b];
            const size_t stride = buffer->mNumberChannels;
            const float *source = (const float *)buffer->mData + offset * stride;
            for (size_t c = 0; c < stride; c++) {
                for (size_t i = 0; i < chunk; i++) scratch[i] += source[i * stride + c];
            }
        }
        for (size_t i = 0; i < chunk; i++) scratch[i] *= inverse;
        OSPTRingWrite(ring, scratch, chunk);
    }
}

static MTAudioProcessingTapCallbacks tapCallbacks(OSPTRing *ring) {
    MTAudioProcessingTapCallbacks callbacks = {
        .version = kMTAudioProcessingTapCallbacksVersion_0,
        .clientInfo = ring,
        .init = tapInit,
        .finalize = tapFinalize,
        .prepare = tapPrepare,
        .unprepare = tapUnprepare,
        .process = tapProcess,
    };
    return callbacks;
}

OSStatus OSPTCreateTap(OSPTRing *ring, MTAudioProcessingTapRef *outTap) {
    if (!ring || !outTap) return kAudio_ParamError;
    MTAudioProcessingTapCallbacks callbacks = tapCallbacks(ring);
    return MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects,
                                      outTap);
}

OSStatus OSPTCreateMixedTap(OSPTRing *ring, MTAudioProcessingTapRef *outTap) {
    if (!ring || !outTap) return kAudio_ParamError;
    // Apple requires the preferred-format factory for AVAudioMixInputParametersTrackMixID.
    AudioStreamBasicDescription pcm = {0};
    pcm.mSampleRate = 44100;
    pcm.mFormatID = kAudioFormatLinearPCM;
    pcm.mFormatFlags = kAudioFormatFlagsNativeFloatPacked;
    pcm.mBytesPerPacket = 2 * sizeof(float);
    pcm.mFramesPerPacket = 1;
    pcm.mBytesPerFrame = 2 * sizeof(float);
    pcm.mChannelsPerFrame = 2;
    pcm.mBitsPerChannel = 32;
    CMAudioFormatDescriptionRef preferred = NULL;
    OSStatus status = CMAudioFormatDescriptionCreate(kCFAllocatorDefault, &pcm, 0, NULL, 0, NULL, NULL, &preferred);
    if (status != noErr) return status;
    MTAudioProcessingTapCallbacks callbacks = tapCallbacks(ring);
    status = MTAudioProcessingTapCreateWithPreferredFormat(kCFAllocatorDefault, &callbacks,
        kMTAudioProcessingTapCreationFlag_PreEffects, preferred, outTap);
    CFRelease(preferred);
    return status;
}
