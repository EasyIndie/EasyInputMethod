#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <AppKit/AppKit.h>
#import <stdatomic.h>

#define CHECK(call) do { OSStatus rc = (call); if (rc) { \
    fprintf(stderr, "CoreAudio L%d: %d\n", __LINE__, rc); exit(1); } } while (0)

// Single producer and consumer. Never block the audio callback on pipe I/O.
enum { capacity = 48000 * 4 };
static float samples[capacity];
static atomic_uint head, tail;
static atomic_bool failed;
static volatile sig_atomic_t stop;
static void finish(int signalNumber) { stop = 1; }

static void receive(const AudioBufferList *buffers) {
    if (!buffers->mNumberBuffers) return;
    const AudioBuffer *b = &buffers->mBuffers[0];
    unsigned start = head, channels = b->mNumberChannels;
    if (!channels || !b->mData) return;
    unsigned count = b->mDataByteSize / sizeof(float) / channels;
    if (start + count - tail > capacity) {
        failed = true;
        return;
    }
    for (unsigned i = 0; i < count; ++i)
        samples[(start+i) % capacity] = ((float *)b->mData)[i * channels];
    head = start + count;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    pid_t pid = atoi(argv[1]);
    NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (![app.bundleIdentifier isEqualToString:@"com.apple.VoiceOver"]) return 2;
    UInt32 size = sizeof(UInt32), obj = 0, tap = 0, dev = 0;
    AudioObjectPropertyAddress addr = {kAudioHardwarePropertyTranslatePIDToProcessObject,
                                        kAudioObjectPropertyScopeGlobal, 0};
    CHECK(AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, sizeof(pid), &pid, &size, &obj));
    if (!obj) return 3;
    CATapDescription *desc = [[CATapDescription alloc] initStereoMixdownOfProcesses:@[@(obj)]];
    desc.private = YES;
    CHECK(AudioHardwareCreateProcessTap(desc, &tap));
    NSDictionary *dict = @{
        @kAudioAggregateDeviceNameKey: @"Lampyris VO",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @YES,
        @kAudioAggregateDeviceTapAutoStartKey: @YES,
        @kAudioAggregateDeviceTapListKey: @[@{@kAudioSubTapUIDKey: desc.UUID.UUIDString}]
    };
    CHECK(AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)dict, &dev));
    addr.mSelector = kAudioDevicePropertyStreamFormat;
    addr.mScope = kAudioDevicePropertyScopeInput;
    AudioStreamBasicDescription fmt;
    size = sizeof(fmt);
    CHECK(AudioObjectGetPropertyData(dev, &addr, 0, NULL, &size, &fmt));
    if (fmt.mSampleRate != 48000 || fmt.mBitsPerChannel != 32 ||
        !(fmt.mFormatFlags & kAudioFormatFlagIsFloat)) return 4;
    AudioDeviceIOProcID io;
    CHECK(AudioDeviceCreateIOProcIDWithBlock(&io, dev, NULL,
        ^(const AudioTimeStamp *t, const AudioBufferList *b, const AudioTimeStamp *i,
          AudioBufferList *o, const AudioTimeStamp *z) { receive(b); }));
    signal(SIGTERM, finish);
    signal(SIGPIPE, SIG_IGN);
    CHECK(AudioDeviceStart(dev, io));
    fprintf(stderr, "开始采集\n");

    while (!stop && !failed && kill(pid, 0) == 0) {
        unsigned pos = tail % capacity;
        unsigned available = head - tail;
        unsigned n = MIN(available, capacity - pos);
        if (!n) { usleep(5000); continue; }
        if (fwrite(samples + pos, sizeof(float), n, stdout) != n) break;
        tail += n;
    }
    AudioDeviceStop(dev, io);
    AudioDeviceDestroyIOProcID(dev, io);
    AudioHardwareDestroyAggregateDevice(dev);
    return failed;
}
