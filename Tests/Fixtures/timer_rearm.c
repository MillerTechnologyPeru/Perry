// A repeating timer can choose a new deadline while handling a tick.
extern double CFAbsoluteTimeGetCurrent(void);
extern void *CFRunLoopGetCurrent(void);
extern void *kCFRunLoopDefaultMode;
extern void *CFRunLoopTimerCreate(void *, double, double, unsigned long, long,
                                  void (*)(void *, void *), void *);
extern void CFRunLoopTimerSetNextFireDate(void *, double);
extern void CFRunLoopTimerInvalidate(void *);
extern void CFRunLoopAddTimer(void *, void *, void *);
extern int CFRunLoopRunInMode(void *, double, unsigned char);
extern void CFRelease(void *);

static int fires;

static void tick(void *timer, void *info) {
    if (++fires == 1)
        CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + 0.01);
    else
        CFRunLoopTimerInvalidate(timer);
}

int main(void) {
    void *timer = CFRunLoopTimerCreate(0, CFAbsoluteTimeGetCurrent() + 0.005,
                                       2.0, 0, 0, tick, 0);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.2, 0);
    CFRelease(timer);
    return fires == 2 ? 0 : 1;
}
