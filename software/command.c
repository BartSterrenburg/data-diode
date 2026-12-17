#include "command.h"
#include "fpga.h"
#include "text_server.h"
#include "stream_server.h"
#include <stdio.h>
#include <string.h>
void command_execute(const char *line,char *reply,size_t capacity) {
 uint32_t sequence;
 if (!strcmp(line,"LED 0") || !strcmp(line,"LED 1")) {
  unsigned v=(unsigned)(line[4]-'0');
  int rc=fpga_set_led(v,&sequence);
  if(rc==0) snprintf(reply,capacity,"OK LED %u\n",(unsigned)fpga_led());
  else snprintf(reply,capacity,"ERR FPGA_%s\n",rc==-1?"TIMEOUT":rc==-3?"QUEUE_NOT_READY":"VERSION");
 } else if (!strcmp(line,"STATUS")) {
  snprintf(reply,capacity,"OK STATUS LED %u SEQ %lu VERSION %08lx\n",
   (unsigned)fpga_led(),(unsigned long)fpga_sequence(),(unsigned long)fpga_version());
 } else if (!strcmp(line,"TXSTATUS")) {
  snprintf(reply,capacity,"OK TX QUEUE %lu SENT %lu REJECTED %lu\n",(unsigned long)fpga_queue(),(unsigned long)fpga_sent(),(unsigned long)fpga_rejected());
 } else if (!strcmp(line,"TEXTSTATUS")) {
  uint32_t sent,rejected,lost;
  text_server_counts(&sent,&rejected,&lost);
  snprintf(reply,capacity,"OK TEXT FORWARDED %lu TOO_LONG %lu DROPPED %lu SENT %lu\n",(unsigned long)sent,(unsigned long)rejected,(unsigned long)lost,(unsigned long)fpga_text_sent());
 } else if (!strcmp(line,"STREAMSTATUS")) {
  uint32_t sent,lost;
  stream_server_counts(&sent,&lost);
  snprintf(reply,capacity,"OK STREAM FORWARDED %lu DROPPED %lu SENT %lu\n",(unsigned long)sent,(unsigned long)lost,(unsigned long)fpga_text_sent());
 } else snprintf(reply,capacity,"ERR COMMAND\n");
}
