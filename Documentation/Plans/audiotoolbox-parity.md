# AudioToolbox parity

## Coverage

The Media backend is enabled with `PERRY_AUDIO_TOOLBOX=1`. AudioUnit
instances supported by Media use its renderer and converter. Other component
types, including the existing mixers, retain Perry's implementation. Graphs
connect either kind through the same public unit handles. Graph interaction and
connection inspection APIs expose unit links and render callbacks across both
backends.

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
built on Linux with the pinned Media sources.

| SDK | Present | Missing | Total |
| --- | ---: | ---: | ---: |
| macOS 27.2 | 127 | 260 | 387 |
| iOS 27.2 | 130 | 184 | 314 |

A present symbol may still have incomplete behavior. These counts do not
measure Objective-C or Swift APIs. The original macOS 10.5 and iOS 6 SDKs
were unavailable for this measurement, so historical parity remains unverified.

## Remaining work

- AudioUnit lacks `AudioUnitProcess`, `AudioUnitProcessMultiple` and
  `AudioUnitScheduleParameters`. Media currently supports a smaller set of
  component types than Perry's mixers and output units.
- AUGraph subgraph support remains unimplemented. Its current CPU-load result
  is a placeholder.
- AudioQueue lacks dispatch-queue constructors, processing taps and device
  time translation. Physical capture and device changes need hardware tests.
- AudioComponent registration, validation and asynchronous instantiation
  remain unimplemented. AudioCodec, MusicPlayer, MusicSequence, MIDI and
  AudioServices contain further substantial gaps.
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
Scripts/check-audio-toolbox.sh .build/debug/libPerryAudioToolbox.so
```

Use `iphoneos` and `arm64e-ios` for the iOS comparison. The C integration
tests cover mixed-backend graph rendering, notification removal, capture
conversion using a synthetic source, run-loop delivery and cancellation.
The focused Swift tests cover incremental WAV parsing and unit rendering.
