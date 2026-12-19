#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

struct kgsl_devinfo {
    unsigned int device_id;
    unsigned int chip_id;
    unsigned int mmu_enabled;
    unsigned long gmem_gpubaseaddr;
    unsigned int gpu_id;
    size_t gmem_sizebytes;
};

struct kgsl_version {
    unsigned int drv_major;
    unsigned int drv_minor;
    unsigned int dev_major;
    unsigned int dev_minor;
};

struct kgsl_ucode_version {
    unsigned int pfp;
    unsigned int pm4;
};

struct kgsl_device_getproperty {
    unsigned int type;
    void *value;
    size_t sizebytes;
};

struct kgsl_gpumem_alloc_id {
    unsigned int id;
    unsigned int flags;
    size_t size;
    size_t mmapsize;
    unsigned long gpuaddr;
    unsigned long __pad[2];
};

struct kgsl_gpumem_free_id {
    unsigned int id;
    unsigned int __pad;
};

struct kgsl_drawctxt_create {
    unsigned int flags;
    unsigned int drawctxt_id;
};

struct kgsl_drawctxt_destroy {
    unsigned int drawctxt_id;
};

struct kgsl_command_object {
    uint64_t offset;
    uint64_t gpuaddr;
    uint64_t size;
    unsigned int flags;
    unsigned int id;
};

struct kgsl_gpu_command {
    uint64_t flags;
    uint64_t cmdlist;
    unsigned int cmdsize;
    unsigned int numcmds;
    uint64_t objlist;
    unsigned int objsize;
    unsigned int numobjs;
    uint64_t synclist;
    unsigned int syncsize;
    unsigned int numsyncs;
    unsigned int context_id;
    unsigned int timestamp;
};

struct kgsl_device_waittimestamp_ctxtid {
    unsigned int context_id;
    unsigned int timestamp;
    unsigned int timeout;
};

#define KGSL_IOC_TYPE 0x09
#define IOCTL_KGSL_DEVICE_GETPROPERTY _IOWR(KGSL_IOC_TYPE, 0x2, struct kgsl_device_getproperty)
#define IOCTL_KGSL_DEVICE_WAITTIMESTAMP_CTXTID _IOW(KGSL_IOC_TYPE, 0x7, struct kgsl_device_waittimestamp_ctxtid)
#define IOCTL_KGSL_DRAWCTXT_CREATE _IOWR(KGSL_IOC_TYPE, 0x13, struct kgsl_drawctxt_create)
#define IOCTL_KGSL_DRAWCTXT_DESTROY _IOW(KGSL_IOC_TYPE, 0x14, struct kgsl_drawctxt_destroy)
#define IOCTL_KGSL_GPUMEM_ALLOC_ID _IOWR(KGSL_IOC_TYPE, 0x34, struct kgsl_gpumem_alloc_id)
#define IOCTL_KGSL_GPUMEM_FREE_ID _IOWR(KGSL_IOC_TYPE, 0x35, struct kgsl_gpumem_free_id)
#define IOCTL_KGSL_GPU_COMMAND _IOWR(KGSL_IOC_TYPE, 0x4A, struct kgsl_gpu_command)

#define KGSL_PROP_DEVICE_INFO 0x1
#define KGSL_PROP_VERSION 0x8
#define KGSL_PROP_UCODE_VERSION 0x15
#define KGSL_CONTEXT_NO_GMEM_ALLOC 0x00000002U
#define KGSL_CONTEXT_PREAMBLE 0x00000010U
#define KGSL_CONTEXT_PER_CONTEXT_TS 0x00000040U
#define KGSL_CONTEXT_USER_GENERATED_TS 0x00000080U
#define KGSL_CONTEXT_NO_FAULT_TOLERANCE 0x00000200U
#define KGSL_CONTEXT_TYPE_SHIFT 20
#define KGSL_CONTEXT_TYPE_VK 5U
#define KGSL_CMDLIST_IB 0x00000001U
#define KGSL_CMDBATCH_SUBMIT_IB_LIST 0x00000004U

static unsigned int odd_parity(unsigned int v) {
    return (__builtin_parity(v) ^ 1U) & 1U;
}

static uint32_t pkt7(uint32_t op, uint32_t cnt) {
    return 0x70000000U | (cnt & 0x3FFFU) | (odd_parity(cnt) << 15) |
           ((op & 0x7FU) << 16) | (odd_parity(op) << 23);
}

int main(void) {
    int fd = open("/dev/kgsl-3d0", O_RDWR);
    if (fd < 0) { perror("open"); return 1; }

    struct kgsl_devinfo info = {0};
    struct kgsl_version ver = {0};
    struct kgsl_ucode_version ucode = {0};
    struct kgsl_device_getproperty p = {KGSL_PROP_DEVICE_INFO, &info, sizeof(info)};
    if (ioctl(fd, IOCTL_KGSL_DEVICE_GETPROPERTY, &p) < 0) { perror("devinfo"); return 1; }
    p.type = KGSL_PROP_VERSION; p.value = &ver; p.sizebytes = sizeof(ver);
    ioctl(fd, IOCTL_KGSL_DEVICE_GETPROPERTY, &p);
    p.type = KGSL_PROP_UCODE_VERSION; p.value = &ucode; p.sizebytes = sizeof(ucode);
    ioctl(fd, IOCTL_KGSL_DEVICE_GETPROPERTY, &p);
    printf("Adreno chip_id=0x%08x drv=%u.%u ucode_pfp=0x%x gmem=%zu\n",
           info.chip_id, ver.drv_major, ver.drv_minor, ucode.pfp, info.gmem_sizebytes);

    struct kgsl_gpumem_alloc_id cmd_a = {.size = 4096};
    struct kgsl_gpumem_alloc_id out_a = {.size = 4096};
    if (ioctl(fd, IOCTL_KGSL_GPUMEM_ALLOC_ID, &cmd_a) < 0) { perror("alloc cmd"); return 1; }
    if (ioctl(fd, IOCTL_KGSL_GPUMEM_ALLOC_ID, &out_a) < 0) { perror("alloc out"); return 1; }

    uint32_t *cmd = mmap(NULL, cmd_a.mmapsize, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)cmd_a.id << 12);
    volatile uint32_t *out = mmap(NULL, out_a.mmapsize, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)out_a.id << 12);
    if (cmd == MAP_FAILED || out == MAP_FAILED) { perror("mmap"); return 1; }

    out[0] = 0x11111111U;
    out[1] = 0x22222222U;
    cmd[0] = pkt7(0x3d /* CP_MEM_WRITE */, 4);
    cmd[1] = (uint32_t)(out_a.gpuaddr & 0xFFFFFFFFULL);
    cmd[2] = (uint32_t)(out_a.gpuaddr >> 32);
    cmd[3] = 0xCAFEBABEU;
    cmd[4] = 0xDEADBEEFU;
    __sync_synchronize();

    struct kgsl_drawctxt_create ctx = {
        .flags = KGSL_CONTEXT_NO_GMEM_ALLOC | KGSL_CONTEXT_PREAMBLE | KGSL_CONTEXT_PER_CONTEXT_TS |
                 KGSL_CONTEXT_NO_FAULT_TOLERANCE | (KGSL_CONTEXT_TYPE_VK << KGSL_CONTEXT_TYPE_SHIFT),
    };
    if (ioctl(fd, IOCTL_KGSL_DRAWCTXT_CREATE, &ctx) < 0) { perror("drawctxt_create"); return 1; }

    struct kgsl_command_object objs[2] = {
        {.offset = 0, .gpuaddr = cmd_a.gpuaddr, .size = 5 * sizeof(uint32_t), .flags = KGSL_CMDLIST_IB, .id = cmd_a.id},
        {.offset = 0, .gpuaddr = out_a.gpuaddr, .size = 4096, .flags = 0x00000008U /* KGSL_OBJLIST_MEMOBJ */, .id = out_a.id},
    };
    struct kgsl_gpu_command gc = {
        .flags = KGSL_CMDBATCH_SUBMIT_IB_LIST,
        .cmdlist = (uint64_t)(uintptr_t)&objs[0],
        .cmdsize = sizeof(objs[0]),
        .numcmds = 1,
        .objlist = (uint64_t)(uintptr_t)&objs[1],
        .objsize = sizeof(objs[1]),
        .numobjs = 1,
        .context_id = ctx.drawctxt_id,
    };
    fprintf(stderr, "step 1: gpu_command\n");
    if (ioctl(fd, IOCTL_KGSL_GPU_COMMAND, &gc) < 0) { perror("gpu_command"); return 1; }
    fprintf(stderr, "step 2: waittimestamp ts=%u\n", gc.timestamp);

    struct kgsl_device_waittimestamp_ctxtid wt = {.context_id = ctx.drawctxt_id, .timestamp = gc.timestamp, .timeout = 2000};
    if (ioctl(fd, IOCTL_KGSL_DEVICE_WAITTIMESTAMP_CTXTID, &wt) < 0) { perror("waittimestamp"); return 1; }
    fprintf(stderr, "step 3: waited, reading out\n");

    int pass = (out[0] == 0xCAFEBABEU && out[1] == 0xDEADBEEFU);
    fprintf(stderr, "GPU hardware write result: out[0]=0x%08x out[1]=0x%08x (%s)\n",
            out[0], out[1], pass ? "PASS" : "FAIL");

    struct kgsl_drawctxt_destroy dctx = {ctx.drawctxt_id};
    ioctl(fd, IOCTL_KGSL_DRAWCTXT_DESTROY, &dctx);
    munmap((void *)cmd, cmd_a.mmapsize);
    munmap((void *)out, out_a.mmapsize);
    struct kgsl_gpumem_free_id fc = {cmd_a.id, 0}, fo = {out_a.id, 0};
    ioctl(fd, IOCTL_KGSL_GPUMEM_FREE_ID, &fc);
    ioctl(fd, IOCTL_KGSL_GPUMEM_FREE_ID, &fo);
    close(fd);
    return pass ? 0 : 1;
}
