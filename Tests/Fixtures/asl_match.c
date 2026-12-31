// Intel macOS, link libSystem. The host needs no log daemon.
#include <asl.h>
#include <stdint.h>
#include <string.h>

static void add(asl_object_t list, const char *sender, const char *text) {
    asl_object_t message = asl_new(ASL_TYPE_MSG);
    asl_set(message, "Sender", sender);
    asl_set(message, "Message", text);
    asl_append(list, message);
    asl_release(message);
}

static int has(asl_object_t message, const char *text) {
    const char *value = asl_get(message, "Message");
    return value && !strcmp(value, text);
}

// Console polls for ASLMessageID > lastID after the initial reverse page.
static int numeric_queries(void) {
    static const char *const ids[] = { "9", "10", "+009", "-1", "11x", " 12", "" };
    asl_object_t list = asl_new(ASL_TYPE_LIST);
    for (size_t i = 0; i < sizeof(ids) / sizeof(ids[0]); i++) {
        asl_object_t message = asl_new(ASL_TYPE_MSG);
        asl_set(message, "ASLMessageID", ids[i]);
        asl_append(list, message);
        asl_release(message);
    }
    asl_object_t query = asl_new(ASL_TYPE_QUERY);
    asl_set_query(query, "ASLMessageID", "9", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_GREATER);
    asl_object_t page = asl_search(list, query);
    if (asl_count(page) != 1 || asl_next(page) != asl_get_index(list, 1)) return 10;
    asl_release(page);
    asl_set_query(query, "ASLMessageID", "10", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_GREATER);
    if (asl_search(list, query)) return 11;
    asl_set_query(query, "ASLMessageID", "9", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_EQUAL);
    page = asl_search(list, query);
    if (asl_count(page) != 2) return 12;
    asl_release(page);
    asl_set_query(query, "ASLMessageID", "0", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_LESS_EQUAL);
    page = asl_search(list, query);
    if (asl_count(page) != 1 || asl_next(page) != asl_get_index(list, 3)) return 13;
    asl_release(page);
    asl_set_query(query, "ASLMessageID", "9x", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_LESS);
    if (asl_search(list, query)) return 14;
    asl_set_query(query, "ASLMessageID", "9", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_GREATER_EQUAL);
    page = asl_search(list, query);
    if (asl_count(page) != 3) return 15;
    asl_release(page);
    asl_set_query(query, "ASLMessageID", "9", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_NOT_EQUAL);
    page = asl_search(list, query);
    if (asl_count(page) != 5) return 16;
    asl_release(page);
    asl_set_query(query, "ASLMessageID", "9", ASL_QUERY_OP_NUMERIC | ASL_QUERY_OP_REGEX | ASL_QUERY_OP_EQUAL);
    if (asl_search(list, query)) return 17;
    asl_release(query);
    asl_release(list);
    return 0;
}

int main(void) {
    size_t last = SIZE_MAX;
    // Console initially requests the most recent records from the default store.
    if (asl_match(NULL, NULL, &last, SIZE_MAX, 50, 0, -1) || last != 0) return 1;
    asl_object_t list = asl_new(ASL_TYPE_LIST);
    add(list, "editor", "Café");
    add(list, "worker", "idle");
    add(list, "editor", "saved");
    asl_object_t queries = asl_new(ASL_TYPE_LIST);
    asl_object_t query = asl_new(ASL_TYPE_QUERY);
    asl_set_query(query, "Sender", "editor", ASL_QUERY_OP_EQUAL);
    asl_set_query(query, "Message", NULL, ASL_QUERY_OP_TRUE);
    asl_append(queries, query);
    asl_release(query);
    asl_object_t page = asl_match(list, queries, &last, SIZE_MAX, 1, 0, -1);
    if (last != 2 || asl_count(page) != 1 || !has(asl_next(page), "saved") || asl_next(page)) return 2;
    asl_release(page);
    page = asl_match(list, queries, &last, last - 1, 1, 0, -1);
    if (last != 0 || !has(asl_next(page), "Café")) return 3;
    asl_release(page);

    query = asl_new(ASL_TYPE_QUERY);
    asl_set_query(query, "Message", "missing", ASL_QUERY_OP_EQUAL);
    if (asl_match(list, query, &last, 0, 0, 0, 1) || last != 2) return 4;
    asl_set_query(query, "Message", "idle", ASL_QUERY_OP_EQUAL);
    asl_append(queries, query);
    asl_release(query);
    page = asl_match(list, queries, NULL, 0, 0, 0, 1);
    asl_release(queries);
    asl_release(list);
    if (asl_count(page) != 3 || !has(asl_next(page), "Café")) return 5;
    asl_object_t middle = asl_retain(asl_get_index(page, 1));
    if (!has(asl_next(page), "idle") || !has(asl_next(page), "saved") || asl_next(page)) return 6;
    asl_release(page);
    if (!has(middle, "idle") || asl_count(middle) != 2 || asl_key(middle, 2)) return 7;
    if (strcmp(asl_key(middle, 0), "Sender") || strcmp(asl_key(middle, 1), "Message")) return 8;
    asl_release(middle);

    asl_object_t client = asl_open("fixture", NULL, 0);
    asl_object_t empty = asl_search(client, NULL);
    if (asl_next(empty)) return 9;
    asl_release(empty);
    asl_close(client);
    return numeric_queries();
}
