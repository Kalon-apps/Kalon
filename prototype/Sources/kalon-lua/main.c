// Runs one extension: kalon-lua SCRIPT. It prints what to show, one JSON line at a time, and reads clicks from standard input.
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "lauxlib.h"
#include "lualib.h"
#include "prelude.h"

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC_RAW, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int l_now(lua_State *L) { lua_pushnumber(L, now()); return 1; }

// Sleeps until a line arrives (returns it), the time is up (nil), or the bar has gone (false).
static int l_wait(lua_State *L) {
    static char buffer[65536]; static size_t used = 0;
    double seconds = luaL_checknumber(L, 1);
    for (;;) {
        char *end = memchr(buffer, '\n', used);
        if (end) {
            size_t n = (size_t)(end - buffer); lua_pushlstring(L, buffer, n);
            used -= n + 1; memmove(buffer, end + 1, used); return 1;
        }
        struct pollfd p = { .fd = 0, .events = POLLIN };
        int ms = seconds < 0 ? -1 : seconds > 86400 ? 86400000 : (int)(seconds * 1000) + 1;
        int ready = poll(&p, 1, ms);
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0) { lua_pushnil(L); return 1; }
        ssize_t got = used < sizeof buffer ? read(0, buffer + used, sizeof buffer - used) : 0;
        if (got <= 0) { lua_pushboolean(L, 0); return 1; }
        used += (size_t)got;
    }
}

// The time somewhere else: __time("Asia/Tokyo", "%H:%M"). An unknown place gives nil.
static int l_time(lua_State *L) {
    const char *zone = luaL_checkstring(L, 1), *format = luaL_checkstring(L, 2); char path[512], text[256];
    snprintf(path, sizeof path, "/usr/share/zoneinfo/%s", zone);
    if (!*zone || strstr(zone, "..") || access(path, R_OK)) { lua_pushnil(L); return 1; }
    char *mine = getenv("TZ") ? strdup(getenv("TZ")) : NULL;
    setenv("TZ", zone, 1); tzset(); time_t at = time(NULL); struct tm there; localtime_r(&at, &there);
    size_t n = strftime(text, sizeof text, format, &there); mine ? setenv("TZ", mine, 1) : unsetenv("TZ"); free(mine); tzset();
    lua_pushlstring(L, text, n); lua_pushinteger(L, there.tm_gmtoff); return 2;
}

int main(int argc, char **argv) {
    if (argc < 2) return 64;
    unsetenv("MallocSpaceEfficient");  // meant for this program only, and read before its first line
    lua_State *L = luaL_newstate(); luaL_openlibs(L);
    lua_register(L, "__now", l_now); lua_register(L, "__wait", l_wait); lua_register(L, "__time", l_time);
    if (luaL_loadbuffer(L, (const char *)prelude_lua, prelude_lua_len, "=kalon") || lua_pcall(L, 0, 0, 0)
        || luaL_dofile(L, argv[1]) || (lua_getglobal(L, "__run"), lua_pcall(L, 0, 0, 0))) {
        fprintf(stderr, "%s\n", lua_tostring(L, -1)); return 1;
    }
    return 0;
}
