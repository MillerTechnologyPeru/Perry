#!/bin/bash
# Linux x86_64, bubblewrap, and a conda-forge osx-64 prefix with Clang and LLD 23.
# Run with bash Scripts/test-clang.sh .build/debug/perry /path/to/prefix
set -euo pipefail
perry=$(realpath "${1:?expected Perry executable}")
prefix=$(realpath "${2:?expected LLVM prefix}")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/home"

run_mac() {
    bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / \
        --dev /dev --proc /proc --bind "$work" "$work" --chdir "$work" \
        --setenv HOME "$work/home" --setenv PERRY_CONTAINER "$work/home" \
        --setenv TMPDIR "$work" --setenv PERRY_TMP "$work" \
        timeout 45 "$perry" "$@"
}
compile() {
    run_mac "$prefix/bin/clang-23" -target x86_64-apple-macos11 -Wall -Werror \
        -nostdlib "-fuse-ld=$prefix/bin/ld64.lld" "$@"
}

# Only declare the symbols these programs import. Perry supplies the
# implementations at runtime. No macOS SDK or host linker is needed.
stub() {
    cat >"$work/$1.tbd" <<TBD
--- !tapi-tbd
tbd-version: 4
targets: [ x86_64-macos ]
install-name: '/usr/lib/$2'
exports:
  - targets: [ x86_64-macos ]
    symbols: [ $3 ]
...
TBD
}
stub System libSystem.B.dylib 'dyld_stub_binder, _printf, _pthread_create, _pthread_join, __Unwind_Resume'
stub CXX libc++.1.dylib '___gxx_personality_v0, ___cxa_allocate_exception, ___cxa_throw, __ZTIi, ___cxa_begin_catch, ___cxa_end_catch, __Znam, __ZdaPv, __ZdaPvm, __ZSt9terminatev'

cat >"$work/count.c" <<'C'
extern int printf(const char *, ...);
typedef struct _opaque_pthread_t *thread_t;
extern int pthread_create(thread_t *, const void *, void *(*)(void *), void *);
extern int pthread_join(thread_t, void **);
static _Atomic unsigned counter;

static void *increment(void *arg) {
    for (int i = 0; i < 10000; ++i) ++counter;
    return arg;
}

int main(void) {
    thread_t worker;
    void *result;
    if (pthread_create(&worker, 0, increment, &worker)) return 1;
    increment(0);
    if (pthread_join(worker, &result) || result != &worker) return 2;
    printf("C11 atomic count = %u\n", counter);
    return counter != 20000;
}
C
cat >"$work/unwind.cpp" <<'CPP'
extern "C" int printf(const char *, ...);
template<typename T> constexpr T square(T n) { return n * n; }
struct Scope {
    int &count;
    ~Scope() { ++count; }
};
static void raise_value(int &cleaned, int value) {
    Scope guard{cleaned};
    throw value;
}
int main(int argc, char **) {
    int *values = new int[argc + 1];
    values[argc] = square(12);
    int cleaned = 0, result = 0;
    try { raise_value(cleaned, values[argc]); } catch (int code) { result = code; }
    delete[] values;
    printf("C++ %ld caught %d with %d destructor call(s)\n", (long)__cplusplus, result, cleaned);
    return result != 144 || cleaned != 1;
}
CPP

run_mac "$prefix/bin/clang-23" --version
run_mac "$prefix/bin/ld64.lld" --version
compile -std=c11 -O2 count.c System.tbd -o count
run_mac "$work/count"
for standard in 17 20 23; do
    compile "-std=c++$standard" -O0 unwind.cpp System.tbd CXX.tbd -o "unwind$standard"
    run_mac "$work/unwind$standard"
done
echo 'int main(void) { return missing_value; }' >"$work/bad.c"
if run_mac "$prefix/bin/clang-23" -fsyntax-only bad.c 2>"$work/errors"; then
    echo 'Compiler accepted an undeclared identifier' >&2
    exit 1
else
    test "$?" -eq 1
fi
grep -F "error: use of undeclared identifier 'missing_value'" "$work/errors"
echo 'PASS compilation, linking, execution and diagnostics'
