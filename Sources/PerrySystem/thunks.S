// Assembly thunks between the Darwin arm64 ABI and glibc.

#if defined(__x86_64__) && defined(__ELF__)

// Darwin's x86_64 ABI is Linux's, variadic arguments and va_list included.

.macro PASSTHROUGH name, target
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    jmp \target@PLT
    .size \name, . - \name
.endm

// Puts the address of the va_list at 176(%rsp) in the argument register
// after the fixed arguments.
.macro VA_LIST_ARGUMENT nfixed
    .if \nfixed == 0
    leaq 176(%rsp), %rdi
    .elseif \nfixed == 1
    leaq 176(%rsp), %rsi
    .elseif \nfixed == 2
    leaq 176(%rsp), %rdx
    .elseif \nfixed == 3
    leaq 176(%rsp), %rcx
    .elseif \nfixed == 4
    leaq 176(%rsp), %r8
    .elseif \nfixed == 5
    leaq 176(%rsp), %r9
    .else
    .error "too many fixed arguments"
    .endif
.endm

// VARIADIC darwin_name, va_function, fixed_count
//
// Saves the argument registers and builds a va_list over them and the
// caller's stack, then calls the v* function with it.
.macro VARIADIC name, target, nfixed
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    pushq %rbp
    movq %rsp, %rbp
    subq $208, %rsp
    movq %rdi, 0(%rsp)
    movq %rsi, 8(%rsp)
    movq %rdx, 16(%rsp)
    movq %rcx, 24(%rsp)
    movq %r8, 32(%rsp)
    movq %r9, 40(%rsp)
    movups %xmm0, 48(%rsp)
    movups %xmm1, 64(%rsp)
    movups %xmm2, 80(%rsp)
    movups %xmm3, 96(%rsp)
    movups %xmm4, 112(%rsp)
    movups %xmm5, 128(%rsp)
    movups %xmm6, 144(%rsp)
    movups %xmm7, 160(%rsp)
    movl $(\nfixed * 8), 176(%rsp)      // gp_offset
    movl $48, 180(%rsp)                 // fp_offset
    leaq 16(%rbp), %rax
    movq %rax, 184(%rsp)                // overflow_arg_area
    movq %rsp, 192(%rsp)                // reg_save_area
    VA_LIST_ARGUMENT \nfixed
    call \target@PLT
    leave
    ret
    .size \name, . - \name
.endm

// VARIADIC_DARWIN darwin_name, darwin_va_function, fixed_count
//
// For a v* function that takes Darwin's va_list, which is Linux's here.
.macro VARIADIC_DARWIN name, target, nfixed
    VARIADIC \name, \target, \nfixed
.endm

#elif defined(__aarch64__) && defined(__ELF__)

// PASSTHROUGH darwin_name, glibc_name
//
// For functions whose Darwin and glibc ABIs are identical: a direct branch,
// so the Darwin symbol costs nothing over calling glibc.
.macro PASSTHROUGH name, target
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    b \target
    .size \name, . - \name
.endm

// VARIADIC darwin_name, va_function, fixed_count
//
// Apple's arm64 ABI passes every variadic argument on the stack in 8-byte
// slots, while AAPCS64 (Linux) starts them in registers. This thunk builds
// an AAPCS64 va_list whose register save areas are empty (gr_offs and
// vr_offs are 0), so va_arg reads every argument from the caller's stack,
// then calls the glibc v* function with the va_list as the next argument.
// A va_list is a 32-byte struct and is passed by reference.
.macro VARIADIC name, target, nfixed
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    stp x29, x30, [sp, #-48]!
    mov x29, sp
    add x9, sp, #48             // variadic arguments start at the caller's sp
    stp x9, xzr, [sp, #16]      // __stack, __gr_top
    stp xzr, xzr, [sp, #32]     // __vr_top, __gr_offs = 0, __vr_offs = 0
    add x\nfixed, sp, #16
    bl \target
    ldp x29, x30, [sp], #48
    ret
    .size \name, . - \name
.endm

// VARIADIC_DARWIN darwin_name, darwin_va_function, fixed_count
//
// For a v* function that takes Darwin's va_list, a pointer to the variadic
// arguments' slots: they start at the caller's sp, so that is passed as the
// next argument, and nothing is left to do after the call.
.macro VARIADIC_DARWIN name, target, nfixed
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    mov x\nfixed, sp
    b \target
    .size \name, . - \name
.endm

#endif

#if (defined(__aarch64__) || defined(__x86_64__)) && defined(__ELF__)

// The long double functions: long double is double on Darwin arm64, and on
// x86_64 the x87's 80 bits on both Darwin and Linux, passed the same way, so
// they go to glibc's double functions on arm64 and its own l ones on x86_64.
.macro LONG_DOUBLE name, double, long
#if defined(__x86_64__)
    PASSTHROUGH \name, \long
#else
    PASSTHROUGH \name, \double
#endif
.endm

.text

// MARK: - stdio
VARIADIC _printf, vprintf, 1
VARIADIC_DARWIN _fprintf, _vfprintf, 2
VARIADIC _dprintf, vdprintf, 2
VARIADIC _sprintf, perry_vsprintf, 2
VARIADIC _snprintf, perry_vsnprintf, 3
VARIADIC _snprintf_l, perry_vsnprintf_l, 4
VARIADIC _ioctl, perry_ioctl, 2
VARIADIC _asl_log, perry_asl_log, 4
VARIADIC _asprintf, vasprintf, 2
VARIADIC_DARWIN _asprintf_l, perry_darwin_vasprintf_l, 3
VARIADIC_DARWIN _sscanf_l, perry_darwin_vsscanf_l, 3
VARIADIC_DARWIN _swprintf, _vswprintf, 3
VARIADIC _scanf, vscanf, 1
VARIADIC_DARWIN _fscanf, _vfscanf, 2
VARIADIC _sscanf, vsscanf, 2
VARIADIC _swscanf, vswscanf, 2
VARIADIC ___sprintf_chk, perry_vsprintf_chk, 4
VARIADIC ___snprintf_chk, perry_vsnprintf_chk, 5
VARIADIC _syslog, vsyslog, 2

// The v* variants take a Darwin va_list (a plain pointer to stack slots)
// and are implemented in stdio.c.


// File descriptors, threads and sockets whose ABIs agree. Calls that take
// socket addresses or options are converted in sockets.c.
PASSTHROUGH _read, read
PASSTHROUGH _write, write
PASSTHROUGH _close, close
PASSTHROUGH _pread, pread
PASSTHROUGH _pwrite, pwrite
PASSTHROUGH _lseek, lseek
PASSTHROUGH _dup, dup
PASSTHROUGH _dup2, dup2
PASSTHROUGH _pipe, pipe
PASSTHROUGH _fsync, fsync
PASSTHROUGH _unlink, unlink
PASSTHROUGH _rmdir, rmdir
PASSTHROUGH _isatty, isatty
PASSTHROUGH _grantpt, grantpt
PASSTHROUGH _unlockpt, unlockpt
PASSTHROUGH _ptsname, ptsname
PASSTHROUGH _listen, listen
PASSTHROUGH _shutdown, shutdown
PASSTHROUGH _inet_addr, inet_addr
PASSTHROUGH _inet_ntoa, inet_ntoa
PASSTHROUGH _sched_yield, sched_yield
#if defined(__aarch64__)
// x86_64's are in pthread.c: its pthread_t differs from Darwin's.
PASSTHROUGH _pthread_create, pthread_create
PASSTHROUGH _pthread_join, pthread_join
PASSTHROUGH _pthread_detach, pthread_detach
PASSTHROUGH _pthread_self, pthread_self
PASSTHROUGH _pthread_equal, pthread_equal
#endif
PASSTHROUGH _pthread_attr_init, pthread_attr_init
PASSTHROUGH _pthread_attr_destroy, pthread_attr_destroy
PASSTHROUGH _access, perry_access
PASSTHROUGH _mkdir, mkdir
PASSTHROUGH _symlink, symlink
PASSTHROUGH _link, link
PASSTHROUGH _readlink, readlink
PASSTHROUGH _rename, perry_rename
PASSTHROUGH _truncate, truncate
PASSTHROUGH _ftruncate, ftruncate
PASSTHROUGH _chmod, chmod
PASSTHROUGH _fchmod, fchmod
PASSTHROUGH _chown, chown
PASSTHROUGH _fchown, fchown
PASSTHROUGH _lchown, lchown
PASSTHROUGH _mincore, mincore
PASSTHROUGH _chdir, chdir
PASSTHROUGH _fchdir, fchdir
PASSTHROUGH _getcwd, getcwd
PASSTHROUGH _umask, umask
PASSTHROUGH _time, time
PASSTHROUGH _nanosleep, nanosleep
PASSTHROUGH _gettimeofday, gettimeofday
PASSTHROUGH _munmap, munmap
PASSTHROUGH _mprotect, mprotect
PASSTHROUGH _mlock, mlock
PASSTHROUGH _munlock, munlock
PASSTHROUGH _arc4random, arc4random
PASSTHROUGH _arc4random_buf, arc4random_buf
PASSTHROUGH _arc4random_uniform, arc4random_uniform
PASSTHROUGH _getentropy, getentropy
PASSTHROUGH _flock, flock

// open, openat and fcntl are variadic on Darwin.
VARIADIC _open, perry_vopen, 2
VARIADIC _open_dprotected_np, perry_vopen_dprotected, 4
VARIADIC _openat, perry_vopenat, 3
VARIADIC _sem_open, perry_vsem_open, 2
VARIADIC _semctl, perry_vsemctl, 3
VARIADIC _fcntl, perry_vfcntl, 2

// __chkstk_darwin probes each page of a large stack frame, which Darwin
// needs below its guard pages; Linux grows stacks on its own. Its Mach-O
// name is ____chkstk_darwin; programs keep the size it is given (rax, x15).
    .globl ____chkstk_darwin
    .type ____chkstk_darwin, %function
    .globl ___chkstk_darwin
    .type ___chkstk_darwin, %function
    .p2align 2
____chkstk_darwin:
___chkstk_darwin:
    ret
    .size ____chkstk_darwin, . - ____chkstk_darwin
    .size ___chkstk_darwin, . - ___chkstk_darwin

PASSTHROUGH _puts, puts
PASSTHROUGH _putchar, putchar
PASSTHROUGH _getchar, getchar

// MARK: - string
PASSTHROUGH _strlen, strlen
PASSTHROUGH _strnlen, strnlen
PASSTHROUGH _strcmp, strcmp
PASSTHROUGH _strncmp, strncmp
PASSTHROUGH _strcasecmp, strcasecmp
PASSTHROUGH _strncasecmp, strncasecmp
// The C locale's; the locale argument is ignored.
PASSTHROUGH _strcasecmp_l, strcasecmp
PASSTHROUGH _strncasecmp_l, strncasecmp
PASSTHROUGH _strcpy, strcpy
PASSTHROUGH _strncpy, strncpy
PASSTHROUGH _strcat, strcat
PASSTHROUGH _strncat, strncat
PASSTHROUGH _strchr, strchr
PASSTHROUGH _strrchr, strrchr
PASSTHROUGH _strstr, strstr
PASSTHROUGH _strdup, strdup
PASSTHROUGH _wcsdup, wcsdup
PASSTHROUGH _strndup, strndup
PASSTHROUGH _strspn, strspn
PASSTHROUGH _strcspn, strcspn
PASSTHROUGH _strpbrk, strpbrk
PASSTHROUGH _strtok, strtok
PASSTHROUGH _strtok_r, strtok_r
PASSTHROUGH _memcpy, memcpy
PASSTHROUGH _memmove, memmove
PASSTHROUGH _memset, memset
PASSTHROUGH _memcmp, memcmp
PASSTHROUGH _memchr, memchr
PASSTHROUGH _strcasestr, strcasestr
PASSTHROUGH _writev, writev
PASSTHROUGH _readv, readv
PASSTHROUGH _preadv, preadv
PASSTHROUGH _pwritev, pwritev
PASSTHROUGH _drand48, drand48
PASSTHROUGH _srand48, srand48
PASSTHROUGH _lrand48, lrand48
PASSTHROUGH _mrand48, mrand48
PASSTHROUGH _wmemchr, wmemchr
PASSTHROUGH _wmemcpy, wmemcpy
PASSTHROUGH _wmemmove, wmemmove
PASSTHROUGH _wmemcmp, wmemcmp
PASSTHROUGH _wcslen, wcslen
PASSTHROUGH _wcwidth, wcwidth
PASSTHROUGH _wcscpy, wcscpy
PASSTHROUGH _wcsncpy, wcsncpy
PASSTHROUGH _wcscmp, wcscmp
PASSTHROUGH _wcsncmp, wcsncmp
PASSTHROUGH _wcschr, wcschr
PASSTHROUGH _wcsrchr, wcsrchr
PASSTHROUGH _wcstok, wcstok
PASSTHROUGH _wcscoll, wcscoll
PASSTHROUGH _wcsxfrm, wcsxfrm
PASSTHROUGH _wcsstr, wcsstr
#if defined(__ANDROID__) && defined(__aarch64__)
// Bionic's libc does not export bzero (its headers define it inline), so these call memset.
.macro BZERO name
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    mov x2, x1
    mov w1, wzr
    b memset
    .size \name, . - \name
.endm
BZERO _bzero
BZERO ___bzero
#else
PASSTHROUGH _bzero, bzero
PASSTHROUGH ___bzero, bzero
#endif
PASSTHROUGH ___memcpy_chk, __memcpy_chk
PASSTHROUGH ___memmove_chk, __memmove_chk
PASSTHROUGH ___memset_chk, __memset_chk
PASSTHROUGH ___strcpy_chk, __strcpy_chk
PASSTHROUGH ___strcat_chk, __strcat_chk
PASSTHROUGH ___strncpy_chk, __strncpy_chk
PASSTHROUGH ___strncat_chk, __strncat_chk

// MARK: - stdlib
PASSTHROUGH _free, free
PASSTHROUGH _getenv, getenv
PASSTHROUGH _setenv, setenv
PASSTHROUGH _unsetenv, unsetenv
PASSTHROUGH _atoi, atoi
PASSTHROUGH _atol, atol
PASSTHROUGH _atoll, atoll
PASSTHROUGH _atof, atof
PASSTHROUGH _strtol, strtol
PASSTHROUGH _strtoul, strtoul
PASSTHROUGH _strtoll, strtoll
PASSTHROUGH _strtoull, strtoull
// BSD's name for strtoull (u_quad_t is unsigned long long).
PASSTHROUGH _strtouq, strtoull
PASSTHROUGH _strtod, strtod
LONG_DOUBLE _strtold, strtod, strtold
LONG_DOUBLE _wcstold, wcstod, wcstold
PASSTHROUGH _catopen, catopen
PASSTHROUGH _catgets, catgets
PASSTHROUGH _catclose, catclose
PASSTHROUGH _strtof, strtof
// The C locale's; the locale argument is ignored. long double is double on
// Darwin arm64.
PASSTHROUGH _strtod_l, strtod
PASSTHROUGH _strtof_l, strtof
LONG_DOUBLE _strtold_l, strtod, strtold
PASSTHROUGH _abs, abs
PASSTHROUGH _labs, labs
PASSTHROUGH _llabs, llabs
PASSTHROUGH _qsort, qsort
PASSTHROUGH _bsearch, bsearch
// Binary search trees: glibc's take the same nodes, comparators and visit
// orders (preorder 0, postorder, endorder, leaf) as Darwin's.
PASSTHROUGH _tsearch, tsearch
PASSTHROUGH _tfind, tfind
PASSTHROUGH _tdelete, tdelete
PASSTHROUGH _twalk, twalk
PASSTHROUGH _rand, rand
PASSTHROUGH _srand, srand
PASSTHROUGH _random, random
PASSTHROUGH _srandom, srandom
// Keep state buffers with the same libc that supplies random and srandom.
PASSTHROUGH _initstate, initstate
PASSTHROUGH _setstate, setstate
PASSTHROUGH _abort, abort
PASSTHROUGH _exit, exit
PASSTHROUGH __exit, _exit
PASSTHROUGH __Exit, _Exit
PASSTHROUGH _atexit, atexit
PASSTHROUGH ___cxa_atexit, __cxa_atexit
PASSTHROUGH _stpcpy, stpcpy
PASSTHROUGH _stpncpy, stpncpy
PASSTHROUGH _strlcat, strlcat
PASSTHROUGH _strlcpy, strlcpy
PASSTHROUGH _strftime, strftime
PASSTHROUGH _wcsftime, wcsftime
PASSTHROUGH _localtime_r, localtime_r
PASSTHROUGH _modf, modf
PASSTHROUGH _logb, logb
PASSTHROUGH _scalbn, scalbn
PASSTHROUGH _cabs, cabs
PASSTHROUGH _getrusage, getrusage
PASSTHROUGH _times, times
PASSTHROUGH _utime, utime
PASSTHROUGH _utimes, utimes
PASSTHROUGH _mkstemp, mkstemp
PASSTHROUGH _mkdtemp, mkdtemp
PASSTHROUGH _mkstemps, mkstemps
PASSTHROUGH _mktemp, mktemp
PASSTHROUGH _memccpy, memccpy
PASSTHROUGH _pthread_atfork, pthread_atfork
PASSTHROUGH _getprotobyname, getprotobyname
// struct servent is glibc's layout; both read /etc/services.
PASSTHROUGH _getservbyname, getservbyname
PASSTHROUGH _getservbyport, getservbyport
PASSTHROUGH _fork, fork
// vfork as fork: the child gets its own copy, which is safe for what a
// vfork child may do (exec or _exit), where vfork itself shares the stack.
PASSTHROUGH _vfork, fork
PASSTHROUGH _div, div
PASSTHROUGH _ldiv, ldiv
PASSTHROUGH _ldexpf, ldexpf
PASSTHROUGH _wcscat, wcscat
PASSTHROUGH _gmtime_r, gmtime_r
PASSTHROUGH _basename, __xpg_basename
#if !defined(__x86_64__)
PASSTHROUGH _dirname, dirname
#endif
PASSTHROUGH _alarm, alarm
PASSTHROUGH _getdtablesize, getdtablesize
PASSTHROUGH _setuid, setuid
PASSTHROUGH _setgid, setgid
PASSTHROUGH _seteuid, seteuid
PASSTHROUGH _setegid, setegid
PASSTHROUGH _setreuid, setreuid
PASSTHROUGH _setregid, setregid
PASSTHROUGH _setsid, setsid
PASSTHROUGH _getsid, getsid
PASSTHROUGH _initgroups, initgroups
PASSTHROUGH _getpriority, getpriority
PASSTHROUGH _setpriority, setpriority
PASSTHROUGH _tcdrain, tcdrain
#if !defined(__x86_64__)
PASSTHROUGH _waitpid, waitpid
PASSTHROUGH _wait4, wait4
#endif
PASSTHROUGH _setpgid, setpgid
PASSTHROUGH _getloadavg, getloadavg
PASSTHROUGH _getdomainname, getdomainname
PASSTHROUGH _gethostname, gethostname
PASSTHROUGH _backtrace, backtrace
PASSTHROUGH _backtrace_symbols, backtrace_symbols
PASSTHROUGH _pthread_exit, pthread_exit
PASSTHROUGH __Unwind_Backtrace, _Unwind_Backtrace
PASSTHROUGH __Unwind_GetIP, _Unwind_GetIP
PASSTHROUGH __Unwind_Resume, _Unwind_Resume
PASSTHROUGH __Unwind_RaiseException, _Unwind_RaiseException
PASSTHROUGH __Unwind_Resume_or_Rethrow, _Unwind_Resume_or_Rethrow
PASSTHROUGH __Unwind_DeleteException, _Unwind_DeleteException
PASSTHROUGH __Unwind_ForcedUnwind, _Unwind_ForcedUnwind
PASSTHROUGH __Unwind_GetLanguageSpecificData, _Unwind_GetLanguageSpecificData
PASSTHROUGH __Unwind_GetRegionStart, _Unwind_GetRegionStart
PASSTHROUGH __Unwind_GetIPInfo, _Unwind_GetIPInfo
PASSTHROUGH __Unwind_SetIP, _Unwind_SetIP
PASSTHROUGH __Unwind_GetGR, _Unwind_GetGR
PASSTHROUGH __Unwind_SetGR, _Unwind_SetGR
PASSTHROUGH __Unwind_GetCFA, _Unwind_GetCFA
PASSTHROUGH __Unwind_GetDataRelBase, _Unwind_GetDataRelBase
PASSTHROUGH __Unwind_GetTextRelBase, _Unwind_GetTextRelBase
PASSTHROUGH __Unwind_FindEnclosingFunction, _Unwind_FindEnclosingFunction
PASSTHROUGH _acosf, acosf
PASSTHROUGH _atanf, atanf
PASSTHROUGH _frexp, frexp
PASSTHROUGH _ldexp, ldexp
PASSTHROUGH _log10f, log10f
PASSTHROUGH _lround, lround
PASSTHROUGH _lroundf, lroundf
PASSTHROUGH _lrint, lrint
PASSTHROUGH _lrintf, lrintf
PASSTHROUGH _llrint, llrint
PASSTHROUGH _llrintf, llrintf
PASSTHROUGH _modff, modff
PASSTHROUGH ___exp10f, exp10f
PASSTHROUGH ___exp10, exp10
PASSTHROUGH _bcopy, bcopy
PASSTHROUGH _swab, swab
PASSTHROUGH _difftime, difftime
PASSTHROUGH _localtime, localtime
PASSTHROUGH _gmtime, gmtime
PASSTHROUGH _mktime, mktime
PASSTHROUGH _remove, remove
PASSTHROUGH _system, system
PASSTHROUGH _fnmatch, fnmatch
PASSTHROUGH _inet_aton, inet_aton
PASSTHROUGH _gethostbyname, gethostbyname
PASSTHROUGH _gethostbyname2, gethostbyname2
PASSTHROUGH _gethostbyaddr, gethostbyaddr
PASSTHROUGH _wcstol, wcstol
PASSTHROUGH _wcstof, wcstof
PASSTHROUGH _wcstombs, wcstombs
PASSTHROUGH _mbstowcs, mbstowcs
PASSTHROUGH _ecvt, ecvt
PASSTHROUGH _fcvt, fcvt
#if defined(__aarch64__)
PASSTHROUGH _pthread_cancel, pthread_cancel
#endif

// MARK: - unistd

PASSTHROUGH _getpid, getpid
PASSTHROUGH _getppid, getppid
PASSTHROUGH _getpgrp, getpgrp
PASSTHROUGH _tcgetpgrp, tcgetpgrp
VARIADIC _execl, perry_vexecl, 2
PASSTHROUGH _getuid, getuid
PASSTHROUGH _geteuid, geteuid
PASSTHROUGH _getgid, getgid
PASSTHROUGH _getegid, getegid
PASSTHROUGH _sleep, sleep
PASSTHROUGH _usleep, usleep

// MARK: - math
PASSTHROUGH _sin, sin
PASSTHROUGH _cos, cos
PASSTHROUGH _tan, tan
PASSTHROUGH _asin, asin
PASSTHROUGH _acos, acos
PASSTHROUGH _atan, atan
PASSTHROUGH _atan2, atan2
PASSTHROUGH _sqrt, sqrt
PASSTHROUGH _pow, pow
PASSTHROUGH _exp, exp
PASSTHROUGH _log, log
PASSTHROUGH _log10, log10
PASSTHROUGH _floor, floor
PASSTHROUGH _ceil, ceil
PASSTHROUGH _round, round
PASSTHROUGH _rint, rint
PASSTHROUGH _rintf, rintf
PASSTHROUGH _nearbyint, nearbyint
PASSTHROUGH _nearbyintf, nearbyintf
PASSTHROUGH _trunc, trunc
PASSTHROUGH _truncf, truncf
PASSTHROUGH _fabs, fabs
PASSTHROUGH _fabsf, fabsf
PASSTHROUGH _fmax, fmax
PASSTHROUGH _fmaxf, fmaxf
PASSTHROUGH _fmin, fmin
PASSTHROUGH _fminf, fminf
PASSTHROUGH _fma, fma
PASSTHROUGH _fmaf, fmaf
PASSTHROUGH _fmod, fmod
PASSTHROUGH _sinf, sinf
PASSTHROUGH _cosf, cosf
PASSTHROUGH _tanf, tanf
PASSTHROUGH _atan2f, atan2f
PASSTHROUGH _sqrtf, sqrtf
PASSTHROUGH _powf, powf
PASSTHROUGH _expf, expf
PASSTHROUGH _logf, logf
PASSTHROUGH _floorf, floorf
PASSTHROUGH _ceilf, ceilf
PASSTHROUGH _roundf, roundf
PASSTHROUGH _fmodf, fmodf
PASSTHROUGH _exp2, exp2
PASSTHROUGH _log2, log2
PASSTHROUGH _remainder, remainder
PASSTHROUGH _remquo, remquo
PASSTHROUGH _lgamma_r, lgamma_r
PASSTHROUGH _jn, jn
PASSTHROUGH _yn, yn
PASSTHROUGH _asinf, asinf
PASSTHROUGH _acoshf, acoshf
PASSTHROUGH _asinhf, asinhf
PASSTHROUGH _atanhf, atanhf
PASSTHROUGH _coshf, coshf
PASSTHROUGH _sinhf, sinhf
PASSTHROUGH _tanhf, tanhf
PASSTHROUGH _cbrtf, cbrtf
PASSTHROUGH _copysign, copysign
PASSTHROUGH _copysignf, copysignf
PASSTHROUGH _erff, erff
PASSTHROUGH _erfcf, erfcf
PASSTHROUGH _exp2f, exp2f
PASSTHROUGH _expm1f, expm1f
PASSTHROUGH _log1pf, log1pf
PASSTHROUGH _log2f, log2f
PASSTHROUGH _logbf, logbf
PASSTHROUGH _fdimf, fdimf
PASSTHROUGH _hypotf, hypotf
PASSTHROUGH _nanf, nanf
PASSTHROUGH _nan, nan
PASSTHROUGH _nextafterf, nextafterf
PASSTHROUGH _remainderf, remainderf
PASSTHROUGH _remquof, remquof
PASSTHROUGH _lgammaf_r, lgammaf_r
PASSTHROUGH _tgammaf, tgammaf
PASSTHROUGH _nextafter, nextafter
LONG_DOUBLE _fmodl, fmod, fmodl
PASSTHROUGH _lgammal_r, lgamma_r
PASSTHROUGH _llround, llround
PASSTHROUGH _llroundf, llroundf
LONG_DOUBLE _llroundl, llround, llroundl
#if defined(__x86_64__)
// x86_64's long double is the x87's 80 bits on both, passed the same way.
PASSTHROUGH _fmal, fmal
#else
PASSTHROUGH _fmal, fma
#endif

// MARK: - compiler runtime
// 128-bit division, which Darwin's libSystem exports (compiler-rt's).
PASSTHROUGH ___divti3, __divti3
PASSTHROUGH ___modti3, __modti3
PASSTHROUGH ___udivti3, __udivti3
PASSTHROUGH ___umodti3, __umodti3

// MARK: - setjmp

// Darwin's arm64 jmp_buf is 192 bytes, glibc's 312, so glibc's setjmp
// would write past the app's buffer: the callee-saved registers, the frame
// and link registers, sp and d8-d15 are saved here in 168 of Darwin's 192.
// The signal mask is not saved or restored.
#if defined(__x86_64__)
// x86_64's jmp_buf is 148 bytes, glibc's 200: the same reasoning, in 72.
.macro SETJMP name
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    movq %rbx, 0(%rdi)
    movq %rbp, 8(%rdi)
    movq %r12, 16(%rdi)
    movq %r13, 24(%rdi)
    movq %r14, 32(%rdi)
    movq %r15, 40(%rdi)
    leaq 8(%rsp), %rdx
    movq %rdx, 48(%rdi)
    movq (%rsp), %rdx
    movq %rdx, 56(%rdi)
    stmxcsr 64(%rdi)
    fnstcw 68(%rdi)
    xorl %eax, %eax
    ret
    .size \name, . - \name
.endm

.macro LONGJMP name
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    movq 0(%rdi), %rbx
    movq 8(%rdi), %rbp
    movq 16(%rdi), %r12
    movq 24(%rdi), %r13
    movq 32(%rdi), %r14
    movq 40(%rdi), %r15
    movq 48(%rdi), %rsp
    movq 56(%rdi), %rdx
    ldmxcsr 64(%rdi)
    fldcw 68(%rdi)
    movl %esi, %eax
    testl %eax, %eax
    jnz 1f
    movl $1, %eax
1:  jmp *%rdx
    .size \name, . - \name
.endm
#else
.macro SETJMP name
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    stp x19, x20, [x0, #0]
    stp x21, x22, [x0, #16]
    stp x23, x24, [x0, #32]
    stp x25, x26, [x0, #48]
    stp x27, x28, [x0, #64]
    stp x29, x30, [x0, #80]
    mov x9, sp
    str x9, [x0, #96]
    stp d8, d9, [x0, #104]
    stp d10, d11, [x0, #120]
    stp d12, d13, [x0, #136]
    stp d14, d15, [x0, #152]
    mov w0, #0
    ret
    .size \name, . - \name
.endm

// Returns from the matching setjmp with the value, or 1 for 0.
.macro LONGJMP name
    .globl \name
    .type \name, %function
    .p2align 2
\name:
    ldp x19, x20, [x0, #0]
    ldp x21, x22, [x0, #16]
    ldp x23, x24, [x0, #32]
    ldp x25, x26, [x0, #48]
    ldp x27, x28, [x0, #64]
    ldp x29, x30, [x0, #80]
    ldr x9, [x0, #96]
    mov sp, x9
    ldp d8, d9, [x0, #104]
    ldp d10, d11, [x0, #120]
    ldp d12, d13, [x0, #136]
    ldp d14, d15, [x0, #152]
    cmp w1, #0
    csinc w0, w1, wzr, ne
    ret
    .size \name, . - \name
.endm
#endif

SETJMP _setjmp
SETJMP __setjmp
LONGJMP _longjmp
LONGJMP __longjmp
// sigsetjmp's buffer is setjmp's and one more int; the mask isn't kept.
SETJMP _sigsetjmp
LONGJMP _siglongjmp

// More of libc and libm, which Linux's have with the same ABI. Darwin's
// long double is double on arm64: its l functions are the double ones.
// nexttoward takes a long double second argument, which is a double too.
PASSTHROUGH _getgroups, getgroups
PASSTHROUGH _acosh, acosh
PASSTHROUGH _asinh, asinh
PASSTHROUGH _atanh, atanh
PASSTHROUGH _cbrt, cbrt
PASSTHROUGH _cosh, cosh
PASSTHROUGH _erf, erf
PASSTHROUGH _erfc, erfc
PASSTHROUGH _expm1, expm1
PASSTHROUGH _fdim, fdim
PASSTHROUGH _hypot, hypot
PASSTHROUGH _lgamma, lgamma
PASSTHROUGH _lgammaf, lgammaf
PASSTHROUGH _log1p, log1p
PASSTHROUGH _sinh, sinh
PASSTHROUGH _tanh, tanh
PASSTHROUGH _tgamma, tgamma
PASSTHROUGH _ilogb, ilogb
PASSTHROUGH _ilogbf, ilogbf
PASSTHROUGH _scalbln, scalbln
PASSTHROUGH _scalblnf, scalblnf
PASSTHROUGH _scalbnf, scalbnf
PASSTHROUGH _frexpf, frexpf
PASSTHROUGH _strcoll, strcoll
PASSTHROUGH _strxfrm, strxfrm
PASSTHROUGH _strsep, strsep
PASSTHROUGH _rand_r, rand_r
PASSTHROUGH _sync, sync
PASSTHROUGH _getwchar, getwchar
PASSTHROUGH _mblen, mblen
PASSTHROUGH _wctomb, wctomb
PASSTHROUGH _wcstod, wcstod
PASSTHROUGH _wcstoll, wcstoll
PASSTHROUGH _wcstoul, wcstoul
PASSTHROUGH _wcstoull, wcstoull
PASSTHROUGH _wmemset, wmemset
PASSTHROUGH _wctob, wctob
PASSTHROUGH _btowc, btowc
PASSTHROUGH _imaxabs, imaxabs
PASSTHROUGH _strtoimax, strtoimax
PASSTHROUGH _strtoumax, strtoumax
PASSTHROUGH _lldiv, lldiv
PASSTHROUGH _timegm, timegm
PASSTHROUGH _ctime, ctime
PASSTHROUGH _asctime, asctime
PASSTHROUGH _closelog, closelog
PASSTHROUGH _openlog, openlog
PASSTHROUGH _pause, pause
PASSTHROUGH _posix_madvise, posix_madvise
PASSTHROUGH _if_indextoname, if_indextoname
PASSTHROUGH _j0, j0
PASSTHROUGH _j1, j1
PASSTHROUGH _y0, y0
PASSTHROUGH _y1, y1
PASSTHROUGH _mbsrtowcs, mbsrtowcs
PASSTHROUGH _towctrans, towctrans
PASSTHROUGH _wctrans, wctrans
PASSTHROUGH _wctype, wctype
PASSTHROUGH _strptime, strptime
PASSTHROUGH _feclearexcept, feclearexcept
PASSTHROUGH _fetestexcept, fetestexcept
PASSTHROUGH _feraiseexcept, feraiseexcept
PASSTHROUGH _fegetround, fegetround
PASSTHROUGH _fesetround, fesetround
PASSTHROUGH _cabsf, cabsf
PASSTHROUGH _cacos, cacos
PASSTHROUGH _cacosf, cacosf
PASSTHROUGH _cacosh, cacosh
PASSTHROUGH _cacoshf, cacoshf
PASSTHROUGH _carg, carg
PASSTHROUGH _cargf, cargf
PASSTHROUGH _casin, casin
PASSTHROUGH _casinf, casinf
PASSTHROUGH _casinh, casinh
PASSTHROUGH _casinhf, casinhf
PASSTHROUGH _catan, catan
PASSTHROUGH _catanf, catanf
PASSTHROUGH _catanh, catanh
PASSTHROUGH _catanhf, catanhf
PASSTHROUGH _ccos, ccos
PASSTHROUGH _ccosf, ccosf
PASSTHROUGH _ccosh, ccosh
PASSTHROUGH _ccoshf, ccoshf
PASSTHROUGH _cexp, cexp
PASSTHROUGH _cexpf, cexpf
PASSTHROUGH _clog, clog
PASSTHROUGH _clogf, clogf
PASSTHROUGH _cpow, cpow
PASSTHROUGH _cpowf, cpowf
PASSTHROUGH _cproj, cproj
PASSTHROUGH _cprojf, cprojf
PASSTHROUGH _csin, csin
PASSTHROUGH _csinf, csinf
PASSTHROUGH _csinh, csinh
PASSTHROUGH _csinhf, csinhf
PASSTHROUGH _csqrt, csqrt
PASSTHROUGH _csqrtf, csqrtf
PASSTHROUGH _ctan, ctan
PASSTHROUGH _ctanf, ctanf
PASSTHROUGH _ctanh, ctanh
PASSTHROUGH _ctanhf, ctanhf
LONG_DOUBLE _acoshl, acosh, acoshl
LONG_DOUBLE _asinhl, asinh, asinhl
LONG_DOUBLE _atanhl, atanh, atanhl
LONG_DOUBLE _cbrtl, cbrt, cbrtl
LONG_DOUBLE _erfl, erf, erfl
LONG_DOUBLE _erfcl, erfc, erfcl
LONG_DOUBLE _expm1l, expm1, expm1l
LONG_DOUBLE _fdiml, fdim, fdiml
LONG_DOUBLE _lgammal, lgamma, lgammal
LONG_DOUBLE _log1pl, log1p, log1pl
LONG_DOUBLE _nanl, nan, nanl
LONG_DOUBLE _tgammal, tgamma, tgammal
LONG_DOUBLE _logbl, logb, logbl
LONG_DOUBLE _nextafterl, nextafter, nextafterl
LONG_DOUBLE _remainderl, remainder, remainderl
LONG_DOUBLE _remquol, remquo, remquol
LONG_DOUBLE _scalbnl, scalbn, scalbnl
LONG_DOUBLE _scalblnl, scalbln, scalblnl
LONG_DOUBLE _ilogbl, ilogb, ilogbl
LONG_DOUBLE _cabsl, cabs, cabsl
LONG_DOUBLE _cacosl, cacos, cacosl
LONG_DOUBLE _cacoshl, cacosh, cacoshl
LONG_DOUBLE _cargl, carg, cargl
LONG_DOUBLE _casinl, casin, casinl
LONG_DOUBLE _casinhl, casinh, casinhl
LONG_DOUBLE _catanl, catan, catanl
LONG_DOUBLE _catanhl, catanh, catanhl
LONG_DOUBLE _ccosl, ccos, ccosl
LONG_DOUBLE _ccoshl, ccosh, ccoshl
LONG_DOUBLE _cexpl, cexp, cexpl
LONG_DOUBLE _clogl, clog, clogl
LONG_DOUBLE _cpowl, cpow, cpowl
LONG_DOUBLE _cprojl, cproj, cprojl
LONG_DOUBLE _csinl, csin, csinl
LONG_DOUBLE _csinhl, csinh, csinhl
LONG_DOUBLE _csqrtl, csqrt, csqrtl
LONG_DOUBLE _ctanl, ctan, ctanl
LONG_DOUBLE _ctanhl, ctanh, ctanhl
LONG_DOUBLE _nexttoward, nextafter, nexttoward
LONG_DOUBLE _roundl, round, roundl
LONG_DOUBLE _floorl, floor, floorl
LONG_DOUBLE _ceill, ceil, ceill
LONG_DOUBLE _truncl, trunc, truncl
LONG_DOUBLE _rintl, rint, rintl
LONG_DOUBLE _nearbyintl, nearbyint, nearbyintl
LONG_DOUBLE _fabsl, fabs, fabsl
LONG_DOUBLE _sqrtl, sqrt, sqrtl
LONG_DOUBLE _sinl, sin, sinl
LONG_DOUBLE _cosl, cos, cosl
LONG_DOUBLE _tanl, tan, tanl
LONG_DOUBLE _asinl, asin, asinl
LONG_DOUBLE _acosl, acos, acosl
LONG_DOUBLE _atanl, atan, atanl
LONG_DOUBLE _atan2l, atan2, atan2l
LONG_DOUBLE _sinhl, sinh, sinhl
LONG_DOUBLE _coshl, cosh, coshl
LONG_DOUBLE _tanhl, tanh, tanhl
LONG_DOUBLE _expl, exp, expl
LONG_DOUBLE _exp2l, exp2, exp2l
LONG_DOUBLE _logl, log, logl
LONG_DOUBLE _log2l, log2, log2l
LONG_DOUBLE _log10l, log10, log10l
LONG_DOUBLE _powl, pow, powl
LONG_DOUBLE _hypotl, hypot, hypotl
LONG_DOUBLE _fmaxl, fmax, fmaxl
LONG_DOUBLE _fminl, fmin, fminl
LONG_DOUBLE _copysignl, copysign, copysignl
LONG_DOUBLE _ldexpl, ldexp, ldexpl
LONG_DOUBLE _frexpl, frexp, frexpl
LONG_DOUBLE _modfl, modf, modfl
LONG_DOUBLE _lroundl, lround, lroundl
LONG_DOUBLE _lrintl, lrint, lrintl
LONG_DOUBLE _llrintl, llrint, llrintl

#endif

.section .note.GNU-stack, "", %progbits
