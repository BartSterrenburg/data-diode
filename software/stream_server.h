#ifndef STREAM_SERVER_H
#define STREAM_SERVER_H
#include <stdint.h>

int stream_server_start(void);
/* Blocks handed to the FPGA and blocks the FPGA refused. */
void stream_server_counts(uint32_t *sent, uint32_t *lost_count);

#endif
