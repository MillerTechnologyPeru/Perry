# BitPaint

This regression uses the original [BitPaint](https://github.com/steventroughtonsmith/BitPaint)
source at revision `d19d065f6464e1c54fc3a3f23e0ac47c3ba4c654`. The fixture
build retrieves that revision and compiles `BitPaint.c` unmodified for i386.
The fixture-only Carbon header and linker stubs describe its legacy imports;
Perry resolves those imports to its providers when executing the Mach-O.
The resource compiler reads the original Rez declarations to produce the
application's resource fork. External source and resulting executable stay
in ignored build directories.

On an x86-64 Linux development environment with the full i386 providers,
Swift sysroot, cctools, Xvfb, xdotool and xwd installed, run:

```sh
Scripts/build-bitpaint-fixture.sh
Scripts/run-bitpaint-fixture.sh
```

The regression opens BitPaint under `perry32` on a private X display, paints a
pixel using the mouse, verifies that the displayed canvas changes, uses
Command-R to restore the initial canvas, and uses Command-Q to quit through
the original application's event loop. The optimized Intel CI job runs the
same regression.

BitPaint requires historical 32-bit QuickDraw and Toolbox entry points. The
native Darwin Carbon framework follows the current 64-bit macOS SDK; this
fixture covers the legacy ABI in Perry.
