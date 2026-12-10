// Darwin entry points for libcurl's variadic functions.

#include "perry_wrapped.h"

#if defined(__aarch64__) && defined(__ELF__)

.text

// Each takes one argument after its option, through provider.c.
VARIADIC _curl_easy_setopt, perry_curl_easy_setopt_v, 2
VARIADIC _curl_easy_getinfo, perry_curl_easy_getinfo_v, 2
VARIADIC _curl_multi_setopt, perry_curl_multi_setopt_v, 2
VARIADIC _curl_share_setopt, perry_curl_share_setopt_v, 2

#endif

.section .note.GNU-stack, "", %progbits
