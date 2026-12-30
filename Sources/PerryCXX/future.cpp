// A future gives up its reference even if waiting executes a deferred
// function that throws, or the stored exception is rethrown. Keep this
// unwind guard independent of the host standard library's future layout.
extern "C" void perry_future_consume(void *state, void (*copy)(void *), void (*release)(void *)) {
    struct Owner {
        void *state;
        void (*release)(void *);
        ~Owner() { release(state); }
    } owner{state, release};
    copy(state);
}
