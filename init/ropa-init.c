/*
 * ropa-init — RopaOS PID 1 (prototype, Stage 2)
 *
 * Responsibilities in this prototype:
 *   - mount core pseudo-filesystems (/proc, /sys, /dev, /run, /tmp, /dev/shm, /dev/pts)
 *   - set hostname and environment
 *   - print a hardware summary from /proc and /sys
 *   - run boot self-checks and a shell smoke test
 *   - start an interactive console shell (BusyBox sh)
 *   - power off cleanly on shell exit or signal
 *
 * Later stages add: LUKS2 unlock, dm-verity, A/B slot selection, switch_root,
 * recovery mode, Private Mode network isolation.
 *
 * Written in C11 and compiled as a static binary.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#define ROPAOS_VERSION "0.1.0-dev"
#define ROPAOS_BUILD_NAME "prototype"
#define ARRAY_LEN(a) (sizeof(a) / sizeof((a)[0]))

struct fs_mount {
    const char *source;
    const char *target;
    const char *fstype;
    unsigned long flags;
};

/* Order matters: /proc first, /dev before the console is reopened. */
static const struct fs_mount early_mounts[] = {
    { "proc", "/proc", "proc", 0 },
    { "sysfs", "/sys", "sysfs", 0 },
    { "devtmpfs", "/dev", "devtmpfs", MS_NOSUID },
    { "devpts", "/dev/pts", "devpts", MS_NOSUID | MS_NOEXEC },
    { "tmpfs", "/dev/shm", "tmpfs", MS_NOSUID | MS_NODEV },
    { "tmpfs", "/run", "tmpfs", MS_NOSUID | MS_NODEV },
    { "tmpfs", "/tmp", "tmpfs", MS_NOSUID | MS_NODEV },
};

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
    if (mount(m->source, m->target, m->fstype, m->flags, NULL) == 0)
        return 0;
    return errno == EBUSY ? 0 : errno;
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
            if (g_poweroff)
                ropa_poweroff();
            continue;
        }
        return -1;
    }
}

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

int main(void)
{
    struct sigaction sa;
    char cmdline[512] = "";
    int mount_err[ARRAY_LEN(early_mounts)];
    int failures;
    int console_fd;
    size_t i;

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_signal;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGUSR1, &sa, NULL);
    sigaction(SIGUSR2, &sa, NULL);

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
        puts("[ ropa-init ] Shell exited.");
        ropa_poweroff();
    }
}
