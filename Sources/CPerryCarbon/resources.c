// The Resource Manager: resource files read whole, their maps parsed, and
// resources given out as the Memory Manager's handles (CoreServices'). A
// file's resources are its resource fork's, which Linux keeps as an
// AppleDouble file beside it ("._name") when they were copied with the file;
// FSOpenResourceFile reads them from the data fork, as .rsrc files keep
// them. Files are searched from the current one back to the first opened,
// as the Resource Manager's chain goes.

#include "PerryCarbon.h"

#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
