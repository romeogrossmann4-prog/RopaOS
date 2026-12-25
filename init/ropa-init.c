/*
 * ropa-init — RopaOS PID 1 (initramfs)
 *
 * Two build modes:
 *
 *   default (prototype): Stage 2/3.1 initramfs-only boot. Mounts early
 *   filesystems, prints hardware data and self-checks, runs the network
 *   script, starts a BusyBox shell and powers off on exit.
 *
 *   -DROPA_ROOTFS=1 (Stage 3.2 Milestone A): mounts the read-only SquashFS
 *   root image from the boot medium, builds a tmpfs overlay, moves the needed
 *   mounts into the new root, pivots the root and executes systemd as the
 *   final PID 1 (ADR-0007, ADR-0010). It never decides services and never
 *   runs beside systemd. On a root failure it prints markers and starts an
 *   emergency shell on the console.
 *
 * Written in C11 and compiled as a static binary (-Wall -Wextra -Werror).
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/loop.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef ROPA_ROOTFS
#define ROPA_ROOTFS 0
#endif

#ifndef ROPAOS_VERSION
#define ROPAOS_VERSION "0.1.0-dev"
#endif
#ifndef ROPAOS_BUILD_NAME
#define ROPAOS_BUILD_NAME "prototype"
#endif

#define ARRAY_LEN(a) (sizeof(a) / sizeof((a)[0]))
#define ROOT_MEDIA "/mnt/media"
#define ROOT_LOWER "/mnt/root"
#define ROOT_MERGED "/mnt/newroot"
#define ROOT_IMAGE_NAME "rootfs.squashfs"

struct fs_mount {
    const char *source;
    const char *target;
    const char *fstype;
    unsigned long flags;
    const char *data;
};

#if !ROPA_ROOTFS
/* Prototype order matters: /proc first, /dev before the console is reopened. */
static const struct fs_mount early_mounts[] = {
    { "proc", "/proc", "proc", 0, NULL },
    { "sysfs", "/sys", "sysfs", 0, NULL },
    { "devtmpfs", "/dev", "devtmpfs", MS_NOSUID, NULL },
    { "devpts", "/dev/pts", "devpts", MS_NOSUID | MS_NOEXEC, NULL },
    { "tmpfs", "/dev/shm", "tmpfs", MS_NOSUID | MS_NODEV, NULL },
    { "tmpfs", "/run", "tmpfs", MS_NOSUID | MS_NODEV, NULL },
    { "tmpfs", "/tmp", "tmpfs", MS_NOSUID | MS_NODEV, NULL },
};
#else
/* Rootfs-mode initramfs mounts. /dev/pts, /dev/shm, /run and /tmp are mounted
 * by systemd on the real root, so the initramfs does not move them. */
static const struct fs_mount initramfs_mounts[] = {
    { "proc", "/proc", "proc", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL },
    { "sysfs", "/sys", "sysfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL },
    { "devtmpfs", "/dev", "devtmpfs", MS_NOSUID | MS_NOEXEC, NULL },
    { "tmpfs", "/tmp", "tmpfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, "mode=1777" },
    { "tmpfs", "/overlay", "tmpfs", MS_NOSUID | MS_NODEV, "mode=0755,size=512M" },
};
#endif

static volatile sig_atomic_t g_poweroff = 0;

static void on_signal(int sig)
{
    (void)sig;
    g_poweroff = 1;
}

static void __attribute__((noreturn)) ropa_poweroff(void)
{
    puts("\n[ ropa-init ] Powering off.");
    fflush(stdout);
    sync();
    reboot(RB_POWER_OFF);
    reboot(RB_HALT_SYSTEM);
    for (;;)
        pause();
}

static int read_text(const char *path, char *buf, size_t size)
{
    int fd;
    ssize_t n;

    if (size == 0)
        return -1;
    fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    n = read(fd, buf, size - 1);
    close(fd);
    if (n < 0)
        return -1;
    buf[n] = '\0';
    return (int)n;
}

static void ensure_dir(const char *path)
{
    /* EEXIST is fine. A real failure is reported by the following mount. */
    (void)mkdir(path, 0755);
}

/* Returns 0 when mounted (EBUSY counts as already mounted), else the errno. */
static int mount_fs(const struct fs_mount *m)
{
    if (m->data != NULL) {
        if (mount(m->source, m->target, m->fstype, m->flags, m->data) == 0)
            return 0;
    } else {
        if (mount(m->source, m->target, m->fstype, m->flags, NULL) == 0)
            return 0;
    }
    return errno == EBUSY ? 0 : errno;
}

/* Reap any finished child so orphaned grandchildren never stay zombies. */
static void reap_children(void)
{
    int status;

    while (waitpid(-1, &status, WNOHANG) > 0)
        ;
}

static void on_sigchld(int sig)
{
    (void)sig;
    reap_children();
}

/* Wait for one child. Power off immediately if a shutdown signal arrives. */
static int wait_for_child(pid_t pid, int *status)
{
    *status = -1;
    for (;;) {
        pid_t r = waitpid(pid, status, 0);
        if (r == pid)
            return 0;
        if (r < 0 && errno == EINTR) {
            reap_children();
            if (g_poweroff)
                ropa_poweroff();
            continue;
        }
        return -1;
    }
}

#if !ROPA_ROOTFS
static void print_cpu(void)
{
    FILE *f = fopen("/proc/cpuinfo", "r");
    char line[256];
    char model[160] = "unknown";
    int logical = 0;

    if (f == NULL) {
        printf("  CPU      : unavailable\n");
        return;
    }
    while (fgets(line, sizeof(line), f) != NULL) {
        if (strncmp(line, "processor", 9) == 0) {
            logical++;
        } else if (strncmp(line, "model name", 10) == 0) {
            char *colon = strchr(line, ':');
            if (colon != NULL) {
                char *value = colon + 1;
                char *nl;
                while (*value == ' ' || *value == '\t')
                    value++;
                nl = strchr(value, '\n');
                if (nl != NULL)
                    *nl = '\0';
                snprintf(model, sizeof(model), "%s", value);
            }
        }
    }
    fclose(f);
    printf("  CPU      : %s (%d logical CPUs)\n", model, logical);
}

static void print_memory(void)
{
    char buf[4096];
    char *p;

    if (read_text("/proc/meminfo", buf, sizeof(buf)) < 0) {
        printf("  Memory   : unavailable\n");
        return;
    }
    p = strstr(buf, "MemTotal:");
    if (p != NULL) {
        unsigned long kb = strtoul(p + 9, NULL, 10);
        printf("  Memory   : %lu MiB total\n", kb / 1024);
    } else {
        printf("  Memory   : unavailable\n");
    }
}

static int count_entries(const char *path)
{
    DIR *d = opendir(path);
    struct dirent *de;
    int count = 0;

    if (d == NULL)
        return -1;
    while ((de = readdir(d)) != NULL) {
        if (de->d_name[0] != '.')
            count++;
    }
    closedir(d);
    return count;
}

static void print_disks(void)
{
    DIR *d = opendir("/sys/block");
    struct dirent *de;
    int count = 0;

    printf("  Disks    : ");
    if (d == NULL) {
        printf("unavailable\n");
        return;
    }
    while ((de = readdir(d)) != NULL) {
        if (de->d_name[0] == '.')
            continue;
        if (strncmp(de->d_name, "loop", 4) == 0 || strncmp(de->d_name, "ram", 3) == 0)
            continue;
        printf("%s ", de->d_name);
        count++;
    }
    closedir(d);
    if (count == 0)
        printf("none");
    printf("\n");
}

static void print_pci(void)
{
    int n = count_entries("/sys/bus/pci/devices");

    if (n < 0)
        printf("  PCI      : unavailable\n");
    else
        printf("  PCI      : %d device(s)\n", n);
}

static int run_self_checks(void)
{
    static const struct {
        const char *name;
        const char *path;
        int mode;
    } checks[] = {
        { "kernel release readable", "/proc/version", R_OK },
        { "sysfs present", "/sys/class", R_OK },
        { "console device", "/dev/console", R_OK | W_OK },
        { "shell installed", "/bin/sh", X_OK },
    };
    int failed = 0;
    size_t i;

    for (i = 0; i < ARRAY_LEN(checks); i++) {
        if (access(checks[i].path, checks[i].mode) == 0) {
            printf("[  OK  ] %s\n", checks[i].name);
        } else {
            printf("[ FAIL ] %s (%s)\n", checks[i].name, checks[i].path);
            failed++;
        }
    }
    return failed;
}

static void print_banner(void)
{
    printf("\n");
    printf("      ____              ___  ____\n");
    printf("     |  _ \\ ___  _ __   / _ \\/ ___|\n");
    printf("     | |_) / _ \\| '_ \\ | | | \\___ \\\n");
    printf("     |  _ < (_) | |_) || |_| |___) |\n");
    printf("     |_| \\_\\___/| .__/  \\___/|____/\n");
    printf("               |_|\n");
    printf("\n  RopaOS %s (%s)  |  GAMING WITHOUT LIMITS.\n\n",
           ROPAOS_VERSION, ROPAOS_BUILD_NAME);
}

/* Bring up the network during boot when an interface exists. The script has
 * bounded DHCP/DNS/connectivity waits and prints its own ROPAOS_NET_* markers.
 * A network problem must never stop the boot or the console shell. */
static void run_network_setup(void)
{
    const char *script = "/usr/sbin/ropos-net.sh";
    pid_t pid;
    int status;

    if (access(script, X_OK) != 0) {
        puts("[ WARN ] network setup script missing; network not configured");
        puts("ROPAOS_NET_RESULT=FAIL");
        return;
    }
    printf("\n[ ropa-init ] Network configuration\n");
    pid = fork();
    if (pid < 0) {
        printf("[ WARN ] network setup fork failed: %s\n", strerror(errno));
        puts("ROPAOS_NET_RESULT=FAIL");
        return;
    }
    if (pid == 0) {
        int devnull = open("/dev/null", O_RDONLY | O_CLOEXEC);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            if (devnull > STDERR_FILENO)
                close(devnull);
        }
        execl("/bin/sh", "sh", script, (char *)NULL);
        perror("exec ropos-net.sh");
        _exit(127);
    }
    if (wait_for_child(pid, &status) != 0 || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
        puts("[ WARN ] network setup reported a problem; boot continues");
}

/* Run a non-interactive BusyBox shell command to prove the userland works. */
static int run_shell_smoke_test(void)
{
    pid_t pid = fork();
    int status;

    if (pid < 0) {
        printf("[ FAIL ] shell smoke test fork: %s\n", strerror(errno));
        return -1;
    }
    if (pid == 0) {
        int devnull = open("/dev/null", O_RDONLY | O_CLOEXEC);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            if (devnull > STDERR_FILENO)
                close(devnull);
        }
        execl("/bin/sh", "sh", "-c",
              "echo ROPAOS_SHELL_OK; cat /etc/ropos-release", (char *)NULL);
        _exit(127);
    }
    if (wait_for_child(pid, &status) == 0 && WIFEXITED(status) && WEXITSTATUS(status) == 0) {
        puts("[  OK  ] Shell smoke test passed");
        puts("ROPAOS_SHELL_TEST_OK");
        return 0;
    }
    printf("[ FAIL ] Shell smoke test failed (status 0x%x)\n", (unsigned)status);
    puts("ROPAOS_SHELL_TEST_FAILED");
    return -1;
}
#endif /* !ROPA_ROOTFS */

#if ROPA_ROOTFS

/* Give the console to an emergency shell after a root failure. As PID 1 we
 * must not exit, so the shell is a child and poweroff follows its exit. */
static void __attribute__((noreturn)) emergency_shell(const char *reason)
{
    pid_t pid;
    int status;

    printf("ROPAOS_ROOT_FAIL reason=%s\n", reason);
    puts("Starting emergency shell on the console. Type 'exit' to power off.");
    fflush(stdout);
    pid = fork();
    if (pid == 0) {
        execl("/bin/sh", "sh", "-i", (char *)NULL);
        perror("exec emergency shell");
        _exit(127);
    }
    if (pid > 0) {
        puts("ROPAOS_EMERGENCY_SHELL_READY");
        fflush(stdout);
        (void)wait_for_child(pid, &status);
    }
    ropa_poweroff();
}

static int dir_exists(const char *path)
{
    struct stat st;

    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

/* Mount a candidate boot device read-only and look for the root image. */
static int probe_root_medium(const char *dev, char *image_path, size_t image_size)
{
    struct stat st;
    char candidate[PATH_MAX];

    if (access(dev, F_OK) != 0)
        return -1;
    if (mount(dev, ROOT_MEDIA, "iso9660", MS_RDONLY | MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL) != 0)
        return -1;
    if (snprintf(candidate, sizeof(candidate), "%s/%s", ROOT_MEDIA, ROOT_IMAGE_NAME) < (int)sizeof(candidate) &&
        stat(candidate, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 0) {
        snprintf(image_path, image_size, "%s", candidate);
        return 0;
    }
    (void)umount(ROOT_MEDIA);
    return -1;
}

static int find_root_image(char *image_path, size_t image_size, char *medium, size_t medium_size)
{
    static const char *candidates[] = {
        "/dev/sr0", "/dev/sr1", "/dev/cdrom",
        "/dev/vda", "/dev/sda", "/dev/sda1",
        "/dev/sdb", "/dev/sdb1",
        "/dev/nvme0n1", "/dev/nvme0n1p1",
    };
    size_t i;

    for (i = 0; i < ARRAY_LEN(candidates); i++) {
        if (probe_root_medium(candidates[i], image_path, image_size) == 0) {
            snprintf(medium, medium_size, "%s", candidates[i]);
            return 0;
        }
    }
    return -1;
}

/* Attach the SquashFS image file to a read-only, autoclear loop device. */
static int attach_loop(const char *image_path, char *loop_dev, size_t loop_dev_size)
{
    int ctl_fd, file_fd, loop_fd, n, i;
    struct loop_info64 info;

    ctl_fd = open("/dev/loop-control", O_RDWR | O_CLOEXEC);
    if (ctl_fd >= 0) {
        n = ioctl(ctl_fd, LOOP_CTL_GET_FREE);
        close(ctl_fd);
        if (n < 0)
            return -1;
    } else {
        /* Fallback: try the first eight loop devices directly. */
        n = -1;
        for (i = 0; i < 8; i++) {
            char path[32];
            snprintf(path, sizeof(path), "/dev/loop%d", i);
            if (access(path, F_OK) == 0) {
                n = i;
                break;
            }
        }
        if (n < 0)
            return -1;
    }
    snprintf(loop_dev, loop_dev_size, "/dev/loop%d", n);
    if (access(loop_dev, F_OK) != 0)
        return -1;

    file_fd = open(image_path, O_RDONLY | O_CLOEXEC);
    if (file_fd < 0)
        return -1;
    loop_fd = open(loop_dev, O_RDWR | O_CLOEXEC);
    if (loop_fd < 0) {
        close(file_fd);
        return -1;
    }
    if (ioctl(loop_fd, LOOP_SET_FD, file_fd) != 0) {
        close(loop_fd);
        close(file_fd);
        return -1;
    }
    memset(&info, 0, sizeof(info));
    info.lo_flags = LO_FLAGS_READ_ONLY | LO_FLAGS_AUTOCLEAR;
    strncpy((char *)info.lo_file_name, image_path, LO_NAME_SIZE - 1);
    if (ioctl(loop_fd, LOOP_SET_STATUS64, &info) != 0) {
        (void)ioctl(loop_fd, LOOP_CLR_FD, 0);
        close(loop_fd);
        close(file_fd);
        return -1;
    }
    close(loop_fd);
    close(file_fd);
    return 0;
}

static void mount_root_filesystem(void)
{
    char image_path[PATH_MAX];
    char medium[64];
    char loop_dev[32];
    char opts[PATH_MAX * 2];
    size_t i;
    int err = 0;

    puts("ROPAOS_INIT_START mode=rootfs");
    for (i = 0; i < ARRAY_LEN(initramfs_mounts); i++) {
        ensure_dir(initramfs_mounts[i].target);
        if (strcmp(initramfs_mounts[i].target, "/tmp") == 0)
            (void)chmod("/tmp", 01777);
        err = mount_fs(&initramfs_mounts[i]);
        if (err != 0) {
            printf("ROPAOS_INIT_MOUNT_FAIL target=%s errno=%d\n",
                   initramfs_mounts[i].target, err);
            emergency_shell("initramfs_mount");
        }
        printf("ROPAOS_INIT_MOUNT_OK fstype=%s target=%s\n",
               initramfs_mounts[i].fstype, initramfs_mounts[i].target);
    }

    ensure_dir(ROOT_MEDIA);
    ensure_dir(ROOT_LOWER);
    ensure_dir(ROOT_MERGED);
    ensure_dir("/overlay/upper");
    ensure_dir("/overlay/work");

    if (find_root_image(image_path, sizeof(image_path), medium, sizeof(medium)) != 0) {
        puts("ROPAOS_ROOT_IMAGE_FAIL no ISO9660 medium with " ROOT_IMAGE_NAME);
        emergency_shell("root_image_not_found");
    }
    printf("ROPAOS_ROOT_IMAGE_OK medium=%s image=%s\n", medium, image_path);

    if (attach_loop(image_path, loop_dev, sizeof(loop_dev)) != 0) {
        printf("ROPAOS_ROOT_LOOP_FAIL image=%s errno=%d\n", image_path, errno);
        emergency_shell("loop_setup");
    }
    if (mount(loop_dev, ROOT_LOWER, "squashfs",
              MS_RDONLY | MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL) != 0) {
        printf("ROPAOS_ROOT_LOWER_FAIL device=%s errno=%d\n", loop_dev, errno);
        emergency_shell("squashfs_mount");
    }
    printf("ROPAOS_ROOT_LOWER_OK device=%s fstype=squashfs flags=ro,nosuid,nodev,noexec\n",
           loop_dev);

    if (snprintf(opts, sizeof(opts), "lowerdir=%s,upperdir=/overlay/upper,workdir=/overlay/work",
                 ROOT_LOWER) >= (int)sizeof(opts)) {
        emergency_shell("overlay_options");
    }
    if (mount("overlay", ROOT_MERGED, "overlay", MS_NOSUID | MS_NODEV, opts) != 0) {
        printf("ROPAOS_ROOT_OVERLAY_FAIL errno=%d\n", errno);
        emergency_shell("overlay_mount");
    }
    puts("ROPAOS_ROOT_OVERLAY_OK lower=squashfs upper=tmpfs flags=nosuid,nodev");

    if (access(ROOT_MERGED "/usr/lib/systemd/systemd", X_OK) != 0) {
        puts("ROPAOS_ROOT_VALIDATE_FAIL missing=/usr/lib/systemd/systemd");
        emergency_shell("no_systemd");
    }
    if (access(ROOT_MERGED "/etc/os-release", R_OK) != 0) {
        puts("ROPAOS_ROOT_VALIDATE_FAIL missing=/etc/os-release");
        emergency_shell("no_os_release");
    }
    puts("ROPAOS_ROOT_VALIDATE_OK systemd=/usr/lib/systemd/systemd os_release=yes");

    /* Move /dev, /proc and /sys to the new root. systemd mounts /run,
     * /dev/pts, /dev/shm and /tmp itself. */
    {
        static const struct {
            const char *src;
            const char *dst;
        } moves[] = {
            { "/dev", ROOT_MERGED "/dev" },
            { "/proc", ROOT_MERGED "/proc" },
            { "/sys", ROOT_MERGED "/sys" },
        };
        for (i = 0; i < ARRAY_LEN(moves); i++) {
            if (!dir_exists(moves[i].dst)) {
                ensure_dir(moves[i].dst);
            }
            if (mount(moves[i].src, moves[i].dst, NULL, MS_MOVE, NULL) != 0) {
                printf("ROPAOS_ROOT_MOVE_FAIL src=%s errno=%d\n", moves[i].src, errno);
                emergency_shell("mount_move");
            }
        }
    }
    puts("ROPAOS_ROOT_MOVE_OK mounts=/dev,/proc,/sys");
    fflush(stdout);
}

static void __attribute__((noreturn)) exec_systemd(void)
{
    char *const argv[] = { (char *)"systemd", NULL };
    char *const envp[] = {
        (char *)"PATH=/usr/sbin:/usr/bin:/sbin:/bin",
        (char *)"HOME=/root",
        (char *)"TERM=linux",
        NULL
    };
    int err;

    if (chdir(ROOT_MERGED) != 0) {
        printf("ROPAOS_ROOT_HANDOFF_FAIL chdir errno=%d\n", errno);
        emergency_shell("chdir_newroot");
    }
    ensure_dir(".oldroot");
    /* Pivot to the merged root and detach the initramfs root. Overlay keeps
     * its references to the lower SquashFS and upper tmpfs. */
    if (syscall(SYS_pivot_root, ".", ".oldroot") != 0) {
        err = errno;
        printf("ROPAOS_ROOT_PIVOT_FAIL errno=%d\n", err);
        /* Fallback for environments where pivot_root is restricted. */
        if (mount(".", "/", NULL, MS_MOVE, NULL) != 0) {
            printf("ROPAOS_ROOT_HANDOFF_FAIL errno=%d\n", errno);
            emergency_shell("pivot_root");
        }
        if (chroot(".") != 0) {
            printf("ROPAOS_ROOT_HANDOFF_FAIL chroot errno=%d\n", errno);
            emergency_shell("chroot");
        }
    } else {
        (void)umount2("/.oldroot", MNT_DETACH);
    }
    if (chdir("/") != 0) {
        printf("ROPAOS_ROOT_HANDOFF_FAIL chdir_root errno=%d\n", errno);
        emergency_shell("chdir_root");
    }
    puts("ROPAOS_ROOT_HANDOFF systemd=/usr/lib/systemd/systemd");
    fflush(stdout);
    if (execve("/usr/lib/systemd/systemd", argv, envp) != 0) {
        printf("ROPAOS_ROOT_HANDOFF_FAIL exec systemd errno=%d\n", errno);
        emergency_shell("exec_systemd");
    }
    __builtin_unreachable();
}
#endif /* ROPA_ROOTFS */

int main(void)
{
    struct sigaction sa;
    char cmdline[512] = "";
#if !ROPA_ROOTFS
    int mount_err[ARRAY_LEN(early_mounts)];
    int failures;
    int console_fd;
    size_t i;
#endif

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_signal;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGUSR1, &sa, NULL);
    sigaction(SIGUSR2, &sa, NULL);

    /* Reap all children. PID 1 must never leave a zombie. */
    memset(&sa, 0, sizeof(sa));
    sa.sa_flags = SA_NOCLDSTOP;
    sa.sa_handler = on_sigchld;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGCHLD, &sa, NULL);

#if ROPA_ROOTFS
    {
        int console_fd;

        /* Mount the minimum set for root discovery and console output. */
        ensure_dir("/dev");
        ensure_dir("/proc");
        ensure_dir("/sys");
        (void)mount("devtmpfs", "/dev", "devtmpfs", MS_NOSUID | MS_NOEXEC, NULL);
        (void)mount("proc", "/proc", "proc", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
        (void)mount("sysfs", "/sys", "sysfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
        console_fd = open("/dev/console", O_RDWR | O_CLOEXEC);
        if (console_fd >= 0) {
            dup2(console_fd, STDIN_FILENO);
            dup2(console_fd, STDOUT_FILENO);
            dup2(console_fd, STDERR_FILENO);
            if (console_fd > STDERR_FILENO)
                close(console_fd);
        }
        setvbuf(stdout, NULL, _IONBF, 0);
        setvbuf(stderr, NULL, _IONBF, 0);
        if (sethostname("ropos", 5) != 0)
            printf("[ WARN ] sethostname failed: %s\n", strerror(errno));
        setenv("PATH", "/bin:/sbin:/usr/bin:/usr/sbin", 1);
        setenv("HOME", "/root", 1);
        setenv("TERM", "linux", 1);
        printf("\n[ ropa-init ] RopaOS initramfs starting as PID %d\n", (int)getpid());
        if (read_text("/proc/cmdline", cmdline, sizeof(cmdline)) > 0) {
            char *nl = strchr(cmdline, '\n');
            if (nl != NULL)
                *nl = '\0';
            printf("[ ropa-init ] Kernel command line: %s\n", cmdline);
        }
        mount_root_filesystem();
        exec_systemd();
    }
#else
    /* Prototype path. Keep Stage 2/3.1 behavior and markers. */
    /* Mount early filesystems. Results are printed after the console is reopened. */
    for (i = 0; i < ARRAY_LEN(early_mounts); i++) {
        ensure_dir(early_mounts[i].target);
        mount_err[i] = mount_fs(&early_mounts[i]);
    }

    /* Reopen the console on the real /dev/console before printing anything.
     * The stdio inherited from the kernel did not reach the serial console,
     * so all user-visible output starts after this point. */
    console_fd = open("/dev/console", O_RDWR | O_CLOEXEC);
    if (console_fd >= 0) {
        dup2(console_fd, STDIN_FILENO);
        dup2(console_fd, STDOUT_FILENO);
        dup2(console_fd, STDERR_FILENO);
        if (console_fd > STDERR_FILENO)
            close(console_fd);
    }
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);

    print_banner();
    printf("[ ropa-init ] RopaOS early userspace starting as PID %d\n", (int)getpid());
    for (i = 0; i < ARRAY_LEN(early_mounts); i++) {
        if (mount_err[i] == 0)
            printf("[  OK  ] Mounted %s on %s\n", early_mounts[i].fstype, early_mounts[i].target);
        else
            printf("[ WARN ] mount %s on %s failed: %s\n", early_mounts[i].fstype,
                   early_mounts[i].target, strerror(mount_err[i]));
    }

    if (sethostname("ropos", 5) != 0)
        printf("[ WARN ] sethostname failed: %s\n", strerror(errno));
    setenv("PATH", "/bin:/sbin:/usr/bin:/usr/sbin", 1);
    setenv("HOME", "/root", 1);
    setenv("TERM", "linux", 1);
    setenv("HOSTNAME", "ropos", 1);
    setenv("PS1", "ropa:\\w# ", 1);

    if (read_text("/proc/cmdline", cmdline, sizeof(cmdline)) > 0) {
        char *nl = strchr(cmdline, '\n');
        if (nl != NULL)
            *nl = '\0';
        printf("[ ropa-init ] Kernel command line: %s\n", cmdline);
    }

    printf("\n[ ropa-init ] Hardware summary\n");
    print_cpu();
    print_memory();
    print_pci();
    print_disks();

    printf("\n[ ropa-init ] Boot self-checks\n");
    failures = run_self_checks();
    if (failures == 0) {
        puts("[  OK  ] All prototype self-checks passed");
        puts("ROPAOS_BOOT_OK");
        (void)run_shell_smoke_test();
    } else {
        printf("[ FAIL ] %d self-check(s) failed\n", failures);
        puts("ROPAOS_BOOT_FAILED");
    }

    run_network_setup();

    if (strstr(cmdline, "ropos.selftest=1") != NULL) {
        puts(failures == 0 ? "ROPAOS_SELFTEST=PASS" : "ROPAOS_SELFTEST=FAIL");
        ropa_poweroff();
    }

    printf("\nStarting console shell. Type 'exit' or 'poweroff -f' to power off.\n\n");
    puts("ROPAOS_SHELL_READY");
    /* Short pause so a serial test client can attach before the shell reads. */
    sleep(1);

    for (;;) {
        pid_t pid = fork();
        int status;

        if (pid < 0) {
            printf("[ ropa-init ] fork failed: %s\n", strerror(errno));
            sleep(1);
            continue;
        }
        if (pid == 0) {
            /* Shell keeps the console stdio set up above. No controlling TTY is
             * assigned yet; full job control arrives with the real session
             * manager in a later stage. */
            execl("/bin/sh", "sh", "-i", (char *)NULL);
            perror("exec /bin/sh");
            _exit(127);
        }
        if (g_poweroff)
            ropa_poweroff();
        (void)wait_for_child(pid, &status);
        reap_children();
        puts("[ ropa-init ] Shell exited.");
        ropa_poweroff();
    }
#endif
    return 0;
}
