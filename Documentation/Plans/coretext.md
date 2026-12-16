# Plan: one Core Text engine

2026-12-15. Phases 1 and 2 are built, in
[swift-text](https://github.com/PureSwift/swift-text), and phases 3 to 6 are
built here. The engine is off unless `PERRY_CORETEXT_ENGINE=1`, but for Mac
apps' frames, which always use it. Fonts don't depend on it. Phase 7 isn't
built.

## Goal

Replace Perry's two Core Texts, AppKit's and UIKit's, with one typesetting
engine in Swift that both call, and fill in the public API on top of it:

- Text is shaped: ligatures, kerning, marks, and scripts such as Arabic and
  Devanagari, which Perry draws today one glyph per character.
- Right-to-left and mixed-direction lines are ordered as Unicode's
  bidirectional algorithm orders them.
- Lines break where Unicode's line breaking algorithm allows.
- A character the font lacks is drawn from a fallback font, in either kind
  of app.
- Mac apps get framesetters, frames, paragraph styles and run delegates,
  which only iOS apps have now.

Pixel equality with Apple's Core Text isn't a goal. San Francisco isn't
here, and FreeType rasterizes differently.

## What there is today

On `master` at `2b8c9ec3`, before phase 3:

| | AppKit | UIKit |
|---|---|---|
| Files | `CoreText.swift`, `CoreTextFonts.swift`, `CoreTextRuns.swift` | `CoreText.swift`, `CoreTextFonts.swift`, `CoreTextFrames.swift`, `CoreTextRuns.swift` |
| Lines | 2,108 | 1,852 |
| A `CTFont` is | an `NSFont` | a `UIFont` |
| Shaping, bidi | none | none |
| Fallback fonts | `CTFontCreateForString` finds one, but runs stay in their own font | `CTFontCreateForString` returns the same font |
| Line breaks | spaces, hyphens, ideographs, kana and Hangul (`GlyphLayout`) | spaces, line ends, ideographs, kana and Hangul (`LineBreaks`) |

Both get faces, metrics and outlines from `PerryCoreGraphics` (FontConfig,
and FreeType through Cairo), and draw with CoreGraphics' glyph functions.

**Functions.** The macOS SDK's headers declare 204 functions that
`CoreText.tbd` exports. This counts names only: a function that is there may
still be incomplete.

| Type | Public | AppKit | UIKit | Either | In neither |
|---|---|---|---|---|---|
| `CTFont` | 63 | 40 | 24 | 42 | 21 |
| `CTFontManager` | 26 | 2 | 7 | 9 | 17 |
| `CTFontCollection` | 15 | 5 | 2 | 5 | 10 |
| `CTFontDescriptor` | 14 | 9 | 10 | 12 | 2 |
| `CTRun` | 18 | 17 | 17 | 17 | 1 |
| `CTLine` | 16 | 10 | 15 | 15 | 1 |
| `CTTypesetter` | 9 | 9 | 6 | 9 | 0 |
| `CTGlyphInfo` | 8 | 8 | 1 | 8 | 0 |
| `CTFrame` | 8 | 0 | 6 | 6 | 2 |
| `CTRubyAnnotation` | 8 | 0 | 0 | 0 | 8 |
| `CTFramesetter` | 6 | 0 | 5 | 5 | 1 |
| `CTTextTab` | 5 | 0 | 1 | 1 | 4 |
| `CTParagraphStyle` | 4 | 0 | 3 | 3 | 1 |
| `CTRunDelegate` | 3 | 0 | 3 | 3 | 0 |
| Other | 1 | 1 | 1 | 1 | 0 |
| **All** | **204** | **101** | **101** | **136** | **68** |

Only 66 are in both. So there are two gaps: 68 functions neither has, and 70
that only one kind of app can call.

**Constants.** 130 public `kCT…` names are exported; Perry's sources name 86
of them (63 in AppKit, 53 in UIKit).

**Other code that lays text out on its own:** UIKit's `StringDrawing.swift`
and `NSLayoutManager.swift`, AppKit's `Text.swift`, and Carbon's
`ATSUIMeasuring.swift`.

## Decisions

1 and 4 were decided in review on 2026-12-15. The rest are proposed.

1. **The engine is its own package,** not a Perry target:
   `PureSwift/swift-text`, whose library is `SwiftText`. It knows nothing of
   Objective-C, CoreFoundation or CoreGraphics: UTF-16 text and attribute
   runs go in, positioned glyphs come out. AppRuntime's Linux fonts and
   Silica could then use it too.
2. **The C API stays in the two providers.** A `CTFont` must remain an
   `NSFont` in one and a `UIFont` in the other, as they're toll-free
   bridged. What the providers can share (the opaque types' state, reading
   attributes, the constants) goes in a Perry target, `PerryCoreTextShared`,
   as `PerryMapKitShared` does for MapKit.
3. **HarfBuzz shapes, FreeType loads, FontConfig finds,** through
   `swift-harfbuzz`, `swift-freetype` and `FontConfig`. HarfBuzz also reads
   Apple's `morx` and `kerx` tables, which apps' own fonts may have.
4. **Bidi, line breaking and script runs are written in Swift,** with tables
   generated from the Unicode Character Database, and checked against
   Unicode's own conformance files. ICU, which Perry already reaches
   through Foundation for word breaks, would be less code, but would tie the
   engine to it. Thai, Lao, Khmer and Burmese need a dictionary to break
   lines, so the engine takes a callback for those, which Perry answers with
   ICU.
5. **The Mac is the oracle.** The same package builds on macOS with
   Homebrew's libraries, and its tests compare it with the real Core Text on
   the same font file. This compares answers from the public API only, so it
   keeps to the rule in [sdk-symbol-coverage.md](sdk-symbol-coverage.md):
   public SDK only, no framework binaries or class dumps.

## Design

```
   app's CT… calls          NSString drawing, UILabel, NSTextView
          |                                |
 PerryAppKit / PerryUIKit  ---- PerryCoreTextShared
          |
      SwiftText    text + attribute runs -> lines of positioned glyphs
       |        |
   itemizer   shaper, line breaker, frames
       |        |
  FontConfig  HarfBuzz, FreeType
```

A paragraph goes through these steps:

1. **Itemize:** split where the font, script, language, bidi level or a
   shaping attribute changes. Characters the font lacks go to a fallback
   face; marks and joiners stay with their base.
2. **Shape:** one HarfBuzz call per item, with the text around it as
   context. Clusters map back to UTF-16 indexes, as `CTRunGetStringIndices`
   gives them.
3. **Break:** the opportunities found once per paragraph, the widths from the
   shaped glyphs. Text is shaped again only where HarfBuzz says a break is
   unsafe.
4. **Order:** each line's runs reordered by bidi level, trailing spaces
   reset.
5. **Place:** tabs, justification, alignment, run delegates and baselines.

Two things must hold throughout:

- **Measuring and drawing use the same glyphs.** Glyph ids and positions come
  from the engine once, and the providers draw them with
  `CGContextShowGlyphsAtPositions`.
- **Faces are safe across threads.** Apps lay text out off the main thread,
  and a FreeType face isn't safe to share. Each face has a lock, as Perry's
  cache of drawing faces has now.

## What the libraries need first

- **`swift-harfbuzz`:** `shape` takes a `String`. The engine needs UTF-16 in,
  a range within a longer text for context, and each glyph's unsafe-to-break
  flag. It also needs ligature carets, for `CTFontGetLigatureCaretPositions`.
- **`swift-freetype`:** raw font tables. Perry reads them through C now.
- **`FontConfig`:** listing fonts and sorted fallback, which Perry's
  `FontCatalog.swift` does through C.

## Phases

Each is one or more PRs against master, and each leaves every app working.

### 1. The engine: fonts, shaping, runs

The package, with faces, metrics, itemizing by font, script and language,
fallback, and shaping. Direction comes from the script only.

**Done when:** glyph ids, advances, offsets and string indexes match Core
Text on the Mac, for Latin with ligatures and kerning, Arabic, Hebrew,
Devanagari and Thai, with openly licensed fonts in the fixtures.

### 2. The engine: bidi and line breaking

The Unicode algorithms and their tables, line breaking by width, and caret
positions.

**Done when:** `BidiTest.txt`, `BidiCharacterTest.txt` and
`LineBreakTest.txt` pass in full, or each case that differs on purpose is
listed. Broken lines match Core Text's on a set of paragraphs.

### 3. Lines and runs in Perry

`CTLine`, `CTRun` and `CTTypesetter` in both providers over the engine, in
`PerryCoreTextShared`. Adds `CTLineEnumerateCaretOffsets` and
`CTRunGetBaseAdvancesAndOrigins`, the seven `CTGlyphInfo` functions and
three typesetter functions UIKit lacked, and the five line functions AppKit
did.

This changes how text measures in every app that uses Core Text, so it goes
in behind a setting, `PERRY_CORETEXT_ENGINE`, with the old path
(`GlyphLayout`, `LineBreaks` and `LineSegments`) kept until the apps in
Perry's list have been compared. Then it goes on by default, and they go.

A `CTLine`, `CTRun` or `CTTypesetter` holds the engine's line, run or text
when the setting is on. Each provider tells the engine what differs between
them through `CoreTextHost`: its fonts, paragraph styles, run delegates and
glyph infos. UIKit's frames already break, measure and draw by the engine's
lines, so that they agree.

Left for later phases:

- Text with a lone surrogate reads as empty, as before.

### 4. Frames and paragraphs

`CTFramesetter`, `CTFrame`, `CTParagraphStyle`, `CTTextTab` and
`CTRunDelegate` for both. Frames fill any path, not only its bounding box,
with exclusion paths, vertical text, and every paragraph style setting.

**Done when:** AppKit has all 26 functions of those five types, where it has
none today.

AppKit and UIKit now have all 26. `PerryCoreTextShared` reads paragraph
settings, frame attributes and `CGPath`s for both, and SwiftText sets the
lines. A frame's lines are `CTLine`s of the engine's:

- **Mac apps'** frames are always the engine's, as there was nothing before
  them to compare. So is a line or typesetter whose text has a run delegate.
- **iOS apps'** frames are the engine's when the setting is on. When it is
  off they are laid out as before, in the path's box and with no regard to
  the attributes, but `CTParagraphStyleCreate` reads every setting. It took
  paragraph spacing for line spacing and a writing direction for a number.

Underlines and outlines given as attributes are drawn with the engine's
lines. UIKit has an `NSTextTab`, and several `kCT…AttributeName` constants
that had `NSAttributedString`'s values have Core Text's.

Core Text gives lines in Helvetica, Times, Courier, Palatino and Symbol a
fifth more height in a frame than `CTFontGetAscent` and `CTFontGetDescent`
add up to. The engine does the same, by the font's name.

`CGFontGetAscent`, `CGFontGetDescent` and `CGFontGetLeading` now read the
font's horizontal header, as Core Graphics does. They gave the tallest
glyph's height and a leading of twice the ascent, which set a Mac app's
lines far apart. UIKit has `CTFontCreateCopyWithAttributes`.

**Checked by** `Tests/Fixtures/Darwin/Compositor`, whose 156 lines are the
same from Core Text on a Mac and from Perry as an iOS app and as a Mac app.

Not done, or different on purpose:

- `CTParagraphStyleCreateCopy` keeps the default tab interval. Core Text's
  copies lose it.
- `kCTVerticalFormsAttributeName` does nothing: vertical lines are set on
  their side, Chinese and Japanese characters too.
- `kCTParagraphStyleSpecifierLineBoundsOptions` is kept, but moves no line.
- A string's base direction is its first paragraph's. A later paragraph's
  own style doesn't change it.
- Patterned underlines are drawn as plain ones.
- What [SwiftText's README](https://github.com/PureSwift/swift-text#not-yet)
  lists: some breaks beside holes, in text of several sizes or with tabs.
- Heights in iOS apps follow UIKit's font metrics, so lines in the system
  font can be a point higher or lower than Darwin's.

### 5. Fonts, descriptors, collections and the manager

The largest count and the least typesetting: the 50 missing functions of
`CTFont`, `CTFontDescriptor`, `CTFontCollection` and `CTFontManager`, and the
ones only one provider has. Features and variations reach the shaper.
Registering fonts by URL works at process scope; wider scopes return Core
Text's errors.

AppKit and UIKit now each export 196 of the 204 public functions. The eight
left are `CTRubyAnnotation`'s (phase 7).

`PerryCoreTextShared` has the fonts too, and what differs goes through
`CoreTextHost`: making an `NSFont` or a `UIFont`, and what a descriptor
holds. A font's names, axes, features and traits come from its own tables,
and PerryCoreGraphics lists the fonts there are and the ones an app
registers.

- **Variations** make a font of their own, named as Core Text names it
  (`PerryTypecase-Regular_wght28A0000_TEST`, or a named instance's name). It
  draws, measures and gives outlines at its place on the axes. Silica opens
  and draws such faces.
- **Features** given by Core Text's types and selectors or by OpenType tags
  reach the shaper, so they change lines only when the engine is on.
- **iOS apps'** fonts have their face's metrics, where they were fractions of
  the size. The system font keeps San Francisco's fractions, as its own face
  isn't here. `familyNames` lists the installed fonts and the app's.

**Checked by** `Tests/Fixtures/Darwin/Typecase`, which registers fonts of its
own, made by `Scripts/make-typecase-fonts.py`, and asks Core Text about them.
A Mac's Core Text and Perry print the same: 323 lines as a Mac app and 300 as
an iOS app, whose SDK lacks some of the functions.

Not done, or different on purpose:

- Glyph boxes of a font with axes, and advances down the page, are up to a
  thousandth of the size off Core Text's, which rounds them in its own way.
- `CTFontGetStringEncoding` goes by the code pages the font says it is for,
  and for Latin by its letters. Core Text finds the script of many others,
  such as Devanagari and Thai, by their letters too.
- A font Perry doesn't have keeps the name it was asked for and is drawn with
  another's face, where Core Text gives Helvetica.

### 6. String drawing

`NSString` and `NSAttributedString` drawing, `UILabel`, `UITextView`,
`NSLayoutManager` and AppKit's `Text` use the engine, so labels shape and
break as Core Text does. Most apps draw most of their text this way, so this
is where users see the difference, and where layouts are likeliest to shift.
With the setting off, nothing has changed but for the defaults below.

`StringLayout` in `PerryCoreTextShared` sets strings for both. It isn't a
`CTFrame`: each line's ascent and descent are rounded to whole points by
themselves, the fonts' leading counts only when asked for, and the options of
`drawWithRect:options:` say what is cut and where. Each provider has an
`EngineStrings.swift` with its colors and the ways in. These rules aren't
documented, so they were measured on a Mac:

- **Tightening.** Text a little too wide is first drawn with its characters
  nearer, by up to 3% of their size, and only then cut. It is on unless a
  paragraph style says otherwise, so
  `allowsDefaultTighteningForTruncation` is now true by default.
- **Labels** of one line have only the first paragraph. Those of more have an
  ellipsis for what is left out, in the modes that cut.
- **Underlines** are on whole pixels of the screen.
- **`NSFont`'s** `ascender`, `descender` and `leading` are its face's when the
  engine is on. They are fractions of the size otherwise.

**Checked by** `Tests/Fixtures/Darwin/Letterpress`, whose font has boxes for
letters, so it prints where text is drawn. It is built as an AppKit app and as
an iOS app, and each prints the same on a Mac and in Perry.

Not done, or different on purpose:

- At one pixel a point, AppKit draws the underline of some 20 point fonts one
  pixel lower than the rule that fits all the other sizes and scales.
- `NSStringDrawingContext`'s `minimumScaleFactor` doesn't make strings
  smaller.
- A Mac's `NSTextField` made with `initWithFrame:` wraps. Perry's clips, as it
  did before, and the engine cuts clipped text off without an ellipsis, as
  AppKit does.

Layouts of text in one font are kept, since labels are measured and drawn over
and over. Measuring a label again takes about 2 µs in a debug build in either
way. Text that is new costs more: 60 µs for a label where the old code took
23 µs, and 470 µs for a paragraph of 130 characters where it took 47 µs.

### 7. The rest

`CTRubyAnnotation`, and then, if wanted, AppRuntime's `LinuxFonts`, whose
lines of mixed direction stay in logical order today
(`Contracts/Fonts.md`), and ATSUI's measuring.

## Left out

Unless an app needs them, these are exported and answer as Core Text does
when it has nothing to give:

- `CTFontCreateWithQuickdrawInstance`, which is deprecated.
- The adaptive image glyph functions, since Perry doesn't read that format.
- Font requests, font assets and auto-activation.

## Testing

- **In the package, on macOS:** every case through the engine and Core Text
  with the same font file. Glyph ids, string indexes, run order and break
  positions must be equal; advances and offsets equal within a tolerance
  fixed in phase 1 from what is seen. Differences that are Core Text's own
  choice are listed with the reason.
- **In the package, on Linux:** the Mac's answers, saved as fixtures, so CI
  checks them without a Mac.
- **In Perry:** Mach-O fixtures that call the C API, built on a Mac as
  `Tests/Fixtures/Darwin` are, run by both the Mac and Perry.
- **In apps:** screenshots before and after phases 3 and 6.

## Risks

- **Layouts shift.** Perry's apps were tuned against today's widths. Kerning
  alone changes them. The setting in phase 3 is what limits this.
- **The system font.** Apps ask for San Francisco and get Inter. Its metrics
  differ however good the engine is, so the work on drawing sizes
  (`af235a83`) has to carry over.
- **Core Text's line breaking isn't documented.** It may differ from
  Unicode's rules, for example at URLs and in Japanese. The oracle tests will
  show where, and we choose which to follow.
- **Speed.** Shaping costs more than adding up advances, and apps measure the
  same strings repeatedly. The engine needs a cache of shaped items from
  phase 1, measured before phase 3 turns it on. After phase 2, 70,000
  characters take about 0.1 s to shape and 0.01 s to break on a Mac. Making
  and measuring one line takes this long in Perry, in an arm64 release build
  in Docker on a Mac (the fastest tenth of 4,000 lines, as the machine was
  busy; a debug build is about ten times slower):

  | | Engine, at first | Engine now | Perry's old code |
  |---|---|---|---|
  | The same label again | 18 to 21 µs | 14 to 16 µs | 9 to 10 µs |
  | A new label | 19 to 23 µs | 16 to 18 µs | 14 to 16 µs |
  | 400 characters | 171 to 175 µs | 95 to 102 µs | 96 to 116 µs |

  Only glyphs were cached: line breaks, scripts and directions were found
  again for each line. SwiftText now finds breaks when they are asked for,
  and the rest with less work. Apple's Core Text takes 1 µs for a label and
  13 µs for 400 characters on the same Mac. Measuring a line once it is made
  takes under 1 µs for a label.
- **32-bit and PowerPC builds.** The providers there would need HarfBuzz in
  their sysroots. The sysroot scripts install it since phase 3. CI builds
  armv7; i386 and PowerPC builds haven't been tried.

## Questions

1. Should string drawing (phase 6) come sooner, since it's what most apps
   show?
