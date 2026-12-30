// Darwin x86_64 uses a long long contention word. A change in the high
// half alone must end a wait even if the notification has already passed.
typedef long long Word;
#define ATOMIC "PVKNS_17__cxx_atomic_implIxNS_22__cxx_atomic_base_implIxEEEE"
extern Word monitor(volatile Word *) __asm__("__ZNSt3__123__libcpp_atomic_monitorE" ATOMIC);
extern void wait_for(volatile Word *, Word) __asm__("__ZNSt3__120__libcpp_atomic_waitE" ATOMIC "x");
extern void notify_one(volatile Word *) __asm__("__ZNSt3__123__cxx_atomic_notify_oneE" ATOMIC);
extern void notify_all(volatile Word *) __asm__("__ZNSt3__123__cxx_atomic_notify_allE" ATOMIC);
extern int pthread_create(void **, void *, void *(*)(void *), void *);
extern int pthread_join(void *, void **);
extern int usleep(unsigned);

static Word word = 1LL << 40;

static void *signal_change(void *arg) {
    usleep(20000);
    __atomic_add_fetch(&word, 1LL << 40, __ATOMIC_RELEASE);
    if (arg) notify_all(&word);
    else notify_one(&word);
    return 0;
}

int main(void) {
    if (monitor(&word) != 1LL << 40) return 1;
    wait_for(&word, 0);
    for (int i = 0; i < 2; ++i) {
        void *thread;
        Word before = monitor(&word);
        if (pthread_create(&thread, 0, signal_change, i ? &thread : 0)) return 2;
        while (monitor(&word) == before) wait_for(&word, before);
        if (pthread_join(thread, 0)) return 3;
    }
    return monitor(&word) == 3LL << 40 ? 0 : 4;
}
