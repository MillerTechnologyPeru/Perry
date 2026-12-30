// Intel macOS, link with libSystem. Firefox saves the current thread's
// disk policy before temporarily switching to IOPOL_THROTTLE.
int getiopolicy_np(int type, int scope);
int setiopolicy_np(int type, int scope, int policy);

int main(void) {
    int original = getiopolicy_np(0, 1);
    if (original < 0 || getiopolicy_np(0, 0) < 0) return 1;
    if (getiopolicy_np(-1, 1) != -1 || getiopolicy_np(0, -1) != -1) return 2;
    for (int policy = 0; policy <= 3; policy++) {
        if (setiopolicy_np(0, 1, policy)) return 3;
        if (getiopolicy_np(0, 1) != policy) return 4;
    }
    if (setiopolicy_np(0, 1, original)) return 5;
    return getiopolicy_np(0, 1) != original;
}
