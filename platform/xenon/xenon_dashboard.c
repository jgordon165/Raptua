/* Where Quit goes on the Xbox 360: exit commands, tried in order.
 *
 *   launch <path>   start that .xex in place of Raptua: Aurora's default.xex,
 *                   or any homebrew (unsigned) .xex while the console's
 *                   patches (BadUpdate / FreeMyXe) are in place. If the file
 *                   isn't there the next command is tried.
 *   back            go back to whatever started Raptua (Aurora, say): at
 *                   start-up Raptua asks the console which title that was
 *                   and finds its .xex on the drives by its title ID, any
 *                   name, any folder ("aurora" means the same)
 *   dashboard       end the title: the console goes to its default dashboard
 *
 * With no command that works, it's the default dashboard.
 *
 * The commands come from Raptua's command line if whatever started it gave
 * one, else from dashboard.txt in the raptua folder:
 *
 *   raptua.xex --exit "launch Usb0:\Aurora\default.xex; dashboard"
 *   (--exit may be given more than once, and --exit=... works too)
 *
 *   dashboard.txt: one command per line ("#" starts a comment); a line with
 *   just a path is "launch" that path, as the file used to be.
 *
 * Paths may use the drive names people know from Aurora and file managers,
 * which become the kernel's device paths:
 *   Usb0: .. Usb2:   \Device\Mass0 .. \Device\Mass2   (USB sticks and drives)
 *   Hdd:, Hdd1:      \Device\Harddisk0\Partition1      (the hard drive)
 *   game:            the raptua folder itself
 * and a path already starting with "\Device\" is used as written. Either
 * slash works. */
#include "xenon_platform.h"

#include <ctype.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>

#include "xex_header.h"

static const struct { const char *drive, *device; } drives[] = {
    { "usb0:", "\\Device\\Mass0" },
    { "usb1:", "\\Device\\Mass1" },
    { "usb2:", "\\Device\\Mass2" },
    { "hdd1:", "\\Device\\Harddisk0\\Partition1" },
    { "hdd:", "\\Device\\Harddisk0\\Partition1" },
    { "game:", "game:" },
};

static int starts_with_nocase(const char *s, const char *prefix)
{
    for (; *prefix; ++s, ++prefix)
        if (tolower((unsigned char)*s) != *prefix) return 0;
    return 1;
}

int xp_dashboard_map(const char *in, char *out, size_t out_bytes)
{
    size_t i, n;
    const char *rest = NULL, *device = NULL;
    char *p;
    if (!in || !*in || out_bytes < 2) return 0;
    for (i = 0; i < sizeof drives / sizeof drives[0]; ++i) {
        if (starts_with_nocase(in, drives[i].drive)) {
            device = drives[i].device;
            rest = in + strlen(drives[i].drive);
            break;
        }
    }
    if (!device) {
        if (!starts_with_nocase(in, "\\device\\") && !starts_with_nocase(in, "/device/")) return 0;
        device = "";
        rest = in;
    }
    if (*device)   /* a drive name: its device, one separator, the rest */
        while (*rest == '\\' || *rest == '/') ++rest;
    n = (size_t)snprintf(out, out_bytes, "%s%s%s", device, *device ? "\\" : "", rest);
    if (n >= out_bytes) return 0;
    for (p = out; *p; ++p)
        if (*p == '/') *p = '\\';
    return 1;
}

/* Appends the --exit values of a command line to out, ";"-separated.
 * Quotes group words; the first word (the program) is skipped. */
static int commands_from_args(const char *cl, char *out, size_t out_bytes)
{
    char word[1024];
    int found = 0, first = 1, want = 0;
    out[0] = '\0';
    if (!cl) return 0;
    while (*cl) {
        size_t n = 0;
        int quoted = 0;
        while (*cl == ' ' || *cl == '\t') ++cl;
        if (!*cl) break;
        while (*cl && (quoted || (*cl != ' ' && *cl != '\t'))) {
            if (*cl == '"') { quoted = !quoted; ++cl; continue; }
            if (n + 1 < sizeof word) word[n++] = *cl;
            ++cl;
        }
        word[n] = '\0';
        if (first) { first = 0; continue; }
        if (want) {
            want = 0;
        } else if (strcmp(word, "--exit") == 0) {
            want = 1;
            continue;
        } else if (strncmp(word, "--exit=", 7) == 0) {
            memmove(word, word + 7, strlen(word + 7) + 1);
        } else {
            continue;
        }
        if (found && strlen(out) + 1 < out_bytes) strcat(out, ";");
        if (strlen(out) + strlen(word) < out_bytes) strcat(out, word);
        found = 1;
    }
    return found;
}

/* dashboard.txt's lines as one ";"-separated list (comments and blanks out). */
static int commands_from_file(char *out, size_t out_bytes)
{
    char path[512], line[512];
    FILE *f;
    int found = 0;
    out[0] = '\0';
    snprintf(path, sizeof path, "%sdashboard.txt", xp_root());
    f = fopen(path, "r");
    if (!f) return 0;
    while (fgets(line, sizeof line, f)) {
        char *s = line, *e;
        while (*s == ' ' || *s == '\t') ++s;
        e = s + strlen(s);
        while (e > s && (e[-1] == '\n' || e[-1] == '\r' || e[-1] == ' ' || e[-1] == '\t')) *--e = '\0';
        if (!*s || *s == '#' || *s == ';') continue;
        if (found && strlen(out) + 1 < out_bytes) strcat(out, ";");
        if (strlen(out) + strlen(s) < out_bytes) strcat(out, s);
        found = 1;
    }
    fclose(f);
    return found;
}

/* ---- the title that started Raptua ------------------------------------------
 * The console keeps no path for the title that launched this one, but XAM
 * does keep its title ID (XamLoaderGetPriorTitleId). Every .xex carries its
 * title ID in its header, so at start-up Raptua looks through the drives'
 * .xex files (any name, any folder, a few folders deep) for the one with
 * that ID: Aurora, or whatever started Raptua, wherever it is. That path is
 * the pointer Quit goes back to ("back"). */

static const char *const drive_roots[] = {
    "\\Device\\Mass0", "\\Device\\Mass1", "\\Device\\Mass2", "\\Device\\Harddisk0\\Partition1",
};
static char back_path[512];   /* found at start-up */
static uint32_t back_id;
static int back_looked;
static int dirs_listed;

#ifndef RAPTUA_TITLE_ID
#error "RAPTUA_TITLE_ID: set once in CMakeLists.txt (the .xex is packed with it too)"
#endif

/* A kernel path's file: n bytes from offset into buf (the count read, -1 if
 * it can't be opened); xp_host_path says where the C library finds it. */
static int read_at(const char *kernel_path, uint32_t offset, void *buf, size_t n)
{
    char h[1024];
    FILE *f;
    size_t got;
    if (!xp_host_path(kernel_path, h, sizeof h) || !(f = fopen(h, "rb"))) return -1;
    got = fseek(f, (long)offset, SEEK_SET) == 0 ? fread(buf, 1, n, f) : 0;
    fclose(f);
    return (int)got;
}

int xp_file_exists(const char *kernel_path)
{
    char h[1024];
    struct stat st;
    return xp_host_path(kernel_path, h, sizeof h) && stat(h, &st) == 0 && S_ISREG(st.st_mode);
}

uint32_t xp_xex_title_id(const char *kernel_path)
{
    /* One read of the header's start; the execution info is nearly always
     * in it, else one more read for that block. */
    unsigned char h[4096], e[16];
    int n = read_at(kernel_path, 0, h, sizeof h);
    uint32_t off, id;
    if (n <= 0) return 0;
    id = xex_title_id(h, (size_t)n);
    if (id) return id;
    off = xex_execution_info_offset(h, (size_t)n);
    if (!off || read_at(kernel_path, off, e, sizeof e) != (int)sizeof e) return 0;
    return xex_be32(e + 12);
}

static int ends_with_nocase(const char *s, const char *tail)
{
    size_t a = strlen(s), b = strlen(tail), i;
    if (a < b) return 0;
    for (i = 0; i < b; ++i)
        if (tolower((unsigned char)s[a - b + i]) != tail[i]) return 0;
    return 1;
}

/* Looks through dir (a kernel path) and up to depth-1 folders down for a
 * .xex whose title ID is id. */
static int find_id(const char *dir, int depth, uint32_t id, char *out, size_t out_bytes)
{
    static char names[4][64][64];   /* one list per depth: no deep stack */
    char sub[512];
    int n, i;
    if (depth < 1 || depth > 4 || dirs_listed >= 300) return 0;
    n = xp_list_dir(dir, names[depth - 1], 64);   /* a file isn't a folder: -1 */
    if (n >= 0) ++dirs_listed;
    if (depth == 4) {   /* a drive's top: say what's there (or that it can't be read) */
        char msg[1024];
        size_t len;
        if (n < 0) {
            snprintf(msg, sizeof msg, "exit: can't list %s", dir);
        } else {
            len = (size_t)snprintf(msg, sizeof msg, "exit: %s has %d:", dir, n);
            for (i = 0; i < n && len + 70 < sizeof msg; ++i)
                len += (size_t)snprintf(msg + len, sizeof msg - len, " %s", names[3][i]);
        }
        xp_log(msg);
    }
    /* The .xex files here first, then the folders. */
    for (i = 0; i < n; ++i) {
        const char *name = names[depth - 1][i];
        if (name[0] == '.' || !ends_with_nocase(name, ".xex")) continue;
        if ((size_t)snprintf(sub, sizeof sub, "%s\\%s", dir, name) >= sizeof sub) continue;
        if (xp_xex_title_id(sub) == id) {
            snprintf(out, out_bytes, "%s", sub);
            return 1;
        }
    }
    if (depth > 1) {
        for (i = 0; i < n; ++i) {
            const char *name = names[depth - 1][i];
            if (name[0] == '.' || ends_with_nocase(name, ".xex")) continue;
            if ((size_t)snprintf(sub, sizeof sub, "%s\\%s", dir, name) >= sizeof sub) continue;
            if (find_id(sub, depth - 1, id, out, out_bytes)) return 1;
        }
    }
    return 0;
}

/* Finds the .xex of the title that started Raptua: 1 and its kernel path. */
int xp_find_launcher(char *out, size_t out_bytes)
{
    uint32_t id = xp_prior_title_id();
    size_t i;
    char msg[640];
    out[0] = '\0';
    back_id = id;
    if (!id || id == RAPTUA_TITLE_ID) {
        snprintf(msg, sizeof msg, id ? "exit: the prior title is Raptua itself (%08X): nothing to go back to"
                                     : "exit: the console didn't say what started Raptua (prior title ID %08X)", (unsigned)id);
        xp_log(msg);
        return 0;
    }
    snprintf(msg, sizeof msg, "exit: started by title %08X; looking for its .xex", (unsigned)id);
    xp_log(msg);
    dirs_listed = 0;
    for (i = 0; i < sizeof drive_roots / sizeof drive_roots[0]; ++i) {
        if (find_id(drive_roots[i], 4, id, out, out_bytes)) {
            snprintf(msg, sizeof msg, "exit: title %08X is %s", (unsigned)id, out);
            xp_log(msg);
            return 1;
        }
    }
    snprintf(msg, sizeof msg, "exit: no .xex with title ID %08X found (%d folders looked in)", (unsigned)id, dirs_listed);
    xp_log(msg);
    return 0;
}

/* Start-up: logs how the title was started and what Quit will do, and finds
 * what started Raptua now, for "back". */
void xp_exit_prepare(void)
{
    char commands[1024], msg[1280];
    int from_args = 0;
    snprintf(msg, sizeof msg, "start: command line %s", xp_command_line());
    xp_log(msg);
    if (xp_exit_commands(commands, sizeof commands, &from_args)) {
        snprintf(msg, sizeof msg, "exit: Quit runs (from %s): %s", from_args ? "the command line" : "dashboard.txt", commands);
        xp_log(msg);
    } else {
        xp_log("exit: no dashboard.txt or --exit: Quit goes to the default dashboard");
    }
    back_looked = 1;
    xp_find_launcher(back_path, sizeof back_path);
}

int xp_exit_commands(char *out, size_t out_bytes, int *from_args)
{
    *from_args = commands_from_args(xp_command_line(), out, out_bytes);
    if (*from_args) return 1;
    return commands_from_file(out, out_bytes);
}

int xp_exit_next(const char **cursor, char *path_out, size_t out_bytes)
{
    char cmd[512];
    const char *c = *cursor;
    while (c && *c) {
        size_t n = 0;
        char *s, *e, *arg;
        while (*c && *c != ';' && n + 1 < sizeof cmd) cmd[n++] = *c++;
        while (*c && *c != ';') ++c;
        if (*c == ';') ++c;
        cmd[n] = '\0';
        s = cmd;
        while (*s == ' ' || *s == '\t') ++s;
        e = s + strlen(s);
        while (e > s && (e[-1] == ' ' || e[-1] == '\t')) *--e = '\0';
        if (!*s) continue;
        *cursor = c;
        if ((starts_with_nocase(s, "dashboard") && s[9] == '\0') || (starts_with_nocase(s, "default") && s[7] == '\0'))
            return XP_EXIT_DASHBOARD;
        if ((starts_with_nocase(s, "back") && s[4] == '\0') || (starts_with_nocase(s, "aurora") && s[6] == '\0')) {
            /* The title that started Raptua, found at start-up (or now). */
            if (!back_looked) { back_looked = 1; xp_find_launcher(back_path, sizeof back_path); }
            if (back_path[0] && strlen(back_path) < out_bytes) {
                strcpy(path_out, back_path);
                return XP_EXIT_LAUNCH;
            }
            c = *cursor;
            continue;
        }
        arg = s;
        if (starts_with_nocase(s, "launch") && (s[6] == ' ' || s[6] == '\t')) {
            arg = s + 6;
            while (*arg == ' ' || *arg == '\t') ++arg;
        }
        if (xp_dashboard_map(arg, path_out, out_bytes)) return XP_EXIT_LAUNCH;
        {
            char msg[640];
            snprintf(msg, sizeof msg, "exit: don't know \"%s\" (back, launch <Usb0:\\..., Hdd:\\..., game:\\... or \\Device\\...> or dashboard)", s);
            xp_log(msg);
        }
        c = *cursor;
    }
    *cursor = c;
    return XP_EXIT_END;
}
