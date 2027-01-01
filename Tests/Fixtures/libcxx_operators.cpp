// A program's own operator new and delete, as Unity's player has, replace
// libc++'s for libc++ itself too: what the program's inlined code makes,
// libc++'s own functions free, and the other way about. Blocks here carry a
// mark before them, which a block from another heap would lack.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <locale>
#include <new>
#include <sstream>
#include <string>

static constexpr uint64_t mark = 0x5065727279427578;
static unsigned long made, freed;

static void *make(size_t size) {
    auto *block = static_cast<uint64_t *>(malloc(size + 16));
    if (!block) abort();
    block[0] = mark;
    made++;
    return block + 2;
}

static void release(void *pointer) {
    if (!pointer) return;
    auto *block = static_cast<uint64_t *>(pointer) - 2;
    if (block[0] != mark) {
        puts("freed a block of another heap");
        fflush(stdout);
        _Exit(1);
    }
    block[0] = 0;
    freed++;
    free(block);
}

void *operator new(size_t size) { return make(size); }
void *operator new[](size_t size) { return make(size); }
void operator delete(void *pointer) noexcept { release(pointer); }
void operator delete[](void *pointer) noexcept { release(pointer); }
void operator delete(void *pointer, size_t) noexcept { release(pointer); }

int main() {
    // Made here, grown and freed by libc++'s append.
    std::string path(40, 'a');
    path.append("/a name long enough to need a larger buffer, and then some more");
    // Made by libc++, freed here.
    std::string number = std::to_string(1234567.5) + std::string(30, '0');
    std::ostringstream stream;
    for (int i = 0; i < 100; i++) stream << i << ' ';
    std::string text = stream.str();
    path.reserve(4096);
    path.shrink_to_fit();
    printf("%zu %zu %zu\n", path.size(), number.size(), text.size());

    unsigned long before = made;
    path.reserve(8192);
    puts(made > before ? "libc++ allocates with the program's operator new" : "libc++ has its own operator new");
    puts(freed > 0 ? "and frees with its operator delete" : "nothing was freed");
}
