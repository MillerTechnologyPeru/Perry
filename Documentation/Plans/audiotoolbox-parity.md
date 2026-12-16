# AudioToolbox parity

## Coverage

The Media backend is enabled with `PERRY_AUDIO_TOOLBOX=1`. AudioUnit
instances supported by Media use its renderer and converter. Other component
types retain Perry's implementation. Graphs
connect either kind through the same public unit handles. Graph interaction and
connection inspection APIs expose unit links and render callbacks across both
backends.

AudioUnitUtilities delegates parameter and property registration, gesture
events, value coalescing and display conversion to Media. Listener delivery
uses guest dispatch queues and run loops. Run-loop modes share one delivery
path. Listeners require a Media-backed unit. Applications must still call
AUParameterSet or explicitly notify listeners of changes.

The legacy AudioSession stores preferences inside the process and delivers
changes synchronously. A listener can remove itself during notification.
The speaker route is virtual. Preferences do not reconfigure the device,
and system interruptions and cross-process arbitration are unavailable.

AudioConverter supports class and option constructors, asynchronous
preparation, and byte and packet fills. The legacy byte interface supports
interleaved PCM. Media uses its available codec regardless of manufacturer.
The realtime entry point rejects coded formats, but PCM processing may
allocate. It cannot guarantee hard realtime behavior.

AudioFileComponent forwards all 30 macOS selectors to externally
registered file plug-ins. The plug-in receives its original method table,
guest CF objects, callbacks and opaque Carbon file references. A missing
selector returns unimpErr. Media does not register built-in file components.

AudioFile uses Media for callback storage, chunk editing, file optimization
and global type queries. The bridge translates guest strings and arrays.
The containers currently discard packet dependency metadata. Compressed
callback files cannot use the path-based legacy decoder.

AudioFileStream forwards incremental parsing, seeking and property and packet
callbacks to Media. Input queues capture through GStreamer when the device and
plugins are available. They return paced silence when capture is unavailable.
Named Perry run loops receive buffer callbacks on the loop, with cancellation
of pending callbacks on disposal. The existing run-loop implementation does
not distinguish modes for this scheduling.

## SDK comparison

The following is a **name-only** comparison against the installed macOS and
iOS 27.2 SDKs, using their arm64e exports. It counts public header functions
and variables that also appear in the framework's export documents, including
inlined re-exports. Deprecated declarations are included. The provider was
built in a focused Linux x86_64 harness with Media enabled.

| SDK | Present | Missing | Total |
| --- | ---: | ---: | ---: |
| macOS 27.2 | 303 | 84 | 387 |
| iOS 27.2 | 272 | 42 | 314 |

A present symbol may still have incomplete behavior. These counts do not
measure Objective-C or Swift APIs. The original macOS 10.5 and iOS 6 SDKs
were unavailable for this measurement, so historical parity remains unverified.

## CoreMIDI exports

The Linux provider uses the ALSA transport from Media's Swift MIDI module.
Each ALSA client with MIDI ports appears as a device, and each port appears
as an entity with a source, a destination, or both. Virtual endpoints
remain available with the Media AudioToolbox backend.

The counts below compare linked Perry exports against the intersection of
MIDI names declared in the CoreMIDI headers and exported by the SDK framework.
The focused Linux build omits provider-generated property constants.
The comparison measures symbol names. It uses installed SDK 27.3, so it
does not establish OS X 10.5 or iOS 6 parity.

| SDK | Before | Present | SDK exports |
| --- | ---: | ---: | ---: |
| macOS 27.3 | 22 | 47 | 163 |
| iOS 27.3 | 22 | 47 | 150 |

Fourteen exports cover device and entity queries, unique-ID lookup, SysEx
requests, queue flushing and rescan. Five more create protocol-aware ports
and endpoints and route event lists. Six more enumerate external devices
and read or write object properties. Rescan refreshes ALSA discovery and
flushes queued output. USB hardware identities and timing still need
verification on a physical interface. Apple driver and setup APIs,
external-device configuration, UMP over ALSA and automatic protocol
conversion remain open. Virtual endpoints support protocol-aware ports
and same-protocol UMP delivery.

### Guest and app checks

The CoreMIDI provider links Media directly. Build it with the default Perry
manifest and use the macOS SDK to compile a Mach-O guest for the Linux host's
architecture.

```sh
swift build --product PerryCoreMIDI
xcrun --sdk macosx clang -arch x86_64 -mmacosx-version-min=11.0 \
    -framework CoreMIDI -framework CoreFoundation \
    Tests/AudioToolboxIntegration/coremidi-guest.c -o coremidi-guest
perry --strict ./coremidi-guest
```

The guest checks UMP delivery through a virtual source and destination using
the SDK's real C and block declarations. The macOS build of
[NetKeyer midimon](https://github.com/NetKeyer/midimon) also runs under
`perry --strict`. It enumerated ALSA MIDI Through and printed Note On and
Note Off for a MIDI file played to that port from Linux.

Snoize MIDI Monitor 1.3 resolved every CoreMIDI import through Perry. The
unmodified x86_64 app displayed Note On and Note Off events from ALSA
MIDI Through under Xvfb. The run used `PERRY_APPKIT_QUIET_ALERTS=1` for the
one-button MIDI Spy warning and `PERRY_OBJC_UNRECOGNIZED=continue` for the
legacy nib decoder selector. Normal MIDI input worked with MIDI Spy
unavailable and the missing-function fallback disabled.

The property layer stores integer and string changes for the lifetime of
the provider session. The ALSA backend supplies no binary properties or
separate Audio MIDI Setup external-device records.

## Remaining work

- Registered C effects support in-place and multi-bus processing. Pull-only
  units return unimpErr. Device gain supports scheduled events in Media.
  Exercise mixer and varispeed automation with guest applications.
- Graphs can expose a child output to a parent and measure output render
  load. Exercise concurrent graph edits and nested hardware output devices.
- Dispatch queues use Perry's guest block runtime. Processing taps require a
  Media output queue. Device time translation uses the queue sample rate.
  Physical capture and device changes need hardware tests.
- Component registration requires Media. Instantiation runs in process on
  the guest dispatch queue. Validation opens an instance, initializes it,
  checks PCM format and renders 64 frames. Validation options, detailed
  reports, timeouts and out-of-process hosting remain open.
- AudioCodec and MusicDevice dispatch to registered selectors. They do not
  supply a built-in codec or synthesizer. Sequence, track, iterator and player
  adapters include MIDI file and data conversion. Sequences can route to a
  virtual or ALSA destination or to a registered instrument on an assigned
  graph. The host must initialize and start its graph. Preset events,
  metadata dictionaries and legacy SMF helpers remain open.
- System sound playback uses Media when enabled. Test audible output and
  callback timing on hardware. The fallback completes silently.
- File stream behavior needs additional fixtures for compressed formats,
  discontinuities, seeking and callbacks that close the stream.

## Reproduce

On a Mac, build the existing SDK scanner and scan the installed SDKs into
a directory outside the repository.

```sh
swift build -c release --package-path Scripts/sdk-scan
scanner=Scripts/sdk-scan/.build/release/sdk-scan
for platform in macosx iphoneos; do
    "$scanner" scan --sdk "$(xcrun --sdk "$platform" --show-sdk-path)" \
        --framework AudioToolbox --framework AudioUnit --no-swift \
        --out "/tmp/audio-audit/$platform"
done
```

On Linux, build the provider with Media enabled and record its defined
symbols. Keep SDK manifests and the symbol listing outside the repository.

```sh
PERRY_AUDIO_TOOLBOX=1 swift build --product PerryAudioToolbox
nm -D --defined-only .build/debug/libPerryAudioToolbox.so > /tmp/provider.nm
python3 Scripts/audit-audiotoolbox.py \
    --manifest /tmp/audio-audit/macosx/AudioToolbox.json \
    --manifest /tmp/audio-audit/macosx/AudioUnit.json \
    --target arm64e-macos --nm /tmp/provider.nm --details
PERRY_AUDIO_TOOLBOX=1 swift build --product PerryCoreMIDI
sh Scripts/check-audio-toolbox.sh .build/debug/libPerryAudioToolbox.so .build/debug/libPerryCoreMIDI.so
```

Use `iphoneos` and `arm64e-ios` for the iOS comparison. The C integration
tests cover registered effects, nested graphs, load queries, taps, dispatch, capture
conversion using a synthetic source, run-loop delivery and cancellation.
The optional second library enables checks for virtual port connections,
packet and event lists, graph ownership and playback to a MIDI destination.
They also check component validation, MIDI data round trips, codec and
music device selectors, sound completion and a callback-backed WAV round trip.
Converter tests cover guest block ownership, unbuffered restrictions and
PCM fills. Session tests include reentrant listener removal and route ownership.
Listener checks cover public handles, sender suppression, coalescing,
pending cancellation and guest dispatch ownership.
The file component test uses a registered C plug-in to check signed file
references, callback identity, 64-bit offsets, packet reads and unsupported
selectors. The focused Swift tests cover incremental WAV parsing, closing a stream
inside a property callback and unit rendering.
