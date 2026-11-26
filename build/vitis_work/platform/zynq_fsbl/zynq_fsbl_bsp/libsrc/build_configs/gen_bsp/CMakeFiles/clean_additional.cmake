# Additional clean files
cmake_minimum_required(VERSION 3.16)

if("${CONFIG}" STREQUAL "" OR "${CONFIG}" STREQUAL "")
  file(REMOVE_RECURSE
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\diskio.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\ff.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\ffconf.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\sleep.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\xilffs.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\xilffs_config.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\xilrsa.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\xiltimer.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\include\\xtimer_config.h"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\lib\\libxilffs.a"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\lib\\libxilrsa.a"
  "U:\\build\\vitis_work\\platform\\zynq_fsbl\\zynq_fsbl_bsp\\lib\\libxiltimer.a"
  )
endif()
