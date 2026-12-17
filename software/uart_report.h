#ifndef UART_REPORT_H
#define UART_REPORT_H
#include <stdint.h>

void uart_report_file(const char *name, const uint8_t *data, uint32_t size,
                      uint32_t crc, const uint8_t sha[32], int match,
                      int show_body, uint32_t body_limit);
#endif
