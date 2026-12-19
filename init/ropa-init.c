/*
 * ropa-init — RopaOS PID 1 (prototype, Stage 2)
 *
 * Responsibilities in this prototype:
 *   - mount core pseudo-filesystems (/proc, /sys, /dev, /run, /tmp, /dev/shm, /dev/pts)
 *   - set hostname and environment
 *   - print a hardware summary from /proc and /sys
 *   - run boot self-checks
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
#define MAX_MOUNT_LOG 12

static volatile sig_atomic_t g_poweroff = 0;
static char g_mount_log[MAX_MOUNT_LOG][96];
static int g_mount_log_count = 0;

static void on_signal(int sig)
{
    (void)sig;
    g_poweroff = 1;
}

static void ropa_poweroff(void)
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
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t n;

    if (fd < 0) {
        return -1;
    }
    n = read(fd, buf, size - 1);
    close(fd);
    if (n < 0) {
        return -1;
    }
    buf[n] = '\0';
    return (int)n;
}

static int ensure_dir(const char *path)
{
    if (mkdir(path, 0755) == 0 || errno == EEXIST) {
        return 0;
    }
    return -1;
}

/* Messages are queued until the console is reopened, so nothing is lost. */
static void queue_mount_log(const char *line)
{
    if (g_mount_log_count < MAX_MOUNT_LOG) {
        snprintf(g_mount_log[g_mount_log_count], sizeof(g_mount_log[0]), "%s", line);
        g_mount_log_count++;
    }
}

static int mount_one(const char *source, const char *target, const char *fstype,
                     unsigned long flags)
{
    char line[96];

    if (mount(source, target, fstype, flags, NULL) != 0) {
        if (errno == EBUSY) {
            snprintf(line, sizeof(line), "[  OK  ] %s already mounted on %s", fstype, target);
            queue_mount_log(line);
            return 0;
        }
        snprintf(line, sizeof(line), "[ WARN ] mount %s on %s failed: %s",
                 fstype, target, strerror(errno));
        queue_mount_log(line);
        return -1;
    }
    snprintf(line, sizeof(line), "[  OK  ] Mounted %s on %s", fstype, target);
    queue_mount_log(line);
    return 0;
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

    if (d == NULL) {
        return -1;
    }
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
    int failed = 0;
    struct {
        const char *name;
        const char *path;
        int mode;
    } checks[] = {
        { "kernel release readable", "/proc/version", R_OK },
        { "sysfs present", "/sys/class", R_OK },
        { "console device", "/dev/console", R_OK | W_OK },
        { "shell installed", "/bin/sh", X_OK },
    };
    size_t i;

    for (i = 0; i < sizeof(checks) / sizeof(checks[0]); i++) {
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

/* Run a non-interactive BusyBox shell command to prove the userland works. */
static int run_shell_smoke_test(void)
{
    pid_t pid = fork();
    int status = 0;

    if (pid < 0) {
        printf("[ FAIL ] shell smoke test fork: %s\n", strerror(errno));
        return -1;
    }
    if (pid == 0) {
        int devnull = open("/dev/null", O_RDONLY);
        if (devnull >= 0)
            dup2(devnull, STDIN_FILENO);
        execl("/bin/sh", "sh", "-c",
              "echo ROPAOS_SHELL_OK; cat /etc/ropos-release", (char *)NULL);
        _exit(127);
    }
    for (;;) {
        pid_t r = waitpid(pid, &status, 0);
        if (r == pid)
            break;
        if (r < 0 && errno == EINTR) {
            if (g_poweroff)
                ropa_poweroff();
            continue;
        }
        break;
    }
    if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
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
    int failures;
    int console_fd;
    int i;

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_signal;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGUSR1, &sa, NULL);
    sigaction(SIGUSR2, &sa, NULL);

    /* Core filesystems. Order matters: /proc first, /dev before console reopen. */
    ensure_dir("/proc");
    mount_one("proc", "/proc", "proc", 0);
    ensure_dir("/sys");
    mount_one("sysfs", "/sys", "sysfs", 0);
    ensure_dir("/dev");
    mount_one("devtmpfs", "/dev", "devtmpfs", MS_NOSUID);
    ensure_dir("/dev/pts");
    mount_one("devpts", "/dev/pts", "devpts", MS_NOSUID | MS_NOEXEC);
    ensure_dir("/dev/shm");
    mount_one("tmpfs", "/dev/shm", "tmpfs", MS_NOSUID | MS_NODEV);
    ensure_dir("/run");
    mount_one("tmpfs", "/run", "tmpfs", MS_NOSUID | MS_NODEV);
    ensure_dir("/tmp");
    mount_one("tmpfs", "/tmp", "tmpfs", MS_NOSUID | MS_NODEV);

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
    for (i = 0; i < g_mount_log_count; i++)
        puts(g_mount_log[i]);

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
    } else {
        printf("[ FAIL ] %d self-check(s) failed\n", failures);
        puts("ROPAOS_BOOT_FAILED");
    }

    if (failures == 0)
        (void)run_shell_smoke_test();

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
        for (;;) {
            pid_t r = waitpid(pid, &status, 0);
            if (r == pid)
                break;
            if (r < 0 && errno == EINTR) {
                if (g_poweroff)
                    ropa_poweroff();
                continue;
            }
            break;
        }
        if (g_poweroff)
            ropa_poweroff();
        puts("[ ropa-init ] Shell exited.");
        ropa_poweroff();
    }
}
