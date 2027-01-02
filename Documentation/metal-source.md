# Compiling Metal source

An app can pass Metal Shading Language source to
`newLibraryWithSource:options:error:` as it runs. metal2vulkan reads compiled
libraries only, so Perry compiles the source first (`Sources/PerryShaderCompiler`),
with a stock clang that it runs as a separate program. No version of LLVM is
linked into Perry, and nothing of clang is part of it.

## Steps

| Step | By | What it does |
| --- | --- | --- |
| Preprocess | clang | expands macros, so that attributes written in them are seen |
| Rewrite | `SourceRewriter` | Metal's syntax to C++: address spaces go, attributes are read and removed, and each entry point gets a function that takes its arguments by pointer |
| Compile | clang | C++ against `MetalHeader`, the Metal standard library written for this, to LLVM assembly |
| Link | `AIRText.link` | writes entry points that take Metal's arguments |
| Optimize | clang | inlines, so that one function an entry point is left |
| Finish | `AIRText.finish` | address spaces, AIR's operations and conversions, and the metadata that says what each argument is |
| Assemble | clang | bitcode, one module an entry point, which `LibraryWriter` puts in a `.metallib` |

Starting clang takes longer than some of these steps, so all four are started
at once. Each waits for its input, which it reads from a socket when the step
before has made it.

A vector made of neighbouring elements of an array, as Unity's shaders read
every structured buffer, becomes one load of them. Each load is an access of
its own to the GPU, with its own bounds check.

The header and the forms of AIR come from Apple's Metal Shading Language
Specification, from what metal2vulkan reads, and from what Apple's compiler
answers for small programs written to ask it.

## Where libraries are kept

In `PERRY_METAL_SOURCES`, else `metal-sources` beside the app's bundle, named
by the source's bytes:

- `<key>.metal`: the source, with the macros of its `MTLCompileOptions`
- `<key>.metallib`: compiled on a Mac by `Scripts/compile-metal-sources.sh`.
  It is used when it is there.
- `<key>.perry<n>.metallib`: compiled by Perry, or `<key>-<hash>.perry<n>.metallib`
  with the function constants' values the hash is of. `n` is
  `ShaderCompiler.version`, which goes up when the compiler's output changes.
- `header-<hash>.pch`, and the `.h` it is from: the standard library's header,
  precompiled, about 9 MB. The hash is of the header, its options and the clang.
  It is made with the first source and may be deleted at any time.

The completion-handler form compiles on a thread of its own.

## What it needs

clang 17 or later: `PERRY_METAL_CLANG`, else the first `clang` or `clang-<n>` in
`PERRY_LLVM_BIN` or on `PATH`. Without one Perry says so once, and a source that
was not compiled before fails as it did.

## What it takes

Vertex, fragment and kernel functions with buffers, textures, samplers, argument
buffers, threadgroup memory and atomics, SIMD group and quad functions, and the
math, geometric, relational, integer, packing and texture functions of the
standard library.

Function constants are built in: a source that has them is compiled again for each
set of values a function is made with. One that isn't set is 0, and an argument
that depends on one is always there.

A source that uses one of these is refused, with an error that names it: `host_name`, arrays of textures or samplers as arguments, imageblocks
and tile functions, mesh and object functions, tessellation, ray tracing, visible
and intersection functions, indirect command buffers in a shader, tensors,
cooperative matrices, and one pointer that is to two address spaces.

## Checking a change

`PERRY_METAL_KEEP=1` leaves the files of every step in `TMPDIR`. The tests
compile a program with each kind of argument, and run the fixtures Forge and
Anvil with their libraries replaced by ones made here, against the output
recorded with Apple's.
