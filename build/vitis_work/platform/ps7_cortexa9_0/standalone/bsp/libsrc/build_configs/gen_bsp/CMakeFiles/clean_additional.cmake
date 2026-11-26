# Additional clean files
cmake_minimum_required(VERSION 3.16)

if("${CONFIG}" STREQUAL "" OR "${CONFIG}" STREQUAL "")
  file(REMOVE_RECURSE
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\lwipopts.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\sleep.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\xemac_ieee_reg.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\xemacpsif_hw.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\xiltimer.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\xlwipconfig.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\include\\xtimer_config.h"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\lib\\liblwip220.a"
  "U:\\build\\vitis_work\\platform\\ps7_cortexa9_0\\standalone\\bsp\\lib\\libxiltimer.a"
  )
endif()
