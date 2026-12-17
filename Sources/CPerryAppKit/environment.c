#include "CPerryAppKit.h"

extern char **environ;

char **perry_appkit_environment(void) {
    return environ;
}
