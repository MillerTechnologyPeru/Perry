// Intel macOS, link Accelerate. Query the alignment before allocating pixel storage.
#include <Accelerate/Accelerate.h>
#include <stdlib.h>

int main(void) {
    vImage_Buffer image = {0};
    image.data = &image;
    vImage_Error alignment = vImageBuffer_Init(&image, 3, 5, 32, kvImageNoAllocate);
    if (image.data || image.width != 5 || image.height != 3 || image.rowBytes < 20) return 1;
    if (alignment < (vImage_Error)sizeof(void *) || (alignment & (alignment - 1))) return 2;
    if (posix_memalign(&image.data, alignment, image.rowBytes * image.height)) return 3;
    free(image.data);
    vImage_Buffer owned = {0};
    if (vImageBuffer_Init(&owned, 3, 5, 32, kvImageNoFlags) || !owned.data) return 4;
    free(owned.data);
    return 0;
}
