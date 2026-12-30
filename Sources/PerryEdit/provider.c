#include "PerryEdit.h"
#include "perry_interface.h"
#include "perry_wrapped.h"

#include <stdio.h>
#include <string.h>

static perry_wrapped_library edit = PERRY_WRAPPED_SONAME("libedit.so.2");

// A client such as CPython assigns Darwin FILE pointers before preparing
// the terminal. Keep those assignments out of the host library's globals.
static FILE *input, *output;
static FILE *(*host_stream)(FILE *);

__attribute__((visibility("default")))
void perry_provider_startup(const perry_startup_info *info) {
    if (info->version >= 2 && info->lookup_symbol)
        host_stream = info->lookup_symbol("/usr/lib/libSystem.B.dylib", "perry_stdio_stream");
}

static void sync_streams(void) {
    FILE **in = perry_wrapped_symbol(&edit, "_rl_instream", NULL);
    FILE **out = perry_wrapped_symbol(&edit, "_rl_outstream", NULL);
    if (in) *in = input && host_stream ? host_stream(input) : stdin;
    if (out) *out = output && host_stream ? host_stream(output) : stdout;
}

static int initialize(void) {
    int (*function)(void) = perry_wrapped_symbol(&edit, "_rl_initialize", NULL);
    sync_streams();
    return function();
}

static void prepare(int meta) {
    void (*function)(int) = perry_wrapped_symbol(&edit, "_rl_prep_terminal", NULL);
    sync_streams();
    function(meta);
}

static char *read_line(const char *prompt) {
    char *(*function)(const char *) = perry_wrapped_symbol(&edit, "_readline", NULL);
    sync_streams();
    return function(prompt);
}

static void install(const char *prompt, void (*callback)(char *)) {
    void (*function)(const char *, void (*)(char *)) =
        perry_wrapped_symbol(&edit, "_rl_callback_handler_install", NULL);
    sync_streams();
    function(prompt, callback);
}

__attribute__((visibility("default")))
void *perry_provider_symbol(const char *name) {
    // Exclude the native el_* API, which takes FILEs and variadic arguments.
    static const char *const allowed[] = {
        "add_history", "append_history", "clear_history", "history_get", "history_get_history_state",
        "history_length", "history_truncate_file", "read_history", "remove_history", "replace_history_entry",
        "using_history", "write_history", "emacs_meta_keymap", "readline",
        "rl_attempted_completion_function", "rl_attempted_completion_over", "rl_basic_word_break_characters",
        "rl_bind_key", "rl_bind_key_in_map", "rl_callback_handler_install", "rl_callback_handler_remove",
        "rl_callback_read_char", "rl_cleanup_after_signal", "rl_complete", "rl_completer_word_break_characters",
        "rl_completion_append_character", "rl_completion_display_matches_hook", "rl_completion_matches",
        "rl_completion_type", "rl_free_line_state", "rl_initialize", "rl_insert", "rl_insert_text",
        "rl_instream", "rl_library_version", "rl_line_buffer", "rl_outstream", "rl_parse_and_bind",
        "rl_pre_input_hook", "rl_prep_terminal", "rl_read_init_file", "rl_readline_name",
        "rl_readline_version", "rl_redisplay", "rl_startup_hook", "rl_variable_bind", NULL
    };
    void *symbol = perry_wrapped_symbol(&edit, name, allowed);
    if (!symbol) return NULL;
    if (!strcmp(name, "_rl_instream")) return &input;
    if (!strcmp(name, "_rl_outstream")) return &output;
    if (!strcmp(name, "_rl_initialize")) return initialize;
    if (!strcmp(name, "_rl_prep_terminal")) return prepare;
    if (!strcmp(name, "_readline")) return read_line;
    if (!strcmp(name, "_rl_callback_handler_install")) return install;
    return symbol;
}
