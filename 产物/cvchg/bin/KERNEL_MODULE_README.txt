cvchg.ko 需针对 realme GT7(MediaTek MT6993) 内核树单独编译：
  DEVICE=gt7 KT=<GT7内核树> ./src/build.sh
详见 ../PORTING-GUIDE.md 与 tools/gt7-gen-symvers.sh。不要把一加13(SM8750)的 cvchg.ko 用于本机。
