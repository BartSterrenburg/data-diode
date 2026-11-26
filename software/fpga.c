#include "fpga.h"
#include "xil_io.h"
#include "xiltimer.h"
#define BASE 0x40000000U
uint32_t fpga_version(void) { return Xil_In32(BASE); }
uint32_t fpga_led(void) { return Xil_In32(BASE+12)&1; }
uint32_t fpga_sequence(void) { return Xil_In32(BASE+16); }
int fpga_set_led(unsigned value, uint32_t *sequence) {
 XTime start,now;
 uint32_t before=fpga_sequence();
 uint32_t rejected=Xil_In32(BASE+20);
 if(value>1 || fpga_version()!=0x20000) return -2;
 XTime_GetTime(&start);
 if (!(Xil_In32(BASE+8)&2)) return -3;
 Xil_Out32(BASE+4,value);
 do {
  uint32_t count=fpga_sequence();
  if (Xil_In32(BASE+20)!=rejected) return -3;
  if(count==before+1U && !(Xil_In32(BASE+8)&1) && fpga_led()==value) {
   *sequence=count; return 0;
  }
  XTime_GetTime(&now);
 } while(now-start < COUNTS_PER_SECOND/100); /* 10 ms */
 return -1;
}

uint32_t fpga_queue(void){return Xil_In32(BASE+36);}
uint32_t fpga_sent(void){return Xil_In32(BASE+40);}
uint32_t fpga_rejected(void){return Xil_In32(BASE+20);}
