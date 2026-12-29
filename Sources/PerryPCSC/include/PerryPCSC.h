#pragma once

#include <stdint.h>

int32_t _SCardEstablishContext(uint32_t scope, const void *reserved1, const void *reserved2, int32_t *context);
int32_t _SCardIsValidContext(int32_t context);
int32_t _SCardReleaseContext(int32_t context);
int32_t _SCardListReaders(int32_t context, const char *groups, char *readers, uint32_t *length);
