import sys, struct, os
from elftools.elf.elffile import ELFFile

targets = ["register_kprobe","unregister_kprobe","copy_from_kernel_nofault",
           "alt_cb_patch_nops","memset","_printk","__stack_chk_fail",
           "module_layout","memcpy","memmove","strlen","snprintf","scnprintf",
           "printk","kallsyms_lookup_name","copy_from_kernel_nofault","__kmalloc",
           "kfree","kmalloc_caches","_raw_spin_lock","_raw_spin_unlock"]

found = {}
allnames = {}
for f in sys.argv[1:]:
    try:
        fp = open(f,'rb'); ef = ELFFile(fp)
    except Exception as e:
        print("ERR", f, e); continue
    vm = ""
    mi = ef.get_section_by_name('.modinfo')
    if mi:
        for part in mi.data().split(b'\0'):
            if part.startswith(b'vermagic='):
                vm = part.decode('utf-8','replace')
    sec = ef.get_section_by_name('__versions')
    if sec is None:
        print(os.path.basename(f), "NO __versions", "vm=",vm); fp.close(); continue
    d = sec.data(); n = len(d)//64
    for i in range(n):
        crc = struct.unpack_from('<Q', d, i*64)[0]
        name = d[i*64+8:i*64+64].split(b'\0')[0].decode('utf-8','replace')
        if not name: continue
        allnames[name] = crc
        if name in targets:
            found.setdefault(name, []).append((crc, os.path.basename(f)))
    print("%-22s vm=%s recs=%d" % (os.path.basename(f), vm.split()[0] if vm else '?', n))
    fp.close()

print("=== target CRCs from device modules ===")
symvers = []
for t in targets:
    if t in found:
        crc, mod = found[t][0]
        print("0x%08x\t%s\t(module %s)" % (crc, t, mod))
        symvers.append("0x%08x\t%s\tvmlinux\tEXPORT_SYMBOL\t" % (crc, t))
    else:
        print("MISSING\t%s" % t)
print("total distinct imported names:", len(allnames))
print("=== symvers fragment ===")
for l in symvers: print(l)
