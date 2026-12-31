// Intel macOS. Yield on both the initial thread and a Darwin pthread.
#include <pthread.h>

static void *worker(void *argument) {
    pthread_yield_np();
    return argument;
}

int main(void) {
    pthread_t thread;
    void *result;
    if (pthread_create(&thread, 0, worker, &thread)) return 1;
    pthread_yield_np();
    if (pthread_join(thread, &result)) return 2;
    return result != &thread;
}
