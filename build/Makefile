obj-m := cvchg.o
# 避免部分 Kbuild 的 -Werror 把无害告警变致命；并抑制 fortify 生成 __memcpy（该符号本内核未导出）
ccflags-y += -Wno-error
ccflags-y += -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0
