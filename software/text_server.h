#ifndef TEXT_SERVER_H
#define TEXT_SERVER_H
#include <stdint.h>

int text_server_start(void);
/* Messages handed to the FPGA, lines dropped for length, lines the FPGA refused. */
void text_server_counts(uint32_t *sent, uint32_t *rejected, uint32_t *lost_count);

#endif
