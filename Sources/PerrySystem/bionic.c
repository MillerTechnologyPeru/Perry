// What glibc has and Bionic does not export, which Perry's thunks and Darwin code reach for by name. Bionic has
// some of these in later API levels, or as inline functions in its headers; this builds for API 28.

#ifdef __ANDROID__

#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <unwind.h>

void bcopy(const void *source, void *destination, size_t count) { memmove(destination, source, count); }

int getdtablesize(void) {
    struct rlimit limit;
    if (getrlimit(RLIMIT_NOFILE, &limit) != 0) return 1024;
    return limit.rlim_cur > INT_MAX ? INT_MAX : (int)limit.rlim_cur;
}

// The POSIX basename: it may change `path`, and returns a pointer into it, or "." for none.
char *__xpg_basename(char *path) {
    static char dot[] = ".";
    if (!path || !*path) return dot;
    size_t length = strlen(path);
    while (length > 1 && path[length - 1] == '/') path[--length] = '\0';
    if (length == 1 && path[0] == '/') return path;
    char *slash = strrchr(path, '/');
    return slash ? slash + 1 : path;
}

double exp10(double x) { return pow(10.0, x); }
float exp10f(float x) { return powf(10.0f, x); }

// The system may not let an app read /proc/loadavg: the loads are 0 then.
int getloadavg(double loads[], int count) {
    FILE *file = fopen("/proc/loadavg", "r");
    int read = 0;
    double values[3] = {0, 0, 0};
    if (file) {
        read = fscanf(file, "%lf %lf %lf", &values[0], &values[1], &values[2]);
        fclose(file);
    }
    for (int i = 0; i < count && i < 3; i++) loads[i] = i < read ? values[i] : 0;
    return read > 0 ? (read < count ? read : count) : -1;
}

// Bionic has no thread cancellation.
int pthread_cancel(pthread_t thread) {
    (void)thread;
    return ENOSYS;
}

// MARK: - ecvt and fcvt

// The digits of `value` without a decimal point, where it falls (`point`, digits before it) and its sign.
static char *convert(double value, int digits, int *point, int *negative, int after_point) {
    static _Thread_local char result[512];
    char text[512];
    *negative = signbit(value) != 0;
    value = fabs(value);
    if (digits < 0) digits = 0;
    if (digits > 300) digits = 300;
    if (!after_point) {
        // digits significant digits, from scientific notation.
        snprintf(text, sizeof text, "%.*e", digits > 0 ? digits - 1 : 0, value);
        char *exponent = strchr(text, 'e');
        int power = exponent ? atoi(exponent + 1) : 0;
        size_t count = 0;
        for (char *c = text; c < exponent && count < sizeof result - 1; c++)
            if (*c >= '0' && *c <= '9') result[count++] = *c;
        result[count] = '\0';
        *point = value == 0 ? 0 : power + 1;
        return result;
    }
    // digits after the decimal point.
    snprintf(text, sizeof text, "%.*f", digits, value);
    char *dot = strchr(text, '.');
    size_t whole = dot ? (size_t)(dot - text) : strlen(text);
    char *fraction = dot ? dot + 1 : text + strlen(text);
    if (whole == 1 && text[0] == '0') {
        size_t zeros = strspn(fraction, "0");
        *point = -(int)zeros;
        snprintf(result, sizeof result, "%s", fraction + zeros);
    } else {
        *point = (int)whole;
        snprintf(result, sizeof result, "%.*s%s", (int)whole, text, fraction);
    }
    return result;
}

char *ecvt(double value, int digits, int *point, int *negative) { return convert(value, digits, point, negative, 0); }
char *fcvt(double value, int digits, int *point, int *negative) { return convert(value, digits, point, negative, 1); }

// MARK: - backtrace

struct trace {
    void **array;
    int size;
    int count;
};

static _Unwind_Reason_Code trace_frame(struct _Unwind_Context *context, void *opaque) {
    struct trace *trace = opaque;
    if (trace->count >= trace->size) return _URC_END_OF_STACK;
    uintptr_t address = _Unwind_GetIP(context);
    if (address == 0) return _URC_END_OF_STACK;
    trace->array[trace->count++] = (void *)address;
    return _URC_NO_REASON;
}

int backtrace(void **array, int size) {
    struct trace trace = { array, size, 0 };
    if (size > 0) _Unwind_Backtrace(trace_frame, &trace);
    return trace.count;
}

// One allocation: the array of strings, then the strings, as glibc's is, to free with one free().
char **backtrace_symbols(void *const *array, int size) {
    if (size <= 0) return NULL;
    char text[512];
    size_t total = (size_t)size * sizeof(char *);
    for (int i = 0; i < size; i++) {
        Dl_info info;
        int ok = dladdr(array[i], &info);
        total += (size_t)snprintf(text, sizeof text, "%s(%s+0x%lx) [%p]", ok && info.dli_fname ? info.dli_fname : "?",
                                  ok && info.dli_sname ? info.dli_sname : "",
                                  ok && info.dli_saddr ? (unsigned long)((char *)array[i] - (char *)info.dli_saddr) : 0,
                                  array[i]) + 1;
    }
    char **result = malloc(total);
    if (!result) return NULL;
    char *cursor = (char *)(result + size);
    for (int i = 0; i < size; i++) {
        Dl_info info;
        int ok = dladdr(array[i], &info);
        result[i] = cursor;
        cursor += snprintf(cursor, total - (size_t)(cursor - (char *)result), "%s(%s+0x%lx) [%p]",
                           ok && info.dli_fname ? info.dli_fname : "?", ok && info.dli_sname ? info.dli_sname : "",
                           ok && info.dli_saddr ? (unsigned long)((char *)array[i] - (char *)info.dli_saddr) : 0,
                           array[i]) + 1;
    }
    return result;
}

#endif
