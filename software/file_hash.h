#ifndef FILE_HASH_H
#define FILE_HASH_H
#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint32_t state[8];
    uint64_t bitlen;
    uint8_t data[64];
    size_t datalen;
} file_sha256_ctx;

void file_crc32_init(uint32_t *crc);
void file_crc32_update(uint32_t *crc, const void *data, size_t len);
uint32_t file_crc32_final(uint32_t crc);

void file_sha256_init(file_sha256_ctx *ctx);
void file_sha256_update(file_sha256_ctx *ctx, const void *data, size_t len);
void file_sha256_final(file_sha256_ctx *ctx, uint8_t out[32]);
#endif
