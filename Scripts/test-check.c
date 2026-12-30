// Build on macOS with the Intel Check package installed:
// clang -arch x86_64 test-check.c -o check-tests $(pkg-config --cflags --libs check)
// Run under Perry with no arguments for success or one argument for failure.
// Each invocation writes check.xml in the working directory.
#include <check.h>
#include <unistd.h>

static pid_t runner_pid;

START_TEST(isolated) {
    ck_assert_int_ne(getpid(), runner_pid);
}
END_TEST

START_TEST(doubling) {
    ck_assert_int_eq(_i * 2, _i + _i);
}
END_TEST

START_TEST(child_exit) {
    _exit(7);
}
END_TEST

START_TEST(deliberate_failure) {
    ck_assert_int_eq(6 * 7, 41);
}
END_TEST

int main(int argc, char **argv) {
    (void)argv;
    runner_pid = getpid();
    Suite *suite = suite_create("Intel");
    TCase *cases = tcase_create("Processes");
    suite_add_tcase(suite, cases);
    tcase_add_test(cases, isolated);
    tcase_add_loop_test(cases, doubling, 0, 4);
    tcase_add_exit_test(cases, child_exit, 7);
    if (argc > 1)
        tcase_add_test(cases, deliberate_failure);

    SRunner *runner = srunner_create(suite);
    srunner_set_fork_status(runner, CK_FORK);
    srunner_set_xml(runner, "check.xml");
    srunner_run_all(runner, CK_VERBOSE);
    int failed = srunner_ntests_failed(runner);
    srunner_free(runner);
    return failed ? 1 : 0;
}
