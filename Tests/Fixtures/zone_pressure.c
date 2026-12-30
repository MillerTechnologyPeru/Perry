// Intel macOS, link with libSystem. Version 8 adds pressure_relief.
typedef unsigned long Size;
typedef struct Zone {
    void *prefix[13];
    unsigned version;
    void *memalign, *free_definite_size;
    Size (*pressure_relief)(struct Zone *, Size);
} Zone;
extern Size malloc_zone_pressure_relief(Zone *, Size);
extern void malloc_zone_register(Zone *);
extern void malloc_zone_unregister(Zone *);
static Size goals[3];
static unsigned calls;

static Size release(Zone *zone, Size goal) {
    if (calls < 3) goals[calls] = goal;
    calls++;
    return 64;
}

int main(void) {
    Zone a = { .version = 7, .pressure_relief = release }, b = { .version = 8 };
    if (malloc_zone_pressure_relief(&a, 16) || malloc_zone_pressure_relief(&b, 32) || calls) return 1;
    a.version = 8;
    b.pressure_relief = release;
    if (malloc_zone_pressure_relief(&a, 16) != 64 || calls != 1 || goals[0] != 16) return 2;
    malloc_zone_register(&a);
    malloc_zone_register(&b);
    calls = 0;
    if (malloc_zone_pressure_relief(0, 96) != 128 || calls != 2 || goals[0] != 96 || goals[1] != 32) return 3;
    calls = 0;
    if (malloc_zone_pressure_relief(0, 64) != 64 || calls != 1) return 4;
    calls = 0;
    if (malloc_zone_pressure_relief(0, 0) != 128 || calls != 2 || goals[0] || goals[1]) return 5;
    malloc_zone_unregister(&a);
    malloc_zone_unregister(&b);
    return 0;
}
