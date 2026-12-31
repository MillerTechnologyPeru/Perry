// Run in a disposable writable directory with libdb1-compat available.
#include <fcntl.h>
#include <ndbm.h>
#include <string.h>
#include <unistd.h>

static int equal(datum a, datum b) {
    return a.dptr && a.dsize == b.dsize && !memcmp(a.dptr, b.dptr, a.dsize);
}

int main(void) {
    char k1[] = {0, 1, 0, 2}, k2[] = {0, 1, 0, 3};
    char payload[] = {'a', 0, 'b', 0, 'c'};
    datum first = {k1, sizeof(k1)}, second = {k2, sizeof(k2)}, value = {payload, sizeof(payload)};
    DBM *db = dbm_open("records", O_CREAT | O_EXCL | O_RDWR, 0600);
    if (!db || dbm_dirfno(db) < 0) return 1;
    if (dbm_store(db, first, value, DBM_INSERT) != 0) return 2;
    if (dbm_store(db, first, second, DBM_INSERT) != 1) return 3;
    if (!equal(dbm_fetch(db, first), value)) return 4;
    if (dbm_store(db, first, second, DBM_REPLACE) != 0 ||
        dbm_store(db, second, value, DBM_INSERT) != 0) return 5;
    dbm_close(db);
    db = dbm_open("records", O_RDWR, 0);
    if (!db || !equal(dbm_fetch(db, first), second) || !equal(dbm_fetch(db, second), value)) return 6;
    int seen = 0;
    for (datum k = dbm_firstkey(db); k.dptr; k = dbm_nextkey(db)) {
        if (equal(k, first) && !(seen & 1)) seen |= 1;
        else if (equal(k, second) && !(seen & 2)) seen |= 2;
        else return 7;
    }
    if (seen != 3 || dbm_error(db)) return 8;
    if (dbm_delete(db, first) || dbm_fetch(db, first).dptr) return 9;
    dbm_close(db);
    db = dbm_open("records", O_RDONLY, 0);
    if (!db || dbm_fetch(db, first).dptr || !equal(dbm_fetch(db, second), value)) return 10;
    dbm_clearerr(db);
    if (dbm_error(db)) return 11;
    dbm_close(db);
    return unlink("records.db") != 0;
}
