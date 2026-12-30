// Intel macOS. A thread slot may still contain the all-ones sentinel.
#include <pthread.h>

int main(void) {
    pthread_t self = pthread_self();
    pthread_t unset = (pthread_t)-1;
    if (!pthread_equal(self, self)) return 1;
    if (pthread_equal(unset, self)) return 2;
    if (pthread_equal(self, unset)) return 3;
    if (!pthread_equal(unset, unset)) return 4;
    return 0;
}
